import SwiftUI

/// Wo die einzige Lumi gerade wohnt: oben links in der Seitenspalte oder als Kugel in der Chat-Pille.
enum LumiSpot: Equatable {
  case side, pill

  /// Nur wenn Chat sichtbar ist, die Insel offen und die Pille schon gemessen wurde, sitzt Lumi in der Pille.
  static func of(chatShown: Bool, open: Bool, pillLaidOut: Bool) -> LumiSpot {
    chatShown && open && pillLaidOut ? .pill : .side
  }

  /// Reduce Motion: kein Flug, sondern 180 ms Überblendung; sonst ein Flug über 520 ms.
  static func duration(reduceMotion: Bool) -> Double { reduceMotion ? 0.18 : 0.52 }
}

/// Position der Pillen-Kugel im Koordinatenraum "lumiIsland" (nil = Chat nicht sichtbar).
struct LumiPillFrameKey: PreferenceKey {
  static let defaultValue: CGRect? = nil
  static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = value ?? nextValue() }
}

private struct LumiHandoffKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
  /// true nur in der Insel: die Pille zeigt dann einen leeren Platz, Lumi fliegt von der Seitenspalte hinein.
  var lumiHandoff: Bool {
    get { self[LumiHandoffKey.self] }
    set { self[LumiHandoffKey.self] = newValue }
  }
}

/// Ruhiger Sprung: t läuft 0 → 1 über die Kurve, dazwischen ein flacher Bogen, am Ziel das weiche Boing (1,06/0,94 → 0,97/1,04 → 1).
struct LumiHop: ViewModifier, Animatable {
  var t: CGFloat
  var dx: CGFloat
  var dy: CGFloat
  var animatableData: CGFloat { get { t } set { t = newValue } }

  nonisolated static func squash(_ t: CGFloat) -> (sx: CGFloat, sy: CGFloat) {
    guard t > 0.8, t < 1 else { return (1, 1) }
    let u = (t - 0.8) / 0.2
    return u < 0.4 ? (1.06 - 0.09 * u / 0.4, 0.94 + 0.10 * u / 0.4)
                   : (0.97 + 0.03 * (u - 0.4) / 0.6, 1.04 - 0.04 * (u - 0.4) / 0.6)
  }

  func body(content: Content) -> some View {
    let s = Self.squash(t)
    return content
      .scaleEffect(x: s.sx, y: s.sy)
      .offset(x: dx * t, y: dy * t - 14 * sin(.pi * t))
  }
}
