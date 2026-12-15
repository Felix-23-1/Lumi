// Drauflosreden (J2): Zustand und Abläufe der Vorschlagsliste (ohne SwiftUI, gegen `TabyServices` prüfbar).
// Der Kern zerlegt, prüft Konflikte und legt an; hier steht nur, was die Oberfläche merkt: Auswahl, Entscheidungen
// zu Überschneidungen, Ergebnis des Anlegens. Nichts wird angelegt, bevor ausdrücklich bestätigt wird.
import Foundation
import SwiftUI
import TabyCore

@MainActor
final class RambleModel: ObservableObject {
  enum Phase: Equatable { case idle, sorting, list, empty, created }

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
  @Published private(set) var undone = false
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

  private let services: TabyServices
  private var sortTask: Task<Void, Never>?

  init(services: TabyServices) { self.services = services }

  var isActive: Bool { phase != .idle }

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
      phase = list.isEmpty ? .empty : .list
    case .failure(let code, let message):
      phase = .idle
      if RambleLogic.isLocked(code: code) { lockedSeen = true } else { notice = message }
    }
  }

  /// „Abbrechen“ während des Sortierens: der Text bleibt im Feld.
  func cancelSorting() {
    sortTask?.cancel()
    guard phase == .sorting else { return }
    phase = .idle
    services.discardCaptureProposals()
  }

  // MARK: Auswahl

  func toggle(_ id: String) {
    guard let p = proposals.first(where: { $0.id == id }) else { return }
    if selected.contains(id) {
      selected.remove(id)
      if !p.conflicts.isEmpty { declined.insert(id) }
    } else {
      selected.insert(id)
      declined.remove(id)
    }
  }

  /// „Trotzdem anlegen“: ausdrückliche Wahl für einen Vorschlag mit Überschneidung.
  func acceptConflict(_ id: String) { selected.insert(id); declined.remove(id) }
  func declineConflict(_ id: String) { selected.remove(id); declined.insert(id) }
  /// „Ändern“: zurück zur offenen Frage.
  func reopenConflict(_ id: String) { selected.remove(id); declined.remove(id) }

  func selectAll() { selected = RambleLogic.defaultSelection(proposals); declined = [] }
  func selectNone() { selected = [] }

  // MARK: Ändern

  /// Art oder Uhrzeit eines offenen Vorschlags ändern; der Kern prüft Überschneidungen neu.
  func edit(_ id: String, kind: CaptureKind? = nil, when: String? = nil) async {
    guard let old = proposals.first(where: { $0.id == id }) else { return }
    rowErrors[id] = nil
    switch await services.editCaptureProposal(id, kind: kind, when: when) {
    case .ok(let new):
      if let i = proposals.firstIndex(where: { $0.id == id }) { proposals[i] = new }
      selected = RambleLogic.reconcile(selected: selected, old: old, new: new)
      declined.remove(id)
      if editingTime == id { editingTime = nil; timeDraft = "" }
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
      created += done.created
      let newFailures = done.failed.map { f in
        Failure(id: f.id, title: before.first { $0.id == f.id }?.title ?? "Eintrag", message: f.message)
      }
      // Ein früherer Fehlschlag, der jetzt klappt, verschwindet; neue kommen dazu.
      failures = failures.filter { !doneIds.contains($0.id) && !newFailures.map(\.id).contains($0.id) } + newFailures
      let failedIds = Set(failures.map(\.id))
      proposals = before.filter { !doneIds.contains($0.id) }
      skipped = proposals.filter { !failedIds.contains($0.id) }
      phase = .created
      undone = false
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
    var reverted = 0
    for p in created.reversed() {
      switch await services.undoLast() {
      case .ok(let label):
        reverted += 1
        if label != RambleLogic.undoLabel(p.kind) {
          notice = "Nach \(reverted) \(reverted == 1 ? "Schritt" : "Schritten") angehalten: zuletzt wurde „\(label)“ zurückgenommen."
          return finishUndo(reverted)
        }
      case .failure(let code, let message):
        if RambleLogic.isLocked(code: code) { lockedSeen = true }
        notice = reverted == 0 ? message : "\(reverted) von \(created.count) zurückgenommen. \(message)"
        return finishUndo(reverted)
      }
    }
    finishUndo(reverted)
  }

  private func finishUndo(_ n: Int) { undone = n > 0 }

  // MARK: Ende

  /// Verwirft die offene Liste im Kern; nichts wird angelegt.
  func discard() {
    sortTask?.cancel()
    services.discardCaptureProposals()
    reset()
  }

  /// Nur für Bilder und Prüfungen: Zustand direkt setzen.
  func preview(phase: Phase, proposals: [CaptureProposal] = [], selected: Set<String>? = nil, declined: Set<String> = [],
               heard: String = "", fallback: RambleLogic.Fallback? = nil, truncated: Bool = false,
               created: [CaptureProposal] = [], failures: [Failure] = [], skipped: [CaptureProposal] = [],
               undone: Bool = false, notice: String? = nil) {
    self.phase = phase; self.proposals = proposals
    self.selected = selected ?? RambleLogic.defaultSelection(proposals)
    self.declined = declined; self.heard = heard; self.fallback = fallback; self.truncated = truncated
    self.created = created; self.failures = failures; self.skipped = skipped; self.undone = undone; self.notice = notice
  }

  /// Zurück in die Eingabe (Zusammenfassung schließen, Liste bleibt im Kern nicht offen).
  func reset() {
    phase = .idle
    proposals = []; selected = []; declined = []; created = []; failures = []; skipped = []
    undone = false; truncated = false; fallback = nil; notice = nil; rowErrors = [:]
    editingTime = nil; timeDraft = ""
  }
}

extension RambleLogic {
  /// Bezeichnung, mit der der Kern den Rückgängig-Schritt je Art anlegt (siehe `createdSnapshot`).
  static func undoLabel(_ k: CaptureKind) -> String {
    switch k { case .task: "Aufgabe angelegt"; case .event: "Termin angelegt"; case .note: "Notiz angelegt" }
  }
}
