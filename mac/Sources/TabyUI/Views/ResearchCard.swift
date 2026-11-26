// Die Recherche-Karte in der Notch (statt des Schnellerfassungs-Feldes): wächst mit dem Inhalt –
// Eingabe, Fortschritt, Rückfragen mit Antwortfeld, Ergebnis. Die Hülle misst die Höhe (wie bei der Erfassung).
import SwiftUI
import TabyCore

public struct ResearchCard: View {
  @ObservedObject var session: ResearchSession
  let onDone: () -> Void
  let onOpenNote: (String) -> Void
  @FocusState private var focus: Field?
  @Environment(\.tabySnapshot) private var snapshot

  private enum Field { case query, answer }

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
    .animation(Theme.spring, value: session.phase)
    .animation(Theme.spring, value: session.steps.count)
    .onAppear { focus = session.phase == .asking ? .answer : .query }
    .onChange(of: session.phase) { _, p in
      if p == .asking { focus = .answer } else if p == .input { focus = .query }
    }
    .onExitCommand { onDone() }
  }

  // MARK: Eingabe

  private var inputView: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: "text.magnifyingglass").font(.system(size: 12)).foregroundStyle(Theme.amber)
        queryField
        Button { session.submitQuery() } label: {
          Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold))
            .frame(width: 26, height: 26)
            .background(Circle().fill(session.canSubmitQuery ? Color.white : Color.white.opacity(0.25)))
            .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
        .disabled(!session.canSubmitQuery)
        .accessibilityLabel("Recherche starten")
      }
      .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 4)
      .background(Capsule().fill(Theme.raised))
      Text("Frage oder Notiz von der Chefin eingeben · \(session.limitsLine)")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
    }
  }

  @ViewBuilder private var queryField: some View {
    let placeholder = "Worum geht es? (z. B. „Können wir weclapp per Handy steuern?“)"
    if snapshot {
      Text(session.queryDraft.isEmpty ? placeholder : session.queryDraft)
        .font(.system(size: 14)).foregroundStyle(session.queryDraft.isEmpty ? Theme.tertiary : Theme.text)
        .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
    } else {
      TextField(placeholder, text: $session.queryDraft)
        .textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(Theme.text)
        .focused($focus, equals: .query)
        .onSubmit { session.submitQuery() }
    }
  }

  // MARK: Warnung

  private var warningView: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label("Mögliche personenbezogene Daten", systemImage: "exclamationmark.triangle.fill")
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.amber)
      Text(session.warning?.summary ?? "").font(.system(size: 12)).foregroundStyle(Theme.secondary)
      Text(session.warning?.redacted ?? "")
        .font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(4)
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.raised))
      Text(session.warning?.source == .answer
           ? "Antworten gehen nur geschwärzt ans Modell." : "So würde der Text geschwärzt gesendet. Kundendaten gehören nicht in eine Recherche.")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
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
      if session.phase == .running && !snapshot { ProgressView().controlSize(.small) }
      Text(session.phase == .asking ? "Rückfragen" : "Recherche läuft")
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      Text(session.roundLine).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
      Spacer(minLength: 0)
      Text(session.costLine).font(.system(size: 11, design: .rounded)).foregroundStyle(Theme.secondary)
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
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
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
            Text("•").foregroundStyle(Theme.amber)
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
        Text("Antworte in Stichpunkten · ⌘⏎ sendet").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
      }
    }
  }

  @ViewBuilder private var answerField: some View {
    let placeholder = "Deine Stichpunkte …"
    Group {
      if snapshot {
        Text(session.answerDraft.isEmpty ? placeholder : session.answerDraft)
          .foregroundStyle(session.answerDraft.isEmpty ? Theme.tertiary : Theme.text)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        TextField(placeholder, text: $session.answerDraft, axis: .vertical)
          .textFieldStyle(.plain).lineLimit(2...6)
          .focused($focus, equals: .answer)
      }
    }
    .font(.system(size: 13))
    .padding(.horizontal, 10).padding(.vertical, 8)
    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raised))
  }

  // MARK: Fertig

  private var finishedView: some View {
    let out = session.outcome
    let good = out?.status == .done
    return VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: good ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
          .foregroundStyle(good ? Theme.green : Theme.amber)
        Text(good ? "Recherche fertig" : "Recherche beendet").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
        Spacer(minLength: 0)
        Text(session.costLine).font(.system(size: 11, design: .rounded)).foregroundStyle(Theme.secondary)
      }
      Text(out?.message ?? "").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if (out?.unknownCostResponses ?? 0) > 0 {
        Text("Der Anbieter hat nicht alle Kosten gemeldet; das Rundenlimit galt trotzdem.")
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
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
