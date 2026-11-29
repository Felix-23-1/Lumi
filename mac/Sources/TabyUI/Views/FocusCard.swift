// Fokus-Timer in "Heute": Start sitzt an der Jetzt-Linie (die laufende Sitzung zeigt `RunningFocusRow`). Die Restzeit-Rechnung
// ist rein (bekommt `now`); nur die Anzeige nutzt die echte Uhr (TimelineView, 1 s, nur solange ein Fokus läuft).
import SwiftUI
import TabyCore

enum FocusLogic {
  static func remaining(endsAt: String, now: Date) -> Int {
    guard let end = LocalTime.parse(endsAt) else { return 0 }
    return max(0, Int(end.timeIntervalSince(now).rounded(.down)))
  }

  static func format(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return String(format: "%02d:%02d", s / 60, s % 60)
  }

  static func todayLine(_ minutes: Int) -> String? {
    guard minutes > 0 else { return nil }
    if minutes < 60 { return "Heute fokussiert: \(minutes) Min" }
    return "Heute fokussiert: \(minutes / 60) Std \(minutes % 60) Min"
  }
}

/// Läuft ein Fokus: eine ruhige Zeile mit Akzentpunkt, Titel, Zeit (tabellarisch) und Pause/Beenden.
struct RunningFocusRow: View {
  let focus: FocusSession
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    // Vorschau: feste Zeit ohne TimelineView (der Bildrenderer zeichnet sie nicht).
    if snapshot {
      row(now: (LocalTime.parse(focus.startedAt) ?? Date()).addingTimeInterval(Double(focus.minutes) * 24))
    } else {
      TimelineView(.periodic(from: .now, by: 1)) { ctx in row(now: ctx.date) }
    }
  }

  private func row(now: Date) -> some View {
    let f = focus
    // Angehalten: die Zeit steht auf dem Stand vom Anhalten.
    let at = f.pausedAt.flatMap(LocalTime.parse) ?? now
    let left = FocusLogic.remaining(endsAt: f.endsAt, now: at)
    return Group {
      RuhigRow {
        RuhigDot(kind: f.pausedAt == nil ? .accent : .off)
        Text(f.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        Text(FocusLogic.format(left)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary)
        Button(f.pausedAt == nil ? "Pause" : "Weiter") {
          Task { if f.pausedAt == nil { await model.services.pauseFocus() } else { await model.services.resumeFocus() }
                 await model.refresh() }
        }.buttonStyle(RuhigLinkStyle())
        Button("Beenden") { Task { await model.services.stopFocus(); await model.refresh() } }
          .buttonStyle(RuhigLinkStyle(muted: true))
      }
      .accessibilityElement(children: .contain)
    }
  }
}

/// „Pause“: fragt, wie lange; danach rücken die späteren Aufgaben des Tages um die Pause nach.
struct PauseMenu: View {
  var iconOnly = false
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  static let steps = [5, 10, 15, 20, 30, 45, 60]

  var body: some View {
    if snapshot {
      label
    } else {
      Menu {
        ForEach(Self.steps, id: \.self) { m in
          Button("\(m) Min") { start(m) }
        }
      } label: { label }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Pause machen – Aufgaben rücken nach")
    }
  }

  @ViewBuilder private var label: some View {
    if iconOnly {
      Image(systemName: "cup.and.saucer.fill").foregroundStyle(Theme.secondary)
    } else {
      Label("Pause", systemImage: "cup.and.saucer.fill")
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Theme.secondary)
    }
  }

  private func start(_ minutes: Int) {
    Task {
      _ = await model.services.startBreak(minutes: minutes)
      await model.refresh()
    }
  }
}
