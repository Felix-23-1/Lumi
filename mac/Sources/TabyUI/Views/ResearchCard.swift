// Die Recherche-Karte in der Notch (statt des Schnellerfassungs-Feldes): wächst mit dem Inhalt –
// Eingabe, Fortschritt, Rückfragen mit Antwortfeld, Ergebnis. Die Hülle misst die Höhe (wie bei der Erfassung).
import SwiftUI
import TabyCore

public struct ResearchCard: View {
  @ObservedObject var session: ResearchSession
  let onDone: () -> Void
  let onOpenNote: (String) -> Void
  @State private var queryTick = 0
  @State private var answerTick = 0
  @Environment(\.tabySnapshot) private var snapshot

  public init(session: ResearchSession, onDone: @escaping () -> Void, onOpenNote: @escaping (String) -> Void) {
    self.session = session; self.onDone = onDone; self.onOpenNote = onOpenNote
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      switch session.phase {
      case .input: inputView
      case .warning: warningView
      case .running: runningView
      case .asking: askingView
      case .finished: finishedView
      }
    }
    .padding(12)
    .frame(width: TabLayout.contentWidth, alignment: .leading)
    .calm(Theme.spring, value: session.phase)
    .calm(Theme.spring, value: session.steps.count)
    .onAppear { if session.phase == .asking { answerTick += 1 } else { queryTick += 1 } }
    .onChange(of: session.phase) { _, p in
      if p == .asking { answerTick += 1 } else if p == .input { queryTick += 1 }
    }
    .onExitCommand { onDone() }
  }

  // MARK: Eingabe

  private var inputView: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        AgentBot(kind: .research, state: .idle, size: 28)
        RuhigField(placeholder: "Worum geht es? (z. B. „Können wir weclapp per Handy steuern?“)", text: $session.queryDraft,
                   icon: "magnifyingglass", focusTick: queryTick, showsReturn: false,
                   onSubmit: { session.submitQuery() }) {
          Button { session.submitQuery() } label: { Image(systemName: "arrow.up") }
            .buttonStyle(RoundIconButtonStyle(size: 28, filled: session.canSubmitQuery))
            .disabled(!session.canSubmitQuery)
            .accessibilityLabel("Recherche starten")
        }
      }
      Text("Frage oder Notiz von der Chefin eingeben · \(session.limitsLine)")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
    }
  }

  // MARK: Warnung

  private var warningView: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        RuhigDot(kind: .warn)
        Text("Mögliche personenbezogene Daten").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      }
      Text(session.warning?.summary ?? "").font(.system(size: 12)).foregroundStyle(Theme.secondary)
      Text(session.warning?.redacted ?? "")
        .font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(4)
        .padding(.leading, 10).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 1) }
      Text(session.warning?.source == .answer
           ? "Antworten gehen nur geschwärzt ans Modell." : "So würde der Text geschwärzt gesendet. Kundendaten gehören nicht in eine Recherche.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      HStack(spacing: 8) {
        Button("Schwärzen und senden") { session.resolveWarning(.redact) }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        if session.warning?.source == .query {
          Button("Trotzdem senden") { session.resolveWarning(.sendAnyway) }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        }
        Button("Zurück") { session.resolveWarning(.back) }
          .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
      }
    }
  }

  // MARK: Läuft

  private var header: some View {
    HStack(spacing: 8) {
      AgentBot(kind: .research, state: session.phase == .running ? .working : .waiting, size: 28)
      Text(session.phase == .asking ? "Rückfragen" : "Recherche läuft")
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      Text(session.roundLine).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      Spacer(minLength: 0)
      Text(session.costLine).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .help("Ausgegeben von Budget dieser Anfrage")
    }
  }

  private var runningView: some View {
    VStack(alignment: .leading, spacing: 8) {
      header
      VStack(alignment: .leading, spacing: 3) {
        ForEach(Array(session.recentSteps.enumerated()), id: \.offset) { index, step in
          HStack(spacing: 6) {
            Image(systemName: index == session.recentSteps.count - 1 ? "ellipsis.circle" : "checkmark.circle")
              .font(.system(size: 10)).foregroundStyle(Theme.tertiary)
            Text(step).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
          }
        }
        if session.steps.isEmpty {
          Text("Lumi zerlegt die Anfrage …").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
      }
      HStack {
        Text("Du kannst die Karte schließen, die Recherche läuft weiter.")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        Spacer(minLength: 0)
        Button("Abbrechen") { session.cancel() }.buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
      }
    }
  }

  // MARK: Rückfragen

  private var askingView: some View {
    VStack(alignment: .leading, spacing: 8) {
      header
      VStack(alignment: .leading, spacing: 4) {
        ForEach(Array(session.questions.enumerated()), id: \.offset) { _, q in
          HStack(alignment: .top, spacing: 6) {
            RuhigDot(kind: .accent).padding(.top, 5)
            Text(q).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
          }
          .font(.system(size: 13))
        }
      }
      answerField
      HStack(spacing: 8) {
        Button("Antworten") { session.submitAnswer() }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          .disabled(!session.canSubmitAnswer)
          .keyboardShortcut(.return, modifiers: .command)
        Button("Abbrechen") { session.cancel() }.buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        Spacer(minLength: 0)
        Text("Antworte in Stichpunkten · ⌘⏎ sendet").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
    }
  }

  @ViewBuilder private var answerField: some View {
    InputCapsule(placeholder: "Deine Stichpunkte …", text: $session.answerDraft, focusTick: answerTick, grows: true) { EmptyView() }
  }

  // MARK: Fertig

  private var finishedView: some View {
    let out = session.outcome
    let good = out?.status == .done
    return VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        AgentBot(kind: .research, state: good ? .done : .error, size: 28)
        Text(good ? "Recherche fertig" : "Recherche beendet").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
        Spacer(minLength: 0)
        Text(session.costLine).font(.system(size: 12)).foregroundStyle(Theme.secondary)
      }
      Text(out?.message ?? "").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if (out?.unknownCostResponses ?? 0) > 0 {
        Text("Der Anbieter hat nicht alle Kosten gemeldet; das Rundenlimit galt trotzdem.")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
      HStack(spacing: 8) {
        if let id = out?.noteId {
          Button("Notiz öffnen") { onOpenNote(id) }.buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        }
        Button("Neue Recherche") { session.reset() }.buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button("Schließen") { onDone() }.buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
      }
    }
  }
}
