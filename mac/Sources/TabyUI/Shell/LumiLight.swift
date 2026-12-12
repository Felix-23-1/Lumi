// Lumi als Licht statt Figur (mockups/maskottchen-1c-lampenschein.html, maskottchen-1d-hell.html,
// einstellungen-licht-theme.html): geschlossen ein weicher Saum an der Unterkante der schwarzen Insel,
// offen ein Lampenschein von der Notch ins Panel, klein ein Notch-Zeichen mit Saum (Seitenspalte, Chat, Karten).
// Farbe ist Information: Licht in der eingestellten Farbe, Fehler immer in der Warnfarbe.
import SwiftUI
import TabyCore

/// Zustand des Lichts; reine Abbildung aus Stimmung, Zuhören und Fokus.
enum LumiLightState: Equatable {
  case rest, thinking, listening, has, done, error, focus, sleep

  static func of(mood: MascotMood, listening: Bool, focus: Bool) -> LumiLightState {
    if mood == .error { return .error }
    if listening { return .listening }
    if mood == .thinking { return .thinking }
    if mood == .alert { return .has }
    if mood == .happy || mood == .love { return .done }
    if focus { return .focus }
    return mood == .sleepy ? .sleep : .rest
  }

  /// Grundhelligkeit des Saums; Ruhe ist aus (nichts neben der Notch), Schlaf kaum sichtbar.
  var level: Double {
    switch self {
    case .rest: 0
    case .sleep: 0.12
    case .focus: 0.35
    case .thinking: 0.6
    case .listening, .has, .done, .error: 1
    }
  }
}

/// Lichtfarben: Voreinstellungen, gespeicherte Wahl ("RRGGBB" oder leer) und Sichtbarkeit.
enum LumiLightColor {
  struct Preset: Equatable { let id, name, hex: String }

  static let darkPresets: [Preset] = [
    .init(id: "mond", name: "Mondweiß", hex: "E9E4D8"), .init(id: "kerze", name: "Kerzenlicht", hex: "D8C7A8"),
    .init(id: "kuehl", name: "Kühles Weiß", hex: "E4E9F0"), .init(id: "perl", name: "Perl", hex: "A9BCDD"),
    .init(id: "salbei", name: "Salbei", hex: "9FC98F"), .init(id: "flieder", name: "Flieder", hex: "B9A3F2"),
  ]
  static let lightPresets: [Preset] = [
    .init(id: "perl", name: "Perl", hex: "5F7FB5"), .init(id: "graphit", name: "Graphit", hex: "4A4F59"),
    .init(id: "salbei", name: "Salbei", hex: "3F6A3F"), .init(id: "flieder", name: "Flieder", hex: "6A4FB6"),
    .init(id: "kerze", name: "Kerzenlicht", hex: "8A7350"),
  ]

  static func presets(dark: Bool) -> [Preset] { dark ? darkPresets : lightPresets }

  /// "RRGGBB" (auch mit #, Groß/klein) → Zahl; alles andere nil.
  static func parse(_ s: String) -> UInt32? {
    var t = s.trimmingCharacters(in: .whitespaces).uppercased()
    if t.hasPrefix("#") { t.removeFirst() }
    guard t.count == 6, t.allSatisfy(\.isHexDigit) else { return nil }
    return UInt32(t, radix: 16)
  }

  /// Gültige gespeicherte Farbe, sonst die erste Voreinstellung des Designs.
  static func hex(_ stored: String, dark: Bool) -> UInt32 {
    parse(stored) ?? parse(presets(dark: dark)[0].hex)!
  }

  static func color(settings: TabySettings?, dark: Bool) -> Color {
    Color(shellHex: hex(dark ? settings?.lightDark ?? "" : settings?.lightLight ?? "", dark: dark))
  }

  static func string(_ c: Color) -> String? {
    guard let n = NSColor(c).usingColorSpace(.sRGB) else { return nil }
    let v = [n.redComponent, n.greenComponent, n.blueComponent].map { Int(($0 * 255).rounded()) }
    return String(format: "%02X%02X%02X", v[0], v[1], v[2])
  }

  /// Schrittweise zu Weiß (dunkel) bzw. Schwarz (hell) mischen, bis die Farbe sichtbar ist.
  static func makeVisible(_ hex: UInt32, dark: Bool) -> UInt32 {
    var v = hex
    for _ in 0..<20 where !visible(v, dark: dark) {
      let t: UInt32 = dark ? 255 : 0
      let ch = [(v >> 16) & 255, (v >> 8) & 255, v & 255].map { c -> UInt32 in
        let d = Double(c) + (Double(t) - Double(c)) * 0.15
        return UInt32(d.rounded())
      }
      v = ch[0] << 16 | ch[1] << 8 | ch[2]
    }
    return v
  }

  /// Saum liegt auf dem Desktop neben schwarzer Insel: dunkel gegen Schwarz (≥ 4), hell gegen Weiß (≥ 2,5).
  static func visible(_ hex: UInt32, dark: Bool) -> Bool {
    let c = Color(shellHex: hex)
    return dark ? ThemePalette.contrast(c, .black) >= 4 : ThemePalette.contrast(c, .white) >= 2.5
  }
}

/// Aktuelle Lichtfarbe im aktiven Thema (Fehler: Warnfarbe).
private func lumiLight(_ settings: TabySettings?, _ state: LumiLightState) -> Color {
  state == .error ? Theme.palette.warn : LumiLightColor.color(settings: settings, dark: Theme.palette.dark)
}

/// Saum: liegt hinter der schwarzen Insel in deren Form; sichtbar ist nur der weiche Schein am Rand.
struct LumiSaum<S: Shape>: View {
  let shape: S
  let state: LumiLightState
  let settings: TabySettings?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var phase = false

  var body: some View {
    let c = lumiLight(settings, state)
    let a = state.level
    // Zuhören atmet, Denken schimmert leiser; ohne Bewegung fest.
    let pulsing = !reduceMotion && (state == .listening || state == .thinking)
    shape.fill(Color.black)
      .shadow(color: c.opacity(0.42 * a), radius: 7, y: 4)
      .shadow(color: c.opacity(0.55 * a), radius: 2, y: 1)
      .opacity(pulsing && phase ? 0.55 : 1)
      .animation(pulsing ? .easeInOut(duration: state == .listening ? 1.1 : 1.6).repeatForever(autoreverses: true) : .easeInOut(duration: 0.45),
                 value: phase)
      .animation(.easeInOut(duration: 0.45), value: state)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .onAppear { phase = pulsing }
      .onChange(of: state) { phase = false; DispatchQueue.main.async { phase = pulsing } }
  }
}

/// Lampenschein: schwacher Lichtkegel von der Notch ins offene Panel.
struct LumiLamp: View {
  let state: LumiLightState
  let settings: TabySettings?
  var width: CGFloat = 290
  var height: CGFloat = 150

  var body: some View {
    let c = lumiLight(settings, state)
    let a = (Theme.palette.dark ? 0.30 : 0.26) * (state == .rest ? 0.55 : state == .sleep ? 0.3 : 1)
    Rectangle()
      .fill(EllipticalGradient(colors: [c.opacity(a), c.opacity(0)], center: .top, startRadiusFraction: 0, endRadiusFraction: 0.5))
      .frame(width: width, height: height)
      .scaleEffect(x: state == .focus ? 0.42 : 1, y: 1, anchor: .top)
      .animation(.easeInOut(duration: 0.45), value: state)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

/// Kleines Zeichen (statt der Figur): schwarze Mini-Notch mit Saum; offen/klein immer leicht an.
struct LumiMark: View {
  let state: LumiLightState
  var size: CGFloat = 32
  @Environment(\.lumiSettings) private var settings

  var body: some View {
    let w = size, h = size * 0.34
    let shape = UnevenRoundedRectangle(bottomLeadingRadius: h * 0.45, bottomTrailingRadius: h * 0.45)
    LumiSaum(shape: shape, state: state == .rest ? .done : state, settings: settings)
      .overlay(shape.fill(Color.black))
      .frame(width: w, height: h)
      .frame(width: size, height: size)
      .accessibilityLabel("Lumi")
  }
}

private struct LumiSettingsKey: EnvironmentKey {
  static let defaultValue: TabySettings? = nil
}

extension EnvironmentValues {
  /// Einstellungen für die Lichtfarbe in Ansichten ohne Store (Chat, Karten).
  var lumiSettings: TabySettings? {
    get { self[LumiSettingsKey.self] }
    set { self[LumiSettingsKey.self] = newValue }
  }
}

/// Die Figur – nur im Chat und im Agentenfenster. Körper in der Lichtfarbe des Themas, bei Fehler in der Warnfarbe.
struct LumiFigure: View {
  var mood: MascotMood = .idle
  var size: CGFloat = 32
  var waving = false
  /// Feste Zeit (Snapshots); nil = lebt.
  var time: Double? = nil
  @Environment(\.lumiSettings) private var settings

  static func tint(mood: MascotMood, settings: TabySettings?, dark: Bool) -> MascotSkin.RGB {
    let warn = LumiLightColor.string(Theme.palette.warn).flatMap(LumiLightColor.parse)
    let hex = mood == .error && warn != nil
      ? warn!
      : LumiLightColor.hex(dark ? settings?.lightDark ?? "" : settings?.lightLight ?? "", dark: dark)
    return (Double((hex >> 16) & 255) / 255, Double((hex >> 8) & 255) / 255, Double(hex & 255) / 255)
  }

  var body: some View {
    var m = TabyMascot(mood: mood, size: size, waving: waving, time: time, badge: false)
    m.tint = Self.tint(mood: mood, settings: settings, dark: Theme.palette.dark)
    return m
  }
}
