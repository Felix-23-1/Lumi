// Zustand der Recherche in der Notch: Eingabe → (Warnung bei Personendaten) → läuft → Rückfragen → fertig.
// Reine Logik ohne Fenster, damit sie sich prüfen lässt. Der Agent selbst läuft im Kern (`researchRun`);
// diese Klasse übersetzt seine Ereignisse in Anzeige und reicht die Antworten des Nutzers zurück.
import Foundation
import TabyCore

@MainActor
public final class ResearchSession: ObservableObject {
  public enum Phase: Equatable { case input, warning, running, asking, finished }

  /// Warnung vor Personendaten: in der Anfrage oder in einer Antwort auf Rückfragen.
  public struct Warning: Equatable {
    public enum Source: Equatable { case query, answer }
    public var source: Source
    public var text: String
    public var summary: String
    /// So würde der Text geschwärzt gesendet.
    public var redacted: String
  }

  public enum WarningChoice { case redact, sendAnyway, back }

  @Published public private(set) var phase: Phase = .input
  @Published public var queryDraft = ""
  @Published public var answerDraft = ""
  @Published public private(set) var warning: Warning?
  @Published public private(set) var steps: [String] = []
  @Published public private(set) var questions: [String] = []
  @Published public private(set) var round = 0
  @Published public private(set) var maxRounds = ResearchConfig.standard.maxRounds
  @Published public private(set) var costUsd = 0.0
  @Published public private(set) var outcome: ResearchOutcome?
  @Published public private(set) var config = ResearchConfig.standard

  /// Ereignisse des Agenten kommen von einem anderen Thread; sie werden der Reihe nach angestellt und auf dem
  /// Hauptthread abgearbeitet. Der Abschluss arbeitet vorher alles ab, damit nichts den Endstand überschreibt.
  private final class EventQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [ResearchEvent] = []
    func push(_ e: ResearchEvent) { lock.lock(); items.append(e); lock.unlock() }
    func take() -> [ResearchEvent] { lock.lock(); defer { lock.unlock() }; let all = items; items = []; return all }
  }

  private let services: TabyServices
  private let queue = EventQueue()
  private var task: Task<Void, Never>?
  private var pendingAnswer: CheckedContinuation<String?, Never>?
  /// Wird am Ende gerufen (Hinweis in der Notch, Notizen neu laden).
  var onFinished: ((ResearchOutcome) -> Void)?

  public init(services: TabyServices) { self.services = services }

  /// Für Vorschaubilder: setzt einen Zustand, ohne etwas zu starten.
  func setPreview(phase: Phase, query: String = "", answer: String = "", steps: [String] = [], questions: [String] = [],
                  round: Int = 0, costUsd: Double = 0, warning: Warning? = nil, outcome: ResearchOutcome? = nil) {
    self.phase = phase; queryDraft = query; answerDraft = answer; self.steps = steps; self.questions = questions
    self.round = round; self.costUsd = costUsd; self.warning = warning; self.outcome = outcome
  }

  // MARK: Anzeige

  public var isBusy: Bool { phase == .running || phase == .asking }
  public var canSubmitQuery: Bool { phase == .input && !queryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  public var canSubmitAnswer: Bool { phase == .asking && !answerDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  /// „0,07 $ (ca. 0,06 €) von 0,33 $“
  public var costLine: String {
    let spent = ResearchCost.format(usd: costUsd, eurPerUsd: config.eurPerUsd)
    return "\(spent) von \(ResearchCost.number(config.budgetUsd)) $"
  }

  /// „Runde 3 von 15“
  public var roundLine: String { round > 0 ? "Runde \(round) von \(maxRounds)" : "Startet …" }

  /// Zeile unter dem Eingabefeld: was begrenzt die Recherche.
  public var limitsLine: String {
    "Budget \(ResearchCost.format(usd: config.budgetUsd, eurPerUsd: config.eurPerUsd)) · höchstens \(config.maxRounds) Runden"
  }

  /// Die letzten Schritte für die Fortschrittsanzeige.
  public var recentSteps: [String] { Array(steps.suffix(4)) }

  // MARK: Eingabe

  /// Vorbelegung (z. B. aus dem Chat mit „/recherche …“); nur in der Eingabe.
  public func prefill(_ text: String) {
    guard phase == .input else { return }
    queryDraft = text
  }

  public func submitQuery() {
    guard canSubmitQuery else { return }
    let text = queryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    let findings = PIIFilter.scan(text)
    if findings.isEmpty { start(text); return }
    warning = Warning(source: .query, text: text, summary: PIIFilter.summary(findings),
                      redacted: PIIFilter.redact(text, findings: findings))
    phase = .warning
  }

  public func submitAnswer() {
    guard canSubmitAnswer else { return }
    let text = answerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    let findings = PIIFilter.scan(text)
    if findings.isEmpty { deliver(text); return }
    warning = Warning(source: .answer, text: text, summary: PIIFilter.summary(findings),
                      redacted: PIIFilter.redact(text, findings: findings))
    phase = .warning
  }

  public func resolveWarning(_ choice: WarningChoice) {
    guard phase == .warning, let w = warning else { return }
    warning = nil
    switch (w.source, choice) {
    case (.query, .redact): start(w.redacted)
    case (.query, .sendAnyway): start(w.text)
    case (.query, .back): phase = .input
    // Antworten gehen nur geschwärzt weiter (der Kern schwärzt sie ohnehin).
    case (.answer, .redact), (.answer, .sendAnyway): deliver(w.redacted)
    case (.answer, .back): phase = .asking
    }
  }

  // MARK: Ablauf

  private func start(_ text: String) {
    config = services.researchConfig()
    maxRounds = config.maxRounds
    steps = []; questions = []; round = 0; costUsd = 0; outcome = nil; answerDraft = ""
    phase = .running
    let services = self.services
    let queue = self.queue
    _ = queue.take()
    task = Task { [weak self] in
      let result = await services.researchRun(
        query: text,
        ask: { [weak self] qs in await self?.askUser(qs) },
        onEvent: { [weak self] event in
          queue.push(event)
          Task { @MainActor in self?.drainEvents() }
        })
      self?.finish(result)
    }
  }

  private func drainEvents() {
    for event in queue.take() { apply(event) }
  }

  private func apply(_ event: ResearchEvent) {
    switch event {
    case .round(let n, let of): round = n; maxRounds = of
    case .cost(let usd): costUsd = usd
    case .step(let text): steps.append(text)
    case .started, .question, .note, .finished: break
    }
  }

  /// Vom Agenten gerufen: Fragen zeigen und auf die Antwort warten (nil = abgebrochen).
  private func askUser(_ qs: [String]) async -> String? {
    if Task.isCancelled { return nil }
    questions = qs
    answerDraft = ""
    phase = .asking
    return await withCheckedContinuation { cont in pendingAnswer = cont }
  }

  private func deliver(_ text: String) {
    steps.append("Antwort gesendet")
    phase = .running
    let cont = pendingAnswer
    pendingAnswer = nil
    cont?.resume(returning: text)
  }

  private func finish(_ result: ResearchOutcome) {
    drainEvents()
    pendingAnswer?.resume(returning: nil); pendingAnswer = nil
    costUsd = result.costUsd
    outcome = result
    phase = .finished
    warning = nil
    onFinished?(result)
  }

  /// Bricht die laufende Recherche ab; in der Eingabe oder Warnung geht es nur zurück zur Eingabe.
  public func cancel() {
    switch phase {
    case .input, .finished: break
    case .warning:
      if warning?.source == .answer { warning = nil; phase = .asking } else { warning = nil; phase = .input }
    case .running, .asking:
      task?.cancel()
      let cont = pendingAnswer
      pendingAnswer = nil
      cont?.resume(returning: nil)
    }
  }

  /// Zurück zu einer leeren Eingabe (nach dem Ergebnis oder wenn nichts läuft).
  public func reset() {
    guard !isBusy else { return }
    task = nil
    phase = .input
    queryDraft = ""; answerDraft = ""; warning = nil; steps = []; questions = []
    round = 0; costUsd = 0; outcome = nil
  }
}
