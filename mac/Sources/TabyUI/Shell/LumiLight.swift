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

/// Größe und Helligkeit des Lichts (je Stufe 1–5, 3 = bisheriges Aussehen) und „In Ruhe leuchten“.
/// Reine Abbildung aus den Einstellungen; Fehler, Zuhören und „hat etwas“ folgen eigenem Regler.
struct LumiLightTuning: Equatable {
  static let sizeFactors: [Double] = [0.5, 0.75, 1, 1.4, 1.8]
  static let brightnessFactors: [Double] = [0.4, 0.7, 1, 1.35, 1.7]
  static let sizeWords = ["schmal", "etwas schmal", "normal", "etwas breit", "breit"]
  static let brightnessWords = ["leise", "etwas leiser", "normal", "etwas kräftiger", "kräftig"]
  /// Ruhe leuchtet mit diesem Anteil des aktiven Werts, wenn der Schalter an ist.
  static let restShare = 0.75
  static let standard = LumiLightTuning()

  var rest = false
  var size = 3
  var brightness = 3
  var alert = 3

  init(rest: Bool = false, size: Int = 3, brightness: Int = 3, alert: Int = 3) {
    self.rest = rest
    self.size = Self.clamp(size)
    self.brightness = Self.clamp(brightness)
    self.alert = Self.clamp(alert)
  }

  init(settings: TabySettings?) {
    self.init(rest: settings?.lightRest ?? false, size: settings?.lightSize ?? 3,
              brightness: settings?.lightBrightness ?? 3, alert: settings?.lightAlertBrightness ?? 3)
  }

  static func clamp(_ step: Int) -> Int { min(5, max(1, step)) }
  static func sizeFactor(_ step: Int) -> Double { sizeFactors[clamp(step) - 1] }
  static func brightnessFactor(_ step: Int) -> Double { brightnessFactors[clamp(step) - 1] }
  static func sizeWord(_ step: Int) -> String { sizeWords[clamp(step) - 1] }
  static func brightnessWord(_ step: Int) -> String { brightnessWords[clamp(step) - 1] }
  /// „normal · 3 von 5“
  static func valueText(_ word: String, _ step: Int) -> String { "\(word) · \(clamp(step)) von 5" }

  var isStandard: Bool { self == .standard }
  var sizeFactor: Double { Self.sizeFactor(size) }

  /// Fehler, Zuhören und „hat etwas“ folgen „Hinweise und Fehler“, alle anderen „Helligkeit“.
  func brightnessFactor(for state: LumiLightState) -> Double {
    switch state {
    case .error, .listening, .has: Self.brightnessFactor(alert)
    default: Self.brightnessFactor(brightness)
    }
  }

  /// Grundhelligkeit des Zustands mal Helligkeitsfaktor (kann über 1 liegen; Deckkraft über `opacity`).
  func level(_ state: LumiLightState) -> Double {
    (state == .rest ? (rest ? Self.restShare : 0) : state.level) * brightnessFactor(for: state)
  }

  /// Deckkraft eines Schattens mit Grundwert `base`, nie über 1.
  func opacity(_ base: Double, _ state: LumiLightState) -> Double { min(1, base * level(state)) }

  /// Schein im offenen Fenster: wie bisher (Ruhe 0,55, Schlaf 0,3), mal Helligkeitsfaktor, nie über 1.
  func lampOpacity(_ state: LumiLightState, dark: Bool) -> Double {
    min(1, (dark ? 0.30 : 0.26) * (state == .rest ? 0.55 : state == .sleep ? 0.3 : 1) * brightnessFactor(for: state))
  }

  /// Schalter und Regler auf Standard; die Farben bleiben.
  static func reset(_ s: inout TabySettings) {
    s.lightRest = false; s.lightInside = false; s.lightSize = 3; s.lightBrightness = 3; s.lightAlertBrightness = 3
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
    let t = LumiLightTuning(settings: settings)
    // Ruhe: weicheres, weiteres Licht, damit der leise Schein auch auf Wallpaper sichtbar bleibt.
    let z = t.sizeFactor * (state == .rest ? 1.5 : 1)
    // Zuhören atmet, Denken schimmert leiser; ohne Bewegung fest.
    let pulsing = !reduceMotion && (state == .listening || state == .thinking)
    shape.fill(Color.black)
      .shadow(color: c.opacity(t.opacity(0.42, state)), radius: 7 * z, y: 4)
      .shadow(color: c.opacity(t.opacity(0.55, state)), radius: 2 * z, y: 1)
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
    let t = LumiLightTuning(settings: settings)
    let a = t.lampOpacity(state, dark: Theme.palette.dark)
    Rectangle()
      .fill(EllipticalGradient(colors: [c.opacity(a), c.opacity(0)], center: .top, startRadiusFraction: 0, endRadiusFraction: 0.5))
      .frame(width: width * t.sizeFactor, height: height * t.sizeFactor)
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
