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

  /// Lokale Zeit ("yyyy-MM-ddTHH:mm") aus der injizierten Uhr der Ansicht; kein `Date()` in der Logik.
  var now = ""
  private var task: Task<Void, Never>?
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
    case .ok(let s):
      start = s
      rows = MeetingChatLogic.rows(s, settings: model.state?.settings ?? .defaults)
      steps = MeetingChatLogic.startSteps(s, rows: rows)
      if s.summaryWritten, let d = s.summary {
        summary = d; noteWritten = true; noteWrittenAt = now
        steps.append(.init(id: "tpl", kind: .ok, text: "Nach deiner Vorlage zusammengefasst: \(s.templateSections.count) Abschnitte"))
        steps.append(.init(id: "note", kind: .ok, text: "In die Termin-Notiz geschrieben", undoCount: 1))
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
      case .failure(_, let msg): self.steps.append(.init(id: "made", kind: .err, text: msg))
      case .ok(let tasks):
        let skipped = chosen.count - tasks.count
        self.steps.append(.init(id: "made", kind: .ok, text: MeetingChatLogic.createdText(tasks.count)
                                  + (skipped > 0 ? " · \(skipped) gab es schon" : ""), undoCount: tasks.isEmpty ? nil : tasks.count))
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
      steps.append(.init(id: "sum", kind: .ok, text: "Zusammengefasst" + (start?.templateSections.isEmpty == false ? " nach deiner Vorlage" : "")))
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
        self.steps.append(.init(id: "note", kind: .ok, text: "In die Termin-Notiz geschrieben", undoCount: 1))
        model.react(.celebrate)
      case .failure(_, let msg): self.steps.append(.init(id: "note", kind: .err, text: msg))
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
      steps.append(.init(id: "tpl-saved", kind: .ok, text: "Als Vorlage gemerkt: " + names.joined(separator: " · ")))
      await model.refresh()
    }
  }

  /// „Rückgängig“ an der letzten Zeile: nimmt genau ihre Schritte vom Rückgängig-Stapel zurück.
  func undo(_ stepId: String, model: AppModel) {
    guard let i = steps.firstIndex(where: { $0.id == stepId }), let n = steps[i].undoCount, !steps[i].undone else { return }
    Task {
      for _ in 0..<n { _ = await model.services.undoLast() }
      steps[i].undone = true
      if stepId == "note" { noteWritten = false; noteWrittenAt = nil }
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

  func reset() { task?.cancel(); phase = .idle; start = nil; rows = []; steps = []; summary = nil; noteWritten = false; editing = nil }

  private func run(_ model: AppModel, _ body: @escaping (MeetingChatServices) async -> Void) {
    guard let svc = chatServices(model) else { return }
    phase = .working
    task = Task { await body(svc); await model.refresh() }
  }

}
