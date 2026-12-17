// Drauflosreden (J2): Zustand und Abläufe der Vorschlagsliste (ohne SwiftUI, gegen `TabyServices` prüfbar).
// Der Kern zerlegt, prüft Konflikte und legt an; hier steht nur, was die Oberfläche merkt: Auswahl, Entscheidungen
// zu Überschneidungen, Ergebnis des Anlegens. Nichts wird angelegt, bevor ausdrücklich bestätigt wird.
import Foundation
import SwiftUI
import TabyCore

@MainActor
final class RambleModel: ObservableObject {
  enum Phase: Equatable { case idle, sorting, live, list, empty, created }

  struct Failure: Equatable, Identifiable { var id: String; var title: String; var message: String }

  @Published private(set) var phase: Phase = .idle
  @Published private(set) var proposals: [CaptureProposal] = []
  @Published var selected: Set<String> = []
  @Published private(set) var declined: Set<String> = []
  /// Das Gehörte bzw. Getippte, wie es in die Zerlegung ging.
  @Published private(set) var heard = ""
  @Published private(set) var fallback: RambleLogic.Fallback?
  @Published private(set) var truncated = false
  @Published private(set) var created: [CaptureProposal] = []
  @Published private(set) var failures: [Failure] = []
  /// Vorschläge, die beim Anlegen nicht gewählt waren (stehen leise unter der Zusammenfassung).
  @Published private(set) var skipped: [CaptureProposal] = []
  /// Zurückgenommene Einträge (Kennungen aus `created`); „Wiederherstellen“ legt sie neu an.
  @Published private(set) var undoneIds: Set<String> = []
  @Published private(set) var busy = false
  /// Satz zum letzten Fehler (Zerlegen, Anlegen, Rückgängig), nicht gesperrt.
  @Published private(set) var notice: String?
  /// Der Kern hat mit „LOCKED“ geantwortet (Alles anhalten).
  @Published var lockedSeen = false
  /// Fehler zu einer Zeile (Zeit nicht verstanden …).
  @Published private(set) var rowErrors: [String: String] = [:]
  /// Zeile, in der gerade eine Uhrzeit ergänzt wird.
  @Published var editingTime: String?
  @Published var timeDraft = ""

  /// Beschreibbare Kalender (nur gefüllt, wenn der Kern `RambleServices` kennt).
  @Published private(set) var calendars: [CaptureCalendar] = []
  /// Kategorien der Aufgaben (Einstellungen), für das Menü an der Art-Markierung.
  @Published private(set) var categories: [TaskCategoryDef] = []
  /// Verschiebe-Vorschläge des Codes je Termin mit Überschneidung.
  @Published private(set) var slots: [String: CaptureSlot] = [:]
  /// Live-Liste: Diktat läuft, die Liste wächst mit.
  /// Zeile, auf der der Tastaturzeiger steht (Pfeiltasten, Leertaste setzt den Haken).
  @Published var cursor: String?
  @Published private(set) var liveActive = false
  /// Nach dem Diktat: endgültige Zerlegung läuft (die Zeilen bleiben stehen).
  @Published private(set) var finalizing = false
  /// Toast nach dem Anlegen: „N Einträge angelegt · Alle rückgängig“, 6 Sekunden.
  @Published private(set) var toast: Int?
  static let toastSeconds: TimeInterval = 6
  /// Beginn des Diktats (für „Hört zu · 0:14“) und Dauer des letzten Diktats (für „Gehört: 7 Sätze, 0:22“).
  private(set) var liveStartedAt: Date?
  @Published private(set) var heardSeconds: Int?
  /// Nur für Bilder: feste Sekunden im Kopf.
  private(set) var previewElapsed: Int?
  private var toastTask: Task<Void, Never>?

  private let services: TabyServices
  private let extra: RambleServices?
  private let clock: Clock
  private let sleeper: (TimeInterval) async -> Void
  private var sortTask: Task<Void, Never>?
  private var gate = RambleLiveGate()
  private var wakeTask: Task<Void, Never>?
  private var liveRunning = false
  /// Zeilen, die der Nutzer angefasst hat (abgewählt, geändert): die Live-Liste lässt sie in Ruhe.
  private var touched: Set<String> = []

  /// `extra`: Live-Liste, Kalenderwahl, Verschiebe-Vorschlag, Wiederherstellen (Standard: der Kern, falls er es kann).
  /// `clock`/`sleeper`: Prüfungen setzen eine eigene Zeit und warten nicht wirklich.
  init(services: TabyServices, extra: RambleServices? = nil, clock: Clock = SystemClock(),
       sleeper: @escaping (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }) {
    self.services = services
    self.extra = extra ?? (services as? RambleServices)
    self.clock = clock
    self.sleeper = sleeper
  }

  /// Alle zurückgenommen (Kopfzeile „zurückgenommen“).
  var undone: Bool { !created.isEmpty && created.allSatisfy { undoneIds.contains($0.id) } }
  var canRestore: Bool { extra != nil || previewRestore }
  private var previewRestore = false
  /// Kalenderwahl nur, wenn es mehr als einen beschreibbaren gibt.
  var offersCalendars: Bool { calendars.count >= 2 }

  var isActive: Bool { phase != .idle || liveActive }

  var selectedCount: Int { proposals.filter { selected.contains($0.id) }.count }
  var buttons: RambleLogic.Buttons { RambleLogic.buttons(proposals, selected: selected) }
  var heldBack: Int { RambleLogic.heldBack(proposals, selected: selected) }

  func choice(_ p: CaptureProposal) -> RambleLogic.Choice {
    RambleLogic.choice(p, selected: selected, declined: declined)
  }

  // MARK: Zerlegen

  /// Zerlegt `text`; bei Ablehnung des Kerns steht `notice` bzw. `lockedSeen`.
  func sort(_ text: String) {
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !input.isEmpty, phase != .sorting else { return }
    heard = input
    notice = nil
    phase = .sorting
    sortTask?.cancel()
    sortTask = Task { [weak self] in await self?.runSort(input) }
  }

  private func runSort(_ input: String) async {
    let state = await services.state()
    let reason = RambleLogic.fallbackReason(model: state.settings.llmModel, limitReached: state.usage.limitReached)
    let result = await services.captureProposals(text: input)
    guard !Task.isCancelled, phase == .sorting else { return }
    switch result {
    case .ok(let list):
      proposals = list
      fallback = reason
      truncated = RambleLogic.isTruncated(inputChars: input.count, proposals: list.count)
      selected = RambleLogic.defaultSelection(list)
      declined = []
      rowErrors = [:]
      touched = []
      phase = list.isEmpty ? .empty : .list
      await loadExtras()
    case .failure(let code, let message):
      phase = .idle
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { notice = message }
    }
  }

  /// „Abbrechen“ während des Sortierens: der Text bleibt im Feld.
  func cancelSorting() {
    sortTask?.cancel()
    if finalizing { return discard() }  // endgültige Zerlegung abgebrochen: nichts bleibt offen, der Text steht im Feld
    guard phase == .sorting else { return }
    phase = .idle
    services.discardCaptureProposals()
  }

  // MARK: Auswahl

  func toggle(_ id: String) {
    guard let p = proposals.first(where: { $0.id == id }) else { return }
    touched.insert(id)
    if selected.contains(id) {
      selected.remove(id)
      if !p.conflicts.isEmpty { declined.insert(id) }
    } else {
      selected.insert(id)
      declined.remove(id)
    }
  }

  /// „Trotzdem anlegen“: ausdrückliche Wahl für einen Vorschlag mit Überschneidung.
  func acceptConflict(_ id: String) { touched.insert(id); selected.insert(id); declined.remove(id) }
  func declineConflict(_ id: String) { touched.insert(id); selected.remove(id); declined.insert(id) }
  /// „Ändern“: zurück zur offenen Frage.
  func reopenConflict(_ id: String) { selected.remove(id); declined.remove(id) }

  func selectAll() { selected = RambleLogic.defaultSelection(proposals); declined = [] }
  func selectNone() { touched.formUnion(proposals.map(\.id)); selected = [] }

  // MARK: Ändern

  /// Art oder Uhrzeit eines offenen Vorschlags ändern; der Kern prüft Überschneidungen neu.
  func edit(_ id: String, kind: CaptureKind? = nil, when: String? = nil) async {
    guard let old = proposals.first(where: { $0.id == id }) else { return }
    rowErrors[id] = nil
    switch await services.editCaptureProposal(id, kind: kind, when: when) {
    case .ok(let new):
      touched.insert(id)
      if let i = proposals.firstIndex(where: { $0.id == id }) { proposals[i] = new }
      selected = RambleLogic.reconcile(selected: selected, old: old, new: new)
      declined.remove(id)
      if editingTime == id { editingTime = nil; timeDraft = "" }
      await refreshSlot(id)
    case .failure(let code, let message):
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { rowErrors[id] = message }
    }
  }

  func submitTime(_ id: String) async {
    let t = timeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    await edit(id, when: t)
  }

  // MARK: Anlegen

  /// Legt genau diese Vorschläge an. `all`: „Alle anlegen“ (ohne Überschneidung + ausdrücklich Gewählte), sonst nur die Gewählten.
  func create(all: Bool) async {
    let ids = all ? RambleLogic.allIds(proposals, selected: selected) : RambleLogic.chosenIds(proposals, selected: selected)
    await confirm(ids)
  }

  private func confirm(_ ids: [String]) async {
    guard !ids.isEmpty, !busy else { return }
    busy = true
    defer { busy = false }
    notice = nil
    switch await services.confirmCapture(ids: ids) {
    case .ok(let done):
      let before = proposals
      let doneIds = Set(done.created.map(\.id))
      created += done.created.filter { c in !created.contains { $0.id == c.id } }
      undoneIds.subtract(doneIds)
      let newFailures = done.failed.map { f in
        Failure(id: f.id, title: before.first { $0.id == f.id }?.title ?? "Eintrag", message: f.message)
      }
      // Ein früherer Fehlschlag, der jetzt klappt, verschwindet; neue kommen dazu.
      failures = failures.filter { !doneIds.contains($0.id) && !newFailures.map(\.id).contains($0.id) } + newFailures
      let failedIds = Set(failures.map(\.id))
      proposals = before.filter { !doneIds.contains($0.id) }
      skipped = proposals.filter { !failedIds.contains($0.id) }
      phase = .created
      if !done.created.isEmpty { showToast(done.created.count) }
    case .failure(let code, let message):
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { notice = message }
    }
  }

  /// „Nochmal“ bei einem fehlgeschlagenen Eintrag.
  func retry(_ id: String) async { await confirm([id]) }

  /// Nimmt alles zurück, was dieses Anlegen angelegt hat (neuester Schritt zuerst über den Rückgängig-Stapel).
  /// Je Eintrag geht das nicht sauber: der Kern kennt je Eintrag keine Kennung für die Oberfläche.
  func undoAll() async {
    guard phase == .created, !undone, !busy else { return }
    busy = true
    defer { busy = false }
    toast = nil
    // Mit dem Kern (RambleServices): je Eintrag über die Aktivität, ohne Rücksicht auf die Stapel-Reihenfolge.
    if let extra {
      for p in created where !undoneIds.contains(p.id) {
        switch await extra.undoCaptured(p.id) {
        case .ok: undoneIds.insert(p.id)
        case .failure(let code, let message):
          if RambleLogic.isLocked(code: code) { lockedSeen = true }
          notice = undoneIds.isEmpty ? message : "\(undoneIds.count) von \(created.count) zurückgenommen. \(message)"
          return
        }
      }
      return
    }
    var steps = 0
    for p in created.reversed() where !undoneIds.contains(p.id) {
      switch await services.undoLast() {
      case .ok(let label):
        steps += 1
        if label != RambleLogic.undoLabel(p.kind) {
          notice = "Nach \(steps) \(steps == 1 ? "Schritt" : "Schritten") angehalten: zuletzt wurde „\(label)“ zurückgenommen."
          return
        }
        undoneIds.insert(p.id)
      case .failure(let code, let message):
        if RambleLogic.isLocked(code: code) { lockedSeen = true }
        notice = undoneIds.isEmpty ? message : "\(undoneIds.count) von \(created.count) zurückgenommen. \(message)"
        return
      }
    }
  }

  // MARK: Tastatur

  func moveCursor(_ delta: Int) { cursor = RambleLogic.moveCursor(ids: proposals.map(\.id), current: cursor, delta: delta) }

  /// Leertaste: Haken der Zeile unter dem Zeiger umschalten (bei Überschneidung wie ein Klick auf den Haken).
  func toggleCursor() { if let cursor { toggle(cursor) } }

  // MARK: Rückgängig je Eintrag, Toast

  /// „Rückgängig“ an einer Zeile: nimmt genau diesen Eintrag zurück, die anderen bleiben.
  func undoOne(_ id: String) async {
    guard let extra, !undoneIds.contains(id), created.contains(where: { $0.id == id }), !busy else { return }
    busy = true
    defer { busy = false }
    notice = nil
    switch await extra.undoCaptured(id) {
    case .ok: undoneIds.insert(id)
    case .failure(let code, let message):
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { notice = message }
    }
  }

  private func showToast(_ n: Int) {
    toast = n
    toastTask?.cancel()
    toastTask = Task { [weak self] in
      guard let self else { return }
      await sleeper(Self.toastSeconds)
      guard !Task.isCancelled else { return }
      toast = nil
    }
  }

  func dismissToast() { toastTask?.cancel(); toast = nil }

  // MARK: Doch anlegen, Wiederherstellen

  /// „Doch anlegen“: ein nicht angelegter Vorschlag (abgewählt oder Überschneidung abgelehnt) wird jetzt angelegt.
  /// Der Vorschlag steht noch im Kern; ein Termin mit Überschneidung gilt als bewusst gewählt (die Zeile hat sie gezeigt).
  func createLater(_ id: String) async {
    guard let p = proposals.first(where: { $0.id == id }) else { return }
    touched.insert(id)
    selected.insert(id)
    declined.remove(p.id)
    await confirm([id])
  }

  /// „Wiederherstellen“: legt einen zurückgenommenen Eintrag NEU an (der Kern kennt kein Zurück-Zurück).
  func restore(_ id: String) async {
    guard let extra, undoneIds.contains(id), let p = created.first(where: { $0.id == id }), !busy else { return }
    busy = true
    defer { busy = false }
    notice = nil
    switch await extra.restoreCapture(p) {
    case .ok(let done):
      if done.created.contains(where: { $0.id == id }) {
        undoneIds.remove(id)
      } else {
        notice = "„\(p.title)“ ließ sich nicht wiederherstellen: \(done.failed.first?.message ?? "unbekannter Fehler")"
      }
    case .failure(let code, let message):
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { notice = message }
    }
  }

  func restoreAll() async {
    for p in created where undoneIds.contains(p.id) { await restore(p.id) }
  }

  // MARK: Kalender und Verschiebe-Vorschlag

  /// Kalenderliste und Vorschläge nach dem Zerlegen laden (still, ohne Fehlermeldung).
  private func loadExtras() async {
    guard let extra else { return }
    calendars = await extra.captureCalendars()
    categories = await services.state().settings.taskCategories
    for p in proposals where p.kind == .event && !p.conflicts.isEmpty { await refreshSlot(p.id) }
  }

  /// Hat der Termin eine Überschneidung, fragt das den Code nach der nächsten freien Zeit; sonst entfällt der Vorschlag.
  private func refreshSlot(_ id: String) async {
    guard let extra else { return }
    guard let p = proposals.first(where: { $0.id == id }), p.kind == .event, !p.conflicts.isEmpty else { slots[id] = nil; return }
    if case .ok(let slot) = await extra.captureSlot(id) { slots[id] = slot } else { slots[id] = nil }
  }

  /// „16:00 nehmen“: übernimmt die vorgeschlagene Zeit; der Haken kommt nur, wenn danach nichts mehr überschneidet.
  func takeSlot(_ id: String) async {
    guard let extra, case .free(let start, _)? = slots[id], let old = proposals.first(where: { $0.id == id }) else { return }
    rowErrors[id] = nil
    switch await extra.setCaptureTime(id, start: start) {
    case .ok(let new):
      touched.insert(id)
      if let i = proposals.firstIndex(where: { $0.id == id }) { proposals[i] = new }
      declined.remove(id)
      if new.conflicts.isEmpty { selected.insert(id) } else { selected = RambleLogic.reconcile(selected: selected, old: old, new: new) }
      await refreshSlot(id)
    case .failure(let code, let message):
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { rowErrors[id] = message }
    }
  }

  /// Anderen Kalender für einen Termin wählen; die Überschneidungs-Prüfung läuft neu.
  func setCalendar(_ id: String, _ calendar: String) async {
    guard let extra, let old = proposals.first(where: { $0.id == id }) else { return }
    rowErrors[id] = nil
    switch await extra.setCaptureCalendar(id, calendar: calendar) {
    case .ok(let new):
      touched.insert(id)
      if let i = proposals.firstIndex(where: { $0.id == id }) { proposals[i] = new }
      selected = RambleLogic.reconcile(selected: selected, old: old, new: new)
      await refreshSlot(id)
    case .failure(let code, let message):
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { rowErrors[id] = message }
    }
  }

  /// „Anderen Kalender“ bei einem fehlgeschlagenen Termin: Kalender wechseln und gleich erneut anlegen.
  func retry(_ id: String, calendar: String) async {
    await setCalendar(id, calendar)
    if rowErrors[id] == nil { await confirm([id]) }
  }

  /// Kategorie einer Aufgabe setzen (nil = keine); gesetzt wird sie beim Anlegen.
  func setCategory(_ id: String, _ category: String?) async {
    guard let extra else { return }
    rowErrors[id] = nil
    switch await extra.setCaptureCategory(id, category: category) {
    case .ok(let new):
      touched.insert(id)
      if let i = proposals.firstIndex(where: { $0.id == id }) { proposals[i] = new }
    case .failure(let code, let message):
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { rowErrors[id] = message }
    }
  }

  func categoryName(_ p: CaptureProposal) -> String? { p.category.flatMap { id in categories.first { $0.id == id }?.name } }

  /// Name des Kalenders, in den der Termin geschrieben wird.
  func calendarName(_ p: CaptureProposal) -> String? {
    (p.calendar.flatMap { id in calendars.first { $0.id == id } } ?? calendars.first { $0.isDefault })?.name
  }

  /// Kalender, die für diesen Termin noch zur Wahl stehen (nicht der jetzige).
  func otherCalendars(_ p: CaptureProposal) -> [CaptureCalendar] {
    let current = p.calendar ?? calendars.first { $0.isDefault }?.id
    return calendars.filter { $0.id != current }
  }

  // MARK: Live-Liste

  /// Diktat beginnt: die Liste darf mitwachsen (nur ohne Sperre und nur mit einem Kern, der es kann).
  func beginLive() {
    guard extra != nil, phase == .idle, !liveActive else { return }
    liveActive = true
    liveStartedAt = clock.now()
    heardSeconds = nil
    gate = RambleLiveGate()
    touched = []
  }

  /// Neuer Zwischenstand des Diktats. Entprellt: Satzende oder Pause, höchstens alle paar Sekunden ein Lauf.
  func liveFeed(_ text: String) {
    guard liveActive, !lockedSeen else { return }
    // Nur, wenn es nach mehreren Dingen aussieht; ein einzelner Gedanke bleibt ein Gedanke.
    guard RambleLogic.looksLikeMany(text) else { _ = gate.feed(text, now: clock.now()); return }
    schedule(gate.feed(text, now: clock.now()))
  }

  private func schedule(_ decision: RambleLiveGate.Decision) {
    wakeTask?.cancel()
    wakeTask = nil
    switch decision {
    case .idle: break
    case .run: Task { [weak self] in await self?.runLive() }
    case .wait(let seconds):
      wakeTask = Task { [weak self] in
        guard let self else { return }
        await sleeper(seconds)
        guard !Task.isCancelled, liveActive else { return }
        schedule(gate.decide(clock.now()))
      }
    }
  }

  private func runLive() async {
    guard let extra, liveActive, !liveRunning else { return }
    liveRunning = true
    defer { liveRunning = false }
    let text = gate.text
    gate.ran(at: clock.now())
    let result = await extra.liveCaptureProposals(text: text, protecting: touched, final: false)
    guard liveActive, !finalizing else { return }
    switch result {
    case .ok(let list): applyLive(list, text: text)
    case .failure(let code, _):
      if RambleLogic.isLocked(code: code) { lockedSeen = true; stopLive() }  // sonst (verworfen …) bleibt die Liste, wie sie war
    }
    if liveActive { schedule(gate.decide(clock.now())) }
  }

  private func applyLive(_ list: [CaptureProposal], text: String) {
    guard !list.isEmpty else { return }
    selected = RambleLogic.liveSelection(old: proposals, new: list, selected: selected)
    // Neue Zeilen sind gewählt; vom Nutzer Abgewähltes bleibt abgewählt (die Kennung bleibt gleich).
    proposals = list
    declined = declined.intersection(list.map(\.id))
    heard = text
    truncated = RambleLogic.isTruncated(inputChars: text.count, proposals: list.count)
    if phase == .idle { phase = .live }
  }

  /// Notaus oder Abbruch: das Mitwachsen endet, die Zeilen bleiben (als Liste) lesbar stehen.
  func stopLive() {
    liveActive = false
    wakeTask?.cancel()
    wakeTask = nil
    if phase == .live { phase = .list }
  }

  /// Diktat zu Ende: eine endgültige Zerlegung mit Modell und Kalenderprüfung, vorhandene Auswahl bleibt.
  /// Ohne Zeilen bis hierher geht es wie bisher (viel gesagt: Liste, sonst bleibt der Text im Feld).
  func finishLive(_ text: String) async {
    guard liveActive else { return }
    if let start = liveStartedAt { heardSeconds = Int(clock.now().timeIntervalSince(start)) }
    stopLive()
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if proposals.isEmpty { if RambleLogic.looksLikeMany(input) { sort(input) }; return }
    guard !input.isEmpty, let extra else { return }
    phase = .live  // Zeilen bleiben sichtbar, bis das Ergebnis da ist
    finalizing = true
    heard = input
    let result = await extra.liveCaptureProposals(text: input, protecting: touched, final: true)
    guard finalizing else { return }  // inzwischen verworfen
    finalizing = false
    switch result {
    case .ok(let list):
      selected = RambleLogic.liveSelection(old: proposals, new: list, selected: selected)
      proposals = list
      declined = declined.intersection(list.map(\.id))
      truncated = RambleLogic.isTruncated(inputChars: input.count, proposals: list.count)
      rowErrors = [:]
      let state = await services.state()
      fallback = RambleLogic.fallbackReason(model: state.settings.llmModel, limitReached: state.usage.limitReached)
      phase = list.isEmpty ? .empty : .list
      await loadExtras()
    case .failure(let code, let message):
      // Die Zeilen aus dem Diktat bleiben als Liste stehen.
      phase = .list
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { notice = message }
    }
  }

  // MARK: Ende

  /// Verwirft die offene Liste im Kern; nichts wird angelegt.
  func discard() {
    sortTask?.cancel()
    wakeTask?.cancel()
    toastTask?.cancel()
    services.discardCaptureProposals()
    reset()
  }

  /// Nur für Bilder und Prüfungen: Zustand direkt setzen.
  func preview(phase: Phase, proposals: [CaptureProposal] = [], selected: Set<String>? = nil, declined: Set<String> = [],
               heard: String = "", fallback: RambleLogic.Fallback? = nil, truncated: Bool = false,
               created: [CaptureProposal] = [], failures: [Failure] = [], skipped: [CaptureProposal] = [],
               undone: Bool = false, undoneIds: Set<String> = [], notice: String? = nil,
               calendars: [CaptureCalendar] = [], categories: [TaskCategoryDef] = [], slots: [String: CaptureSlot] = [:], listening: Bool = false,
               finalizing: Bool = false, restorable: Bool = false, elapsed: Int? = nil, heardSeconds: Int? = nil, toast: Int? = nil) {
    previewRestore = restorable; previewElapsed = elapsed; self.heardSeconds = heardSeconds; self.toast = toast
    self.phase = phase; self.proposals = proposals
    self.selected = selected ?? RambleLogic.defaultSelection(proposals)
    self.declined = declined; self.heard = heard; self.fallback = fallback; self.truncated = truncated
    self.created = created; self.failures = failures; self.skipped = skipped
    self.undoneIds = undone ? Set(created.map(\.id)) : undoneIds
    self.notice = notice; self.categories = categories; self.calendars = calendars; self.slots = slots
    self.liveActive = listening; self.finalizing = finalizing
  }

  /// Zurück in die Eingabe (Zusammenfassung schließen, Liste bleibt im Kern nicht offen).
  func reset() {
    phase = .idle
    proposals = []; selected = []; declined = []; created = []; failures = []; skipped = []
    undoneIds = []; truncated = false; fallback = nil; notice = nil; rowErrors = [:]
    editingTime = nil; timeDraft = ""
    toast = nil; toastTask?.cancel(); cursor = nil; calendars = []; slots = [:]; touched = []; liveActive = false; finalizing = false; liveRunning = false
    wakeTask?.cancel(); wakeTask = nil
  }
}

extension RambleLogic {
  /// Bezeichnung, mit der der Kern den Rückgängig-Schritt je Art anlegt (siehe `createdSnapshot`).
  static func undoLabel(_ k: CaptureKind) -> String {
    switch k { case .task: "Aufgabe angelegt"; case .event: "Termin angelegt"; case .note: "Notiz angelegt" }
  }
}
