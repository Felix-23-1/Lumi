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
