// „Meeting zusammenfassen“ im Chat: der Zustand des Gesprächs (Vorschläge, Schritte, Zusammenfassung).
// Der Knopf auf der Meeting-Karte startet ihn, schaltet in den Chat um, dort liest ChatView ihn.
// Angelegt wird nie ohne Klick auf „Aufgaben anlegen“; in die Notiz schreibt nur „In die Notiz übernehmen“
// (oder mit Vorlage + „ohne Rückfrage“ der Kern selbst, mit Rückgängig). Der Kern liegt hinter `MeetingChatServices`.
import Foundation
import SwiftUI
import TabyCore

@MainActor
final class MeetingChatSession: ObservableObject {
  static let shared = MeetingChatSession()

  enum Phase: Equatable {
    case idle, loading
    /// Nichts in der Mitschrift: Hinweis, kein Vorschlag.
    case empty(String)
    /// Vorschläge stehen, Lumi wartet auf deine Antwort.
    case asking
    case working
    /// Zusammenfassung steht im Chat (noch nicht oder schon in der Notiz).
    case summary
    case failed(String)
  }

  @Published private(set) var phase: Phase = .idle
  @Published private(set) var meetingId = ""
  @Published private(set) var title = ""
  @Published private(set) var start: MeetingChatStart?
  @Published var rows: [MeetingChatLogic.Row] = []
  @Published private(set) var steps: [MeetingChatLogic.Step] = []
  @Published private(set) var summary: MeetingSummaryDraft?
  @Published private(set) var summaryError: String?
  @Published private(set) var noteWritten = false
  @Published private(set) var noteWrittenAt: String?
  @Published var editing: String?
  /// Zustand vor „arbeitet“: dorthin kehrt die Anzeige zurück, solange Lumi rechnet.
  @Published private(set) var returnPhase: Phase = .asking
  private var seq = 0

  /// Lokale Zeit ("yyyy-MM-ddTHH:mm") aus der injizierten Uhr der Ansicht; kein `Date()` in der Logik.
  var now = ""
  private var task: Task<Void, Never>?

  /// Neue Zeile mit eindeutiger Kennung (derselbe Schritt kann nach Rückgängig erneut vorkommen).
  private func add(_ base: String, _ kind: MeetingChatLogic.Step.Kind, _ text: String, undoCount: Int? = nil, undoLabel: String? = nil) {
    seq += 1
    steps.append(.init(id: "\(base)-\(seq)", kind: kind, text: text, undoCount: undoCount, undoLabel: undoLabel))
  }
  var active: Bool { phase != .idle }
  /// Wartet, bis die laufende Arbeit fertig ist (Prüfungen).
  func settled() async { await task?.value }

  /// Knopf „Meeting zusammenfassen“: Chat öffnen, Mitschrift lesen. Nichts wird angelegt.
  func begin(meetingId: String, title: String, now: String, forceAsk: Bool = false, model: AppModel) {
    task?.cancel()
    self.now = now
    self.meetingId = meetingId; self.title = title
    start = nil; rows = []; steps = []; summary = nil; summaryError = nil; noteWritten = false; noteWrittenAt = nil; editing = nil
    phase = .loading
    model.onOpenTab?(.chat)
    task = Task { await self.load(model, forceAsk: forceAsk) }
  }

  private func chatServices(_ model: AppModel) -> MeetingChatServices? { model.services as? MeetingChatServices }

  private func load(_ model: AppModel, forceAsk: Bool) async {
    guard let svc = chatServices(model) else { phase = .failed("Das geht in dieser Ansicht nicht."); return }
    let r = await svc.meetingChatStart(meetingId, forceAsk: forceAsk)
    guard !Task.isCancelled else { return }
    switch r {
    case .failure(let code, let msg):
      phase = code == "EMPTY" ? .empty(msg) : .failed(msg)
    case .ok(var s):
      if !title.isEmpty { s.title = title }
      start = s
      rows = MeetingChatLogic.rows(s, settings: model.state?.settings ?? .defaults)
      steps = MeetingChatLogic.startSteps(s, rows: rows)
      if s.summaryWritten, let d = s.summary {
        summary = d; noteWritten = true; noteWrittenAt = now
        add("tpl", .ok, "Nach deiner Vorlage zusammengefasst: \(s.templateSections.count) Abschnitte")
        add("note", .ok, "In die Termin-Notiz geschrieben", undoCount: 1, undoLabel: MeetingChatLogic.noteUndoLabel)
        phase = .summary
      } else {
        phase = .asking
      }
      await model.refresh()
    }
  }

  func toggle(_ id: String) {
    guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
    rows[i].selected.toggle()
  }

  func edit(_ id: String, title: String, dueText: String, model: AppModel) {
    guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
    rows[i] = MeetingChatLogic.edited(rows[i], title: title, dueText: dueText, now: now,
                                       settings: model.state?.settings ?? .defaults)
    rows[i].selected = true
    editing = nil
  }

  /// „Nicht meine“: die Zeile verschwindet aus der Liste, angelegt wird nichts.
  func drop(_ id: String) { rows.removeAll { $0.id == id }; editing = nil }

  /// „N Aufgaben anlegen“: legt nur die abgehakten an, danach (mit Modell) die Zusammenfassung, falls noch keine da ist.
  func createTasks(model: AppModel) {
    let chosen = MeetingChatLogic.chosen(rows)
    guard !chosen.isEmpty, phase == .asking || phase == .summary else { return }
    run(model) { svc in
      let made = await model.services.acceptMeetingActions(self.meetingId, chosen)
      switch made {
      case .failure(_, let msg): self.add("made", .err, msg)
      case .ok(let tasks):
        let skipped = chosen.count - tasks.count
        self.add("made", .ok, MeetingChatLogic.createdText(tasks.count) + (skipped > 0 ? " · \(skipped) gab es schon" : ""),
                 undoCount: tasks.isEmpty ? nil : tasks.count, undoLabel: MeetingChatLogic.tasksUndoLabel)
        self.rows.removeAll { r in chosen.contains { $0.id == r.id } }
        model.react(.itemAdded)
      }
      await self.summarizeIfNeeded(svc, model: model)
    }
  }

  /// „Nur Zusammenfassung“: legt nichts an.
  func summarizeOnly(model: AppModel) {
    guard phase == .asking else { return }
    run(model) { svc in await self.summarizeIfNeeded(svc, model: model) }
  }

  func retrySummary(model: AppModel) {
    run(model) { svc in await self.summarizeIfNeeded(svc, model: model) }
  }

  private func summarizeIfNeeded(_ svc: MeetingChatServices, model: AppModel) async {
    guard summary == nil else { phase = .summary; return }
    summaryError = nil
    switch await svc.meetingChatSummarize(meetingId, template: nil) {
    case .ok(let d):
      summary = d
      add("sum", .ok, "Zusammengefasst" + (start?.templateSections.isEmpty == false ? " nach deiner Vorlage" : ""))
    case .failure(_, let msg): summaryError = msg
    }
    phase = .summary
  }

  /// „In die Notiz übernehmen“: erst jetzt wird die Termin-Notiz geändert (mit Rückgängig).
  func writeNote(model: AppModel) {
    guard let d = summary, !noteWritten else { return }
    run(model) { svc in
      switch await svc.meetingChatWriteSummary(self.meetingId, text: d.text) {
      case .ok:
        self.noteWritten = true
        self.noteWrittenAt = self.now
        self.add("note", .ok, "In die Termin-Notiz geschrieben", undoCount: 1, undoLabel: MeetingChatLogic.noteUndoLabel)
        model.react(.celebrate)
      case .failure(_, let msg): self.add("note", .err, msg)
      }
      self.phase = .summary
    }
  }

  /// „Aufgaben ansehen“ nach „Nur Zusammenfassung“: zurück zur Liste der offenen Vorschläge.
  func showSuggestions() { if !rows.isEmpty { phase = .asking } }

  /// „Als Vorlage merken“: die Abschnitte dieser Zusammenfassung werden deine Vorlage (Schalter bleibt, wie er ist).
  func rememberTemplate(model: AppModel) {
    guard let d = summary else { return }
    let names = MeetingChatLogic.sections(d).map(\.heading).filter { !$0.isEmpty }
    guard !names.isEmpty else { return }
    let template = MeetingSummary.template(from: names.map { MeetingSummary.Section(name: $0) })
    Task {
      _ = await model.services.updateSettings(SettingsPatch(meetingTemplate: template), apiKey: nil)
      add("tpl-saved", .ok, "Als Vorlage gemerkt: " + names.joined(separator: " · "))
      await model.refresh()
    }
  }

  /// „Rückgängig“ an der jüngsten Zeile: nimmt nur zurück, was oben auf dem Rückgängig-Stapel liegt (Bezeichnung
  /// stimmt), nie etwas anderes, das dazwischen passiert ist. Ist der Stapel schon weiter (er hält nur 10 Schritte),
  /// sagt Lumi ehrlich, wie viel zurückgenommen wurde.
  func undo(_ stepId: String, model: AppModel) {
    guard let i = steps.firstIndex(where: { $0.id == stepId }), let n = steps[i].undoCount, let label = steps[i].undoLabel,
          !steps[i].undone else { return }
    Task {
      var done = 0
      for _ in 0..<n {
        await model.refresh()
        guard model.state?.undoLabel == label, case .ok = await model.services.undoLast() else { break }
        done += 1
      }
      if let j = steps.firstIndex(where: { $0.id == stepId }) {
        if done == n {
          steps[j].undone = true
          if label == MeetingChatLogic.noteUndoLabel { noteWritten = false; noteWrittenAt = nil }
        } else {
          steps[j].undoCount = n - done
          add("undo", .warn, done == 0 ? "Das lässt sich nicht mehr zurücknehmen (zwischendurch ist etwas anderes passiert)"
                                       : "Nur \(done) von \(n) zurückgenommen – den Rest findest du unter „Rückgängig“ oben")
        }
      }
      await model.refresh()
    }
  }

  /// Nur die jüngste rücknehmbare Zeile bietet „Rückgängig“ an (der Stapel ist zuerst-raus-zuletzt-rein).
  func undoable(_ step: MeetingChatLogic.Step) -> Bool {
    guard step.undoCount != nil, !step.undone else { return false }
    return steps.last { $0.undoCount != nil && !$0.undone }?.id == step.id
  }

  /// „Fertig“: Karte schließen, Gespräch beenden.
  func finish(model: AppModel) {
    let id = meetingId
    task?.cancel()
    phase = .idle
    Task {
      await model.services.dismissMeeting(id)
      await model.refresh()
    }
  }

  /// Nur Snapshots und Prüfungen: Zustand setzen.
  func preview(title: String, phase: Phase, start: MeetingChatStart?, rows: [MeetingChatLogic.Row], steps: [MeetingChatLogic.Step],
               summary: MeetingSummaryDraft? = nil, noteWritten: Bool = false, noteWrittenAt: String? = nil,
               summaryError: String? = nil) {
    self.title = title; self.phase = phase; self.start = start; self.rows = rows; self.steps = steps
    self.summary = summary; self.noteWritten = noteWritten; self.noteWrittenAt = noteWrittenAt; self.summaryError = summaryError
    meetingId = "preview"
  }

  func reset() { task?.cancel(); phase = .idle; start = nil; rows = []; steps = []; summary = nil; summaryError = nil; noteWritten = false; editing = nil }

  private func run(_ model: AppModel, _ body: @escaping (MeetingChatServices) async -> Void) {
    guard let svc = chatServices(model) else { return }
    returnPhase = phase == .working ? returnPhase : phase
    phase = .working
    task = Task { await body(svc); await model.refresh() }
  }

}
