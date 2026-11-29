// Eingabepille: Fokusring und „hört zu“-Ring (Ruhig-Spec 2, 7, 9) und der Live-Text beim Diktieren.
// Die reinen Regeln (Deckkraft, Ausdehnung, Text zusammenfügen) stehen in ListenRing/LiveText.
import SwiftUI

enum ListenRing {
  /// Deckkraft ohne Pegel: atmet zwischen 25 % und 65 % in 2,8 s (`t` in Sekunden).
  static func breathing(at t: Double) -> Double {
    0.25 + 0.40 * (0.5 - 0.5 * cos(2 * .pi * t / 2.8))
  }

  /// Deckkraft des Rings: Pegel 0…1 → 25 %…85 %; ohne Pegel Atmen; bei „Bewegung reduzieren“ fest 60 %.
  static func opacity(level: Float?, reduceMotion: Bool, t: Double = 0) -> Double {
    if reduceMotion { return 0.6 }
    guard let level else { return breathing(at: t) }
    return 0.25 + 0.60 * Double(min(1, max(0, level)))
  }

  /// Ausdehnung nach außen in pt: 0…3 mit dem Pegel, nie mit „Bewegung reduzieren“ oder ohne Pegel.
  static func spread(level: Float?, reduceMotion: Bool) -> CGFloat {
    guard !reduceMotion, let level else { return 0 }
    return 3 * CGFloat(min(1, max(0, level)))
  }
}

enum LiveText {
  /// Getippter Text (`head`, mit Leerzeichen davor, wenn nötig) und gehörte Wörter (`live`).
  static func parts(typed: String, heard: String) -> (head: String, live: String) {
    let live = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !live.isEmpty else { return (typed, "") }
    let needsSpace = !typed.isEmpty && !(typed.last?.isWhitespace ?? true)
    return (needsSpace ? typed + " " : typed, live)
  }
}

/// Ring um die Pille: Fokus (2 pt Akzent, 2 pt außen) oder beim Zuhören der „hört zu“-Ring.
struct PillRing: View {
  let listening: Bool
  let focused: Bool
  let level: Float?
  let reduceMotion: Bool
  let snapshot: Bool

  var body: some View {
    ZStack {
      Capsule().inset(by: -1).stroke(Theme.accent, lineWidth: 2)
        .opacity(focused && !listening ? 1 : 0)
        .animation(Theme.snappy, value: focused && !listening)
      if listening { listenRing }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  @ViewBuilder private var listenRing: some View {
    // Atmen nur ohne Pegel; 15 Bilder/s reichen, im Snapshot und bei reduzierter Bewegung steht der Ring.
    let breathe = level == nil && !reduceMotion && !snapshot
    TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !breathe)) { tl in
      let t = breathe ? tl.date.timeIntervalSinceReferenceDate : 0
      let spread = ListenRing.spread(level: level, reduceMotion: reduceMotion)
      Capsule().inset(by: -(0.75 + spread)).stroke(Theme.listen, lineWidth: 1.5)
        .opacity(ListenRing.opacity(level: level, reduceMotion: reduceMotion, t: t))
    }
    .animation(.linear(duration: 0.12), value: level)
  }
}

/// „A · Atem“: weiches Licht hinter der Pille beim Zuhören. Reine Regeln für Größe, Deckkraft, Atmen und Ausblenden.
enum ListenGlow {
  static let fadeOut = 0.5          // s, Ausblenden nach dem Zuhören
  static let fadeIn = 0.3           // s
  static let breathPeriod = 5.2     // s

  private static func clamp(_ l: Float?) -> Double { Double(min(1, max(0, l ?? 0))) }

  /// Größe: 0,78…1,10 mit dem Pegel, mal Atmen 0,96…1,04; bei reduzierter Bewegung fest 0,94.
  static func scale(level: Float?, reduceMotion: Bool, t: Double = 0) -> Double {
    if reduceMotion { return 0.94 }
    return (0.78 + 0.32 * clamp(level)) * breath(at: t)
  }

  /// Atmen 0,96…1,04 in 5,2 s.
  static func breath(at t: Double) -> Double {
    0.96 + 0.08 * (0.5 - 0.5 * cos(2 * .pi * t / breathPeriod))
  }

  /// Helligkeit 35 %…100 % mit dem Pegel; bei reduzierter Bewegung fest 60 %.
  static func opacity(level: Float?, reduceMotion: Bool) -> Double {
    reduceMotion ? 0.6 : 0.35 + 0.65 * clamp(level)
  }

  /// Anwesenheit: 1 beim Zuhören, sonst linear in 0,5 s auf 0 (`sinceEnd` Sekunden nach dem Ende).
  static func presence(listening: Bool, sinceEnd: Double) -> Double {
    listening ? 1 : max(0, 1 - sinceEnd / fadeOut)
  }
}

/// Der Lichtschein hinter der Chat-Seite, verankert an der Pille. Die Zeitleiste gibt es nur, solange er sichtbar ist.
struct ListenGlowView: View {
  let listening: Bool
  let level: Float?
  let reduceMotion: Bool
  let snapshot: Bool
  @State private var shown: Bool
  @State private var on: Double

  init(listening: Bool, level: Float?, reduceMotion: Bool, snapshot: Bool) {
    self.listening = listening; self.level = level
    self.reduceMotion = reduceMotion; self.snapshot = snapshot
    _shown = State(initialValue: listening); _on = State(initialValue: listening ? 1 : 0)
  }

  var body: some View {
    ZStack {
      if shown {
        // 30 Bilder/s; im Snapshot und bei reduzierter Bewegung steht das Licht.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || snapshot)) { tl in
          let t = reduceMotion || snapshot ? 0 : tl.date.timeIntervalSinceReferenceDate
          // Kreis, der zu `.clear` ausläuft (kein Rand), dann zur Ellipse gestaucht.
          Circle()
            .fill(RadialGradient(stops: [
              .init(color: Theme.listen.opacity(0.42), location: 0),
              .init(color: Color(red: 0x7E / 255, green: 0xA6 / 255, blue: 0xE8 / 255).opacity(0.22), location: 0.4),
              .init(color: Color(red: 0x7E / 255, green: 0xA6 / 255, blue: 0xE8 / 255).opacity(0.07), location: 0.68),
              .init(color: .clear, location: 1)], center: .center, startRadius: 0, endRadius: 490))
            .frame(width: 980, height: 980)
            .scaleEffect(x: 1, y: 0.57)
            .scaleEffect(ListenGlow.scale(level: level, reduceMotion: reduceMotion, t: t))
            .opacity(ListenGlow.opacity(level: level, reduceMotion: reduceMotion) * on)
            .animation(.linear(duration: 0.12), value: level)   // Glättung ~120 ms
        }
        .frame(width: 980, height: 560)
        .offset(y: 250)   // Mitte auf Höhe der Pille
        .transition(.identity)
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .onChange(of: listening) { _, now in
      if now {
        shown = true
        withAnimation(.easeOut(duration: ListenGlow.fadeIn)) { on = 1 }
      } else {
        withAnimation(.easeOut(duration: ListenGlow.fadeOut)) { on = 0 }
        Task { @MainActor in
          try? await Task.sleep(nanoseconds: UInt64(ListenGlow.fadeOut * 1_000_000_000))
          if !listening { shown = false }
        }
      }
    }
  }
}
