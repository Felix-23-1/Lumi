// Bausteine der dritten Runde: Rückgängig-Leiste, Wiederholen-Menü, Suchfeld mit Treffern,
// Kurzzeit-Timer (Menü, eigene Minuten, laufende Timer). Logik dazu steht in ViewSupportLogic.swift.
import AppKit
import SwiftUI
import TabyCore

/// Leiste unten in Heute und Aufgaben, solange es eine rückgängig machbare Aktion gibt.
struct UndoBanner: View {
  /// Bezeichnung des neuesten Schritts.
  let label: String
  @EnvironmentObject private var model: AppModel
  @State private var busy = false
  @State private var error: String?

  /// Ältere Schritte (neueste zuerst ohne den ersten); „Rückgängig“ nimmt immer den obersten.
  private var older: [String] { Array((model.state?.undoLabels ?? []).dropFirst()) }

  @State private var shown = false
  @Environment(\.accessibilityReduceMotion) private var reduce

  /// Toast (§5): s3, Radius 12, Schatten, mittig; 320 ms Einblenden mit 6 pt Hochgleiten.
  var body: some View {
    VStack(spacing: 6) {
      HStack(spacing: 10) {
        Text(label)
          .font(.system(size: 13))
          .foregroundStyle(Theme.text)
          .lineLimit(1)
        if !older.isEmpty {
          Menu {
            Text("Rückgängig nimmt jeweils den obersten Schritt.")
            ForEach(Array(older.enumerated()), id: \.offset) { _, item in Text(item) }
          } label: {
            Text("+\(older.count)")
              .font(.system(size: 12))
              .foregroundStyle(Theme.tertiary)
          }
          .menuStyle(.borderlessButton)
          .menuIndicator(.hidden)
          .fixedSize()
          .accessibilityLabel("\(older.count) ältere Schritte")
        }
        Button("Rückgängig", action: undo)
          .buttonStyle(RuhigLinkStyle())
          .disabled(busy)
          .accessibilityLabel("\(label) rückgängig machen")
      }
      .padding(.horizontal, 14)
      .frame(minHeight: 40)
      .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface3))
      .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
      if let error { Banner(symbol: "exclamationmark.circle", text: error, tint: Theme.warn) }
    }
    .frame(maxWidth: .infinity)
    .opacity(shown ? 1 : 0)
    .offset(y: shown || reduce ? 0 : 6)
    .onAppear { withAnimation(Theme.ease(0.32)) { shown = true } }
  }

  private func undo() {
    busy = true
    error = nil
    Task {
      let r = await model.services.undoLast()
      // Nach Erfolg hat der Kern das Rückgängig-Etikett gelöscht; die Leiste verschwindet mit dem Neuladen.
      await model.refresh()
      busy = false
      error = r.errorMessage
    }
  }
}

/// Wiederholen-Menü: Nie / Täglich / Werktags / Wöchentlich / Monatlich.
struct RecurrenceMenu: View {
  @Binding var recurrence: TaskRecurrence?
  var showsTitle = false
  /// In Vorschauen (Snapshots) nur die Anzeige: das Menü zeichnet der Renderer als Platzhalter.
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    if snapshot {
      label
    } else {
      Menu {
        option(nil)
        ForEach(TaskRecurrence.allCases, id: \.self) { option($0) }
      } label: {
        label
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .help("Wiederholen")
      .accessibilityLabel("Wiederholen, \(ViewSupportLogic.recurrenceTitle(recurrence))")
    }
  }

  @ViewBuilder private var label: some View {
    if showsTitle {
      Label("Wiederholen: \(ViewSupportLogic.recurrenceTitle(recurrence))", systemImage: "arrow.triangle.2.circlepath")
        .font(.system(size: 11, weight: .regular))
        .foregroundStyle(recurrence == nil ? Theme.secondary : Theme.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Theme.capsule))
    } else {
      Image(systemName: "arrow.triangle.2.circlepath")
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(recurrence == nil ? Theme.secondary : Theme.accent)
        .frame(width: 22, height: 22)
        .background(Circle().fill(Theme.capsule))
    }
  }

  @ViewBuilder private func option(_ r: TaskRecurrence?) -> some View {
    Button { recurrence = r } label: {
      if recurrence == r {
        Label(ViewSupportLogic.recurrenceTitle(r), systemImage: "checkmark")
      } else {
        Text(ViewSupportLogic.recurrenceTitle(r))
      }
    }
  }
}

/// Timer-Knopf in der Kopfzeile: feste Minuten oder "Eigene…".
struct QuickTimerMenu: View {
  let onStart: (Int) -> Void
  let onCustom: () -> Void

  var body: some View {
    Menu {
      ForEach(ViewSupportLogic.timerPresets, id: \.self) { m in
        Button("\(m) Min") { onStart(m) }
          .accessibilityLabel("\(m) Minuten Timer starten")
      }
      Divider()
      Button("Eigene…", action: onCustom)
    } label: {
      Image(systemName: "timer")
        .font(.system(size: 11))
        .foregroundStyle(Theme.secondary)
        .frame(width: 24, height: 24)
        .background(Circle().fill(Theme.capsule))
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .help("Timer")
    .accessibilityLabel("Timer")
  }
}

/// Eigene Minuten (1 bis 720) per Eingabe; Enter oder der Knopf startet.
struct CustomTimerRow: View {
  let onStart: (Int) -> Void
  @State private var text = ""

  var body: some View {
    InputCapsule(placeholder: "Minuten, 1 bis 720", text: $text) {
      Button(action: start) { Image(systemName: "play.fill") }
        .buttonStyle(RoundIconButtonStyle(size: 26, filled: true))
        .disabled(ViewSupportLogic.customMinutes(text) == nil)
        .accessibilityLabel("Timer starten")
    }
    .onSubmit(start)
  }

  private func start() {
    guard let m = ViewSupportLogic.customMinutes(text) else { return }
    text = ""
    onStart(m)
  }
}

/// Laufende Kurzzeit-Timer mit Restzeit; Restzeit wird alle 15 Sekunden neu berechnet.
struct RunningTimersList: View {
  let timers: [TabyTimer]
  /// Injizierte Uhrzeit (Snapshots); sonst die Zeit des Zeitplans.
  let now: String?
  let onCancel: (String) -> Void

  var body: some View {
    TimelineView(.periodic(from: .now, by: 15)) { context in
      let current = now ?? LocalTime.format(context.date)
      VStack(alignment: .leading, spacing: 2) {
        SectionHeader(symbol: "timer", title: "Timer", count: timers.count)
          .padding(.horizontal, 4)
        ForEach(timers) { t in
          HStack(spacing: 8) {
            Image(systemName: "timer")
              .font(.system(size: 11))
              .foregroundStyle(Theme.accent)
            Text(t.label)
              .font(.system(size: 13))
              .foregroundStyle(Theme.text)
              .lineLimit(1)
            Spacer(minLength: 4)
            Text(ViewSupportLogic.remainingText(endsAt: t.endsAt, now: current))
              .font(.system(size: 12, weight: .regular))
              .foregroundStyle(Theme.secondary)
              .monospacedDigit()
            Button { onCancel(t.id) } label: { Image(systemName: "xmark") }
              .buttonStyle(RoundIconButtonStyle(size: 22, tint: Theme.warn))
              .help("Timer abbrechen")
              .accessibilityLabel("Timer \(t.label) abbrechen")
          }
          .padding(.horizontal, 8)
          .padding(.vertical, 5)
        }
      }
    }
  }
}

/// Geschätzte Dauer einer Aufgabe: Menü mit festen Stufen, nil = Standard-Fokuszeit.
struct DurationMenu: View {
  @Binding var minutes: Int?
  var showsTitle = false
  @Environment(\.tabySnapshot) private var snapshot
  static let steps = [15, 30, 45, 60, 90, 120]

  static func title(_ m: Int?) -> String {
    guard let m else { return "Keine Dauer" }
    return m % 60 == 0 ? "\(m / 60) Std" : (m > 60 ? "\(m / 60) Std \(m % 60) Min" : "\(m) Min")
  }

  var body: some View {
    if snapshot {
      label
    } else {
      Menu {
        Button(Self.title(nil)) { minutes = nil }
        ForEach(Self.steps, id: \.self) { m in Button(Self.title(m)) { minutes = m } }
      } label: { label }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Dauer")
        .accessibilityLabel("Dauer, \(Self.title(minutes))")
    }
  }

  @ViewBuilder private var label: some View {
    if showsTitle || minutes != nil {
      Label(minutes.map { Self.title($0) } ?? "Dauer", systemImage: "hourglass")
        .font(.system(size: 11, weight: .regular))
        .foregroundStyle(minutes == nil ? Theme.secondary : Theme.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
    } else {
      Image(systemName: "hourglass").foregroundStyle(Theme.secondary)
    }
  }
}
