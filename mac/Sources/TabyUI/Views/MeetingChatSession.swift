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
  /// Der Chat zu diesem Meeting (`kind = meeting`). nil, solange er noch nicht bekannt ist (Mitschrift wird gelesen).
  @Published private(set) var threadId: String?
  /// Eine zweite Sitzung wurde gestartet, während Vorschläge zu einem anderen Meeting offen sind: die Oberfläche fragt.
  struct ReplaceRequest: Equatable { var meetingId: String; var title: String; var now: String; var forceAsk: Bool; var openTitle: String }
  @Published var replaceRequest: ReplaceRequest?
  @Published private(set) var title = ""
  @Published private(set) var start: MeetingChatStart?
  @Published var rows: [MeetingChatLogic.Row] = []
  @Published private(set) var steps: [MeetingChatLogic.Step] = []
  @Published private(set) var summary: MeetingSummaryDraft?
  @Published private(set) var summaryError: String?
  @Published private(set) var noteWritten = false
  @Published private(set) var noteWrittenAt: String?
  @Published var editing: String?
  /// Was diese Sitzung aus den Vorschlägen angelegt hat (je Eintrag die erzeugte Id); jeder Eintrag lässt sich einzeln zurücknehmen.
  @Published private(set) var created: [MeetingChatCreated] = []
  /// Davon schon zurückgenommen (bleiben als „zurückgenommen“ in der Liste stehen).
  @Published private(set) var undoneCreated: Set<String> = []
  /// Zustand vor „arbeitet“: dorthin kehrt die Anzeige zurück, solange Lumi rechnet.
  @Published private(set) var returnPhase: Phase = .asking
  /// Lumi ändert gerade die Liste nach deinem Freitext (statt „legt an und fasst zusammen“).
  @Published private(set) var revising = false
  /// Satz zur letzten Freitext-Änderung, die nicht ging (kein Modell, Notaus, Fehler); bleibt sichtbar bis zur nächsten.
  @Published private(set) var reviseNote: String?
  /// Die Vorschlagsliste ist abgeschlossen („Aufgaben anlegen“ oder „Nur Zusammenfassung“ gewählt).
  private(set) var listDone = false
  /// „Später zusammenfassen“: Sitzung bleibt erhalten (Liste, Zusammenfassung), die Meeting-Karte steht wieder da.
  @Published private(set) var parked = false
  /// Leiser Toast nach „In die Notiz übernehmen“ (3,4 s), mit Rückgängig an genau diesem Schritt.
  struct Toast: Equatable { var text: String; var undoStepId: String? }
  @Published private(set) var toast: Toast?
  private var toastTask: Task<Void, Never>?
  private var seq = 0
  private weak var lastModel: AppModel?

  /// Lokale Zeit ("yyyy-MM-ddTHH:mm") aus der injizierten Uhr der Ansicht; kein `Date()` in der Logik.
  var now = ""
  private var task: Task<Void, Never>?

  /// Neue Zeile mit eindeutiger Kennung (derselbe Schritt kann nach Rückgängig erneut vorkommen).
  private func add(_ base: String, _ kind: MeetingChatLogic.Step.Kind, _ text: String, undoCount: Int? = nil, undoLabel: String? = nil) {
    seq += 1
    steps.append(.init(id: "\(base)-\(seq)", kind: kind, text: text, undoCount: undoCount, undoLabel: undoLabel))
  }
  var active: Bool { phase != .idle }
  /// Die Sitzung gehört in diesen Chat. Wegwechseln lässt sie stehen (Phase bleibt), zurück ist alles wie vorher.
  func shows(in thread: String) -> Bool { active && (threadId == nil || threadId == thread) }
  func listOpen(in thread: String) -> Bool { listOpen && shows(in: thread) }
  /// Vorschläge, über die noch nicht entschieden ist (nur dann fragt eine zweite Sitzung nach).
  var hasOpenSuggestions: Bool { active && !listDone && !rows.isEmpty }
  /// Die Vorschlagsliste ist offen: dein Freitext im Chat ändert sie.
  var listOpen: Bool { phase == .asking }
  /// Läuft die Sitzung für dieses Meeting? Dann steht die Karte in der Insel zurück (sie ist nicht erledigt).
  func holds(_ id: String) -> Bool { phase != .idle && meetingId == id && !parked }
  /// Die Sitzung wartet auf die Karte („Weiter zusammenfassen“).
  func isParked(_ id: String) -> Bool { phase != .idle && meetingId == id && parked }
  /// Offene Vorschläge für die Karte („2 Aufgaben nicht entschieden“).
  var undecided: Int { listDone ? 0 : rows.count }
  /// Wartet, bis die laufende Arbeit fertig ist (Prüfungen).
  func settled() async { await task?.value }

  /// Knopf „Meeting zusammenfassen“: den Meeting-Chat öffnen (oder anlegen), Mitschrift lesen. Nichts wird angelegt.
  /// Es gibt nur eine Sitzung zur Zeit: sind Vorschläge zu einem anderen Meeting noch offen, fragt die Oberfläche vorher.
  func begin(meetingId: String, title: String, now: String, forceAsk: Bool = false, model: AppModel) {
    lastModel = model
    // Dasselbe Meeting läuft schon (z. B. nach einem Reiterwechsel): dorthin zurück, nichts verwerfen.
    if active, self.meetingId == meetingId, !forceAsk { parked = false; touch(model); persist(); open(thread: threadId, model); return }
    if hasOpenSuggestions, self.meetingId != meetingId {
      replaceRequest = ReplaceRequest(meetingId: meetingId, title: title, now: now, forceAsk: forceAsk, openTitle: self.title)
      open(thread: threadId, model)
      return
    }
    startFresh(meetingId: meetingId, title: title, now: now, forceAsk: forceAsk, model: model)
  }

  /// „Verwerfen“ in der Rückfrage: die alten Vorschläge gehen weg (angelegt war nichts), die neue Sitzung beginnt.
  func confirmReplace(model: AppModel) {
    guard let r = replaceRequest else { return }
    replaceRequest = nil
    startFresh(meetingId: r.meetingId, title: r.title, now: r.now, forceAsk: r.forceAsk, model: model)
  }

  func keepCurrent() { replaceRequest = nil }

  private func startFresh(meetingId: String, title: String, now: String, forceAsk: Bool, model: AppModel) {
    parked = false
    task?.cancel()
    if active, self.meetingId != meetingId { forgetSaved() }   // ersetzt: die alten Vorschläge sind verworfen
    self.now = now
    listDone = false; revising = false
    self.meetingId = meetingId; self.title = title
    start = nil; rows = []; steps = []; summary = nil; summaryError = nil; noteWritten = false; noteWrittenAt = nil; editing = nil
    created = []; undoneCreated = []
    threadId = model.state?.chatThreads.first { $0.kind == .meeting && $0.meetingKey == meetingId }?.id
    phase = .loading
    touch(model)
    open(thread: threadId, model)
    task = Task { await self.load(model, forceAsk: forceAsk) }
  }

  /// Öffnet den Chat-Reiter und wechselt in den Chat dieses Meetings (falls schon bekannt).
  private func open(thread: String?, _ model: AppModel) {
    model.onOpenTab?(.chat)
    guard let thread, model.state?.activeChatThreadId != thread else { return }
    Task { await ChatThreadActions.switchTo(thread, model: model) }
  }

  /// Stand festhalten, damit die Vorschläge einen Neustart überleben (Migration 39). Nur mit Liste oder Zusammenfassung.
  private func persist() {
    guard let svc = lastModel.flatMap({ chatServices($0) }), let threadId, !threadId.isEmpty, let start else { return }
    let p = phase == .working || phase == .loading ? returnPhase : phase
    guard p == .asking || p == .summary else { return }
    svc.meetingChatSave(MeetingChatSnapshot(
      threadId: threadId, meetingId: meetingId, title: title, phase: p == .asking ? "asking" : "summary", parked: parked,
      listDone: listDone, noteWritten: noteWritten,
      rows: rows.map { .init(candidate: $0.candidate, selected: $0.selected, changed: $0.changed, warning: $0.warning) },
      others: start.others, summary: summary?.text, lineCount: start.lineCount, minutes: start.minutes,
      fromCode: start.fromCode, hasModel: start.hasModel, templateSections: start.templateSections,
      created: created.filter { !undoneCreated.contains($0.id) }))
  }

  private func forgetSaved() { if let model = lastModel { chatServices(model)?.meetingChatClear(meetingId) } }

  /// Beim Start: offene Vorschläge von vorhin zurückholen. Die Sitzung steht „später zusammenfassen“ (Karte mit
  /// „Weiter zusammenfassen“), nichts wird angelegt oder geschrieben.
  func restore(model: AppModel) {
    guard !active, let svc = chatServices(model) else { return }
    Task {
      guard let s = await svc.meetingChatRestore(), !self.active else { return }
      self.lastModel = model
      self.meetingId = s.meetingId; self.title = s.title; self.threadId = s.threadId
      self.rows = s.rows.map { MeetingChatLogic.Row(candidate: $0.candidate, selected: $0.selected, warning: $0.warning, changed: $0.changed) }
      self.start = MeetingChatStart(title: s.title, lineCount: s.lineCount, minutes: s.minutes, own: s.rows.map(\.candidate),
                                    others: s.others, fromCode: s.fromCode, hasModel: s.hasModel,
                                    templateSections: s.templateSections, threadId: s.threadId)
      self.summary = s.summary.map { MeetingSummaryDraft(text: $0) }
      self.noteWritten = s.noteWritten; self.listDone = s.listDone
      self.steps = []
      self.created = (s.created ?? []).map { var c = $0; c.stepId = "made-restored"; return c }; self.undoneCreated = []
      self.add("restored", .ok, s.created?.isEmpty == false ? "Stand von vorhin wiederhergestellt" : "Stand von vorhin wiederhergestellt – es wurde nichts angelegt")
      if let n = s.created?.count, n > 0 {
        steps.append(.init(id: "made-restored", kind: .ok, text: MeetingChatLogic.createdText(n), undoCount: nil, undoLabel: nil))
      }
      self.parked = true
      self.phase = s.phase == "summary" ? .summary : .asking
      self.returnPhase = self.phase
      await model.refresh()
    }
  }

  private func chatServices(_ model: AppModel) -> MeetingChatServices? { model.services }
  /// Aktivität melden: die Erinnerung an offene Meeting-Notizen zählt ab hier neu.
  private func touch(_ model: AppModel) { chatServices(model)?.meetingChatTouch(meetingId) }

  private func load(_ model: AppModel, forceAsk: Bool) async {
    guard let svc = chatServices(model) else { phase = .failed("Das geht in dieser Ansicht nicht."); return }
    let r = await svc.meetingChatStart(meetingId, forceAsk: forceAsk)
    guard !Task.isCancelled else { return }
    switch r {
    case .failure(let code, let msg):
      if code == "EMPTY" { steps = [.init(id: "empty", kind: .warn, text: "Mitschrift leer: 0 Zeilen")] }
      phase = code == "EMPTY" ? .empty(msg) : .failed(msg)
    case .ok(var s):
      if !title.isEmpty { s.title = title }
      start = s
      if !s.threadId.isEmpty {
        threadId = s.threadId
        await model.refresh()
        if model.state?.activeChatThreadId != s.threadId { await ChatThreadActions.switchTo(s.threadId, model: model) }
      }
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
      persist()
      await model.refresh()
    }
  }

  func toggle(_ id: String) {
    guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
    rows[i].selected.toggle()
    if let model = lastModel { touch(model) }
    persist()
  }

  func edit(_ id: String, title: String, dueText: String, model: AppModel) {
    guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
    rows[i] = MeetingChatLogic.edited(rows[i], title: title, dueText: dueText, now: now,
                                       settings: model.state?.settings ?? .defaults)
    rows[i].selected = true
    editing = nil
    persist()
  }

  /// „Nicht meine“: die Zeile verschwindet aus der Liste, angelegt wird nichts.
  func drop(_ id: String) { rows.removeAll { $0.id == id }; editing = nil; persist() }

  /// „N Aufgaben anlegen“: legt nur die abgehakten an, danach (mit Modell) die Zusammenfassung, falls noch keine da ist.
  func createTasks(model: AppModel) {
    let chosen = MeetingChatLogic.chosen(rows)
    guard !chosen.isEmpty, phase == .asking || phase == .summary else { return }
    run(model) { svc in
      let made = await model.services.acceptMeetingActions(self.meetingId, chosen)
      switch made {
      case .failure(_, let msg): self.add("made", .err, msg)
      case .ok(let tasks):
        self.listDone = true
        let skipped = chosen.count - tasks.count
        self.add("made", .ok, MeetingChatLogic.createdText(tasks.count) + (skipped > 0 ? " · \(skipped) gab es schon" : ""),
                 undoCount: tasks.isEmpty ? nil : tasks.count, undoLabel: MeetingChatLogic.tasksUndoLabel)
        self.created += MeetingChatLogic.createdEntries(tasks, stepId: self.steps.last?.id)
        self.rows.removeAll { r in chosen.contains { $0.id == r.id } }
        model.react(.itemAdded)
      }
      await self.summarizeIfNeeded(svc, model: model)
    }
  }

  /// „Nur Zusammenfassung“: legt nichts an.
  func summarizeOnly(model: AppModel) {
    guard phase == .asking else { return }
    listDone = true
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
        self.showToast("In die Notiz übernommen", undoStepId: self.steps.last?.id)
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
        if label == MeetingChatLogic.tasksUndoLabel {
          // Der Stapel nimmt die zuletzt angelegten zuerst zurück.
          for c in created.filter({ $0.stepId == stepId && !undoneCreated.contains($0.id) }).suffix(done) { undoneCreated.insert(c.id) }
        }
        if done == n {
          steps[j].undone = true
          if label == MeetingChatLogic.noteUndoLabel { noteWritten = false; noteWrittenAt = nil }
          persist()
        } else {
          steps[j].undoCount = n - done
          add("undo", .warn, done == 0 ? "Das lässt sich nicht mehr zurücknehmen (zwischendurch ist etwas anderes passiert)"
                                       : "Nur \(done) von \(n) zurückgenommen – den Rest findest du unter „Rückgängig“ oben")
        }
      }
      await model.refresh()
    }
  }

  /// „Rückgängig“ an einem angelegten Eintrag: nimmt genau diesen zurück, die anderen bleiben. Die Sammelzeile zählt mit.
  func undoCreated(_ id: String, model: AppModel) {
    guard let entry = created.first(where: { $0.id == id }), !undoneCreated.contains(id), let svc = chatServices(model) else { return }
    touch(model)
    Task {
      let r = await svc.meetingChatUndoCreated(entry)
      if r.isOk {
        undoneCreated.insert(id)
        if let stepId = entry.stepId, let j = steps.firstIndex(where: { $0.id == stepId }) {
          if let n = steps[j].undoCount { steps[j].undoCount = max(0, n - 1); if n - 1 <= 0 { steps[j].undone = true } }
          else if !created.contains(where: { $0.stepId == stepId && !undoneCreated.contains($0.id) }) { steps[j].undone = true }
        }
        add("undo-one", .ok, "„\(MeetingPrep.clip(entry.title, maxChars: 40))“ zurückgenommen")
        persist()
      } else {
        add("undo-one", .warn, r.errorMessage ?? "Das lässt sich nicht mehr zurücknehmen")
      }
      await model.refresh()
    }
  }

  /// Zeigt die Liste der angelegten Einträge mit „Rückgängig“ je Eintrag: ab zwei Einträgen, und nach einem Neustart
  /// (dort gibt es die Sammelzeile nicht mehr).
  var showsCreatedList: Bool {
    created.count > 1 || (created.count == 1 && !steps.contains { $0.undoCount != nil && !$0.undone && ($0.id == created[0].stepId) })
  }

  func showToast(_ text: String, undoStepId: String?) {
    toastTask?.cancel()
    toast = Toast(text: text, undoStepId: undoStepId)
    toastTask = Task {
      try? await Task.sleep(for: .milliseconds(3400))
      guard !Task.isCancelled else { return }
      toast = nil
    }
  }

  func clearToast() { toastTask?.cancel(); toast = nil }

  /// Nur die jüngste rücknehmbare Zeile bietet „Rückgängig“ an (der Stapel ist zuerst-raus-zuletzt-rein).
  func undoable(_ step: MeetingChatLogic.Step) -> Bool {
    guard step.undoCount != nil, !step.undone else { return false }
    return steps.last { $0.undoCount != nil && !$0.undone }?.id == step.id
  }

  /// „Fertig“ / „Schließen“: beendet das Gespräch. Die Meeting-Karte wird nur dann erledigt, wenn alles besprochen
  /// ist: Liste abgeschlossen UND Zusammenfassung übernommen oder bewusst verworfen. Sonst kommt die Karte zurück
  /// (nichts geht verloren).
  func finish(model: AppModel) {
    let id = meetingId
    let complete = listDone && phase == .summary
    task?.cancel(); clearToast()
    if !complete, let svc = lastModel.flatMap({ chatServices($0) }) {
      svc.meetingChatClear(id); svc.meetingChatTouch(id)   // Sitzung zu: kein Stand mehr, die Erinnerung bleibt (Karte kommt zurück)
    }
    phase = .idle; revising = false; parked = false; threadId = nil
    Task {
      if complete { await model.services.dismissMeeting(id) }
      await model.refresh()
    }
  }

  /// Nur Snapshots und Prüfungen: Zustand setzen.
  func preview(title: String, phase: Phase, start: MeetingChatStart?, rows: [MeetingChatLogic.Row], steps: [MeetingChatLogic.Step],
               summary: MeetingSummaryDraft? = nil, noteWritten: Bool = false, noteWrittenAt: String? = nil,
               summaryError: String? = nil, parked: Bool = false, reviseNote: String? = nil, threadId: String? = nil,
               created: [MeetingChatCreated] = [], undoneCreated: Set<String> = []) {
    self.created = created; self.undoneCreated = undoneCreated
    self.threadId = threadId
    self.reviseNote = reviseNote
    self.parked = parked
    self.title = title; self.phase = phase; self.start = start; self.rows = rows; self.steps = steps
    self.summary = summary; self.noteWritten = noteWritten; self.noteWrittenAt = noteWrittenAt; self.summaryError = summaryError
    meetingId = "preview"
  }

  /// Abbruch (Chat geleert): die Meeting-Karte kommt zurück, nichts gilt als erledigt.
  func reset(model: AppModel? = nil) {
    if active { forgetSaved() }
    clearToast()
    task?.cancel(); phase = .idle; revising = false; listDone = false; parked = false; threadId = nil; replaceRequest = nil
    start = nil; rows = []; steps = []; summary = nil; summaryError = nil; noteWritten = false; editing = nil
    created = []; undoneCreated = []
    if let model { Task { await model.refresh() } }
  }

  /// „Später zusammenfassen“: nichts geht verloren, die Karte kommt zurück und führt mit „Weiter zusammenfassen“ hierher;
  /// nach `meetingFollowUpMinutes` erinnert Lumi (Code im Takt, siehe `meetingFollowUpTick`).
  func park(model: AppModel) {
    guard active else { return }
    parked = true
    touch(model)
    persist()
    Task { await model.refresh() }
  }

  /// Der Meeting-Chat wurde gelöscht: die Sitzung dazu geht mit (angelegt war nichts, die Karte kommt zurück).
  func forget(thread: String) { if threadId == thread { reset() } }

  /// „Verwerfen“ auf der Karte: bewusst fertig, ohne weiter zusammenzufassen. Es wird nichts angelegt.
  func discard(meeting id: String, model: AppModel) {
    reset()
    Task { await model.services.dismissMeeting(id); await model.refresh() }
  }

  enum Outcome { case handled, passThrough, restore }

  /// Freitext bei offener Liste: Lumi ändert die Vorschläge (Titel, Datum, Zuständigkeit, entfernen, hinzufügen).
  /// Angelegt wird nichts. `.passThrough` = keine Änderung erkannt, der Text geht in den normalen Chat;
  /// `.restore` = ging nicht (kein Modell, Notaus, Fehler), der Text soll in der Eingabe bleiben.
  func revise(_ text: String, model: AppModel, done: @escaping (Outcome) -> Void) {
    guard phase == .asking, chatServices(model) != nil else { done(.passThrough); return }
    revising = true
    run(model) { svc in
      let result = await svc.meetingChatRevise(self.meetingId, proposals: self.rows.map(\.candidate), instruction: text)
      self.revising = false
      var outcome = Outcome.handled
      switch result {
      case .failure(_, let msg):
        self.reviseNote = msg
        outcome = .restore
      case .ok(let rev) where !rev.isChange:
        outcome = .passThrough
      case .ok(let rev):
        self.reviseNote = nil
        self.apply(rev, model: model)
      }
      self.phase = .asking
      done(outcome)
    }
  }

  private func apply(_ rev: MeetingChatRevision, model: AppModel) {
    rows = MeetingChatLogic.revised(rows, rev, settings: model.state?.settings ?? .defaults)
    if !rev.movedToOthers.isEmpty { start?.others.append(contentsOf: rev.movedToOthers) }
    for line in rev.changes { add("rev", .ok, line) }
    for line in rev.notices { add("rev-n", .warn, line) }
    editing = nil
  }

  private func run(_ model: AppModel, _ body: @escaping (MeetingChatServices) async -> Void) {
    guard let svc = chatServices(model) else { return }
    lastModel = model
    touch(model)
    returnPhase = phase == .working ? returnPhase : phase
    phase = .working
    task = Task { await body(svc); self.persist(); await model.refresh() }
  }

}
