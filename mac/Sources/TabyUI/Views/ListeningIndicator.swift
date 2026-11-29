// Anzeige einer laufenden Mitschrift: in der geschlossenen Notch rechts ein Punkt mit der Zeit
// (wie der Fokus-Countdown), in der offenen Insel eine Leiste unten mit „Aufgabe!“ und „Stopp“.
// Die Aufnahme läuft nie unsichtbar.
import SwiftUI
import TabyCore

/// Ruhiger Aufnahme-Punkt: Akzent, mit einem Ring, der alle 2 s ausläuft (still bei reduzierter Bewegung).
struct ListeningPulseDot: View {
  var size: CGFloat = 6
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var pulse = false

  var body: some View {
    Circle().fill(Theme.accent).frame(width: size, height: size)
      .overlay(
        Circle().strokeBorder(Theme.accent, lineWidth: 1.5)
          .scaleEffect(pulse ? 2.4 : 1).opacity(pulse ? 0 : 0.8)
          .animation(reduce ? nil : .easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)
          .opacity(reduce ? 0 : 1))
      .onAppear { pulse = true }
      .accessibilityHidden(true)
  }
}

/// Geschlossene Notch: Akzent-Punkt und „mm:ss“.
struct ListeningBadge: View {
  let listening: MeetingListening
  let large: Bool
  @Environment(\.tabyNow) private var nowEnv

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { _ in
      HStack(spacing: 4) {
        ListeningPulseDot()
        Text(ListeningLogic.elapsedText(startedAt: listening.startedAt, now: NowResolver.now(nowEnv)))
          .font(.system(size: large ? 13 : 11, weight: .semibold))
          .monospacedDigit()
          .foregroundStyle(Theme.text)
      }
      .padding(.horizontal, 7).padding(.vertical, 3)
      .fixedSize()
      .help("Mitschrift läuft")
      .accessibilityLabel("Mitschrift läuft")
    }
  }
}

/// Offene Insel, unten: Laufzeit, Zeilen, „Aufgabe!“ (Merker) und „Stopp“.
struct ListeningStrip: View {
  let listening: MeetingListening
  let model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @State private var feedback: String?

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { _ in
      HStack(spacing: 8) {
        ListeningPulseDot(size: 7)
        Text("Mitschrift läuft · \(ListeningLogic.elapsedText(startedAt: listening.startedAt, now: NowResolver.now(nowEnv)))")
          .monospacedDigit()
          .lineLimit(1)
        Text(feedback ?? ListeningLogic.linesText(listening.lines))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
        Spacer(minLength: 0)
        Button("Aufgabe!") { markMoment() }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          .help("Die letzten Sekunden als Aufgabe merken")
        Button("Stopp") { stop() }
          .buttonStyle(PillButtonStyle(kind: .danger, compact: true))
      }
      .font(.system(size: 12))
      .foregroundStyle(Theme.text)
      .padding(.horizontal, 10).padding(.vertical, 6)
      .background(Capsule().fill(Theme.surface2))
      .padding(.horizontal, 14)
    }
  }

  private func markMoment() {
    Task {
      await model.services.markMeetingMoment()
      await model.refresh()
      feedback = "Merker gesetzt"
      try? await Task.sleep(for: .seconds(2))
      feedback = nil
    }
  }

  private func stop() {
    Task {
      await model.services.stopMeetingListening()
      await model.refresh()
    }
  }
}

/// Gesprächsmodus läuft: ruhiger Akzent-Punkt mit auslaufendem Ring, damit man weiß, dass Lumi zuhört.
/// Bei „Bewegung reduzieren“ steht er still.
struct VoiceListeningDot: View {
  var body: some View {
    ListeningPulseDot(size: 7)
      .padding(.horizontal, 7).padding(.vertical, 3)
      .help("Lumi hört zu")
      .accessibilityElement()
      .accessibilityLabel("Gespräch mit Lumi läuft, Lumi hört zu")
  }
}
