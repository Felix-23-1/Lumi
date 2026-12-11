// Farb-Themes der offenen Insel und der Fenster (docs/design-team/THEMES.md, mockups/themes.html,
// mockups/themes-trends.html). `Theme.*` liest die Farben aus `Theme.palette`; die Wurzel-Ansichten
// setzen sie aus den Einstellungen (`.lumiTheme(_:)`) und bauen bei einem Wechsel neu auf.
// Die geschlossene Notch bleibt in jedem Thema schwarz.
import AppKit
import SwiftUI
import TabyCore

struct ThemePalette: Equatable {
  let id: String
  let name: String
  /// Dunkles Thema: Systembausteine (Felder, Menüs) im dunklen Erscheinungsbild.
  let dark: Bool
  /// Vorschlag für „Innenfläche als Karte“, wenn man zu diesem Thema wechselt.
  let insetDefault: Bool

  let island, surface1, surface2, surface3: Color
  let text, t2, t3, hairline: Color
  let accent, onAccent, warn: Color
  let groupOverdue, groupOverdueText, groupToday, groupTodayText: Color
  let groupLater, groupLaterText, groupNone, groupNoneText: Color
  /// Zuhören-Leuchten (Ring um die Pille).
  let glow: Color
  /// Innenfläche als Karte: Rahmen der Insel und Karte darin.
  let insetFrame, insetCard: Color

  // Werte, die es nur im dunklen Ruhig-Design als eigene Zahl gab; die hellen Themen leiten sie ab.
  /// „Hört zu“-Ring der Eingabepille.
  let listen: Color
  let pillFill: Color
  let ringIdle: Color
  /// Grund der eigenen Fenster.
  let window: Color
  /// Vordergrund für die früher weißen Symbole und Texte in der offenen Insel.
  let ink: Color
  /// Kachel der geteilten Insel (oben, unten, Rand) und runder Griff an der Naht.
  let tileTop, tileBottom, tileStroke, knob: Color

  static let all: [ThemePalette] = [.ruhig, .pfirsich, .salbei, .flieder, .rose, .pflaume, .mitternacht]

  /// Unbekannte oder leere Kennung: Ruhig dunkel.
  static func named(_ id: String) -> ThemePalette { all.first { $0.id == id } ?? .ruhig }

  /// Thema wechseln: setzt auch „Innenfläche als Karte“ auf den Vorschlag des Themas (danach frei schaltbar).
  static func select(_ id: String, in settings: inout TabySettings) {
    let p = named(id)
    settings.theme = p.id
    settings.insetCard = p.insetDefault
  }

  /// Heutiges Design; Werte unverändert aus `Theme` übernommen (Balkenfarben aus themes.html).
  static let ruhig = ThemePalette(
    id: "ruhig", name: "Ruhig dunkel", dark: true, insetDefault: false,
    island: .black,
    surface1: Color(red: 0.063, green: 0.067, blue: 0.078),
    surface2: Color(red: 0.090, green: 0.094, blue: 0.110),
    surface3: Color(red: 0.125, green: 0.133, blue: 0.157),
    text: Color(red: 0.957, green: 0.945, blue: 0.918),
    t2: Color(red: 0.706, green: 0.722, blue: 0.753),
    t3: Color(red: 0.557, green: 0.576, blue: 0.612),
    hairline: Color.white.opacity(0.08),
    accent: Color(red: 0.494, green: 0.651, blue: 0.910),
    onAccent: Color(red: 0.043, green: 0.047, blue: 0.055),
    warn: Color(red: 0.851, green: 0.584, blue: 0.545),
    groupOverdue: Color(shellHex: 0x2C1B1A), groupOverdueText: Color(shellHex: 0xEFAEA4),
    groupToday: Color(shellHex: 0x16223A), groupTodayText: Color(shellHex: 0xA8C6F4),
    groupLater: Color(shellHex: 0x221C33), groupLaterText: Color(shellHex: 0xC3B2F0),
    groupNone: Color(shellHex: 0x1F1D19), groupNoneText: Color(shellHex: 0xD4C8AD),
    glow: Color(shellHex: 0x7EA6E8),
    insetFrame: Color(red: 0.090, green: 0.094, blue: 0.110),
    insetCard: Color(red: 0.063, green: 0.067, blue: 0.078),
    listen: Color(red: 0x8F / 255, green: 0xD3 / 255, blue: 1),
    pillFill: Color(red: 58 / 255, green: 58 / 255, blue: 60 / 255).opacity(0.85),
    ringIdle: Color(red: 0.392, green: 0.416, blue: 0.455),
    window: Color(red: 0.055, green: 0.055, blue: 0.065),
    ink: .white,
    tileTop: Color(shellHex: 0x17171B), tileBottom: Color(shellHex: 0x0F0F12), tileStroke: Color.white.opacity(0.035),
    knob: Color(shellHex: 0x2A2A30))

  static let pfirsich = light(
    "pfirsich", "Pfirsich", inset: true,
    isl: 0xFFEFE4, s1: 0xFFF8F3, s2: 0xFFDCC8, s3: 0xFCC9AE, text: 0x3A2219, t2: 0x5E3A2A, t3: 0x7A4632,
    accent: 0xB0452A, onAccent: 0xFFFFFF, warn: 0xA12F2A,
    groups: (0xFFC9C2, 0x8A2420, 0xFFCBA4, 0x83360F, 0xE0D0F7, 0x523889, 0xF5E3C2, 0x65491F), glow: 0xFF9E6E)

  static let salbei = light(
    "salbei", "Salbei", inset: true,
    isl: 0xEFF2E4, s1: 0xFAFBF3, s2: 0xDFE8CF, s3: 0xCEDCB9, text: 0x1F2A1B, t2: 0x42503A, t3: 0x56644B,
    accent: 0x3F6A3F, onAccent: 0xFFFFFF, warn: 0x94432C,
    groups: (0xF5D3C4, 0x7F3420, 0xCBE2BD, 0x2F5530, 0xD5DDF0, 0x3A4A7B, 0xF0E2C0, 0x5F4D24), glow: 0x9FC98F)

  static let flieder = light(
    "flieder", "Fliederwolke", inset: true,
    isl: 0xF3EFFC, s1: 0xFCFBFF, s2: 0xE4DCF6, s3: 0xD3C7EF, text: 0x251D3D, t2: 0x4A4068, t3: 0x615683,
    accent: 0x6A4FB6, onAccent: 0xFFFFFF, warn: 0xA63A55,
    groups: (0xF8D6E0, 0x8C2B47, 0xDCD0F7, 0x4C3596, 0xD7EFFF, 0x24507E, 0xEEE8DA, 0x5E5136), glow: 0xB9A3F2)

  static let rose = light(
    "rose", "Rosenerde", inset: true,
    isl: 0xF8EBE8, s1: 0xFFF9F8, s2: 0xF0D8D3, s3: 0xE6C4BD, text: 0x351E1D, t2: 0x5C3B38, t3: 0x74504B,
    accent: 0x943F3D, onAccent: 0xFFFFFF, warn: 0x9E2F2A,
    groups: (0xF6CFC6, 0x8A2A1E, 0xEFCFD6, 0x843347, 0xDADFF0, 0x3A4A7C, 0xEFE2CE, 0x5F4A28), glow: 0xE6A2A0)

  static let pflaume = light(
    "pflaume", "Pflaumenabend", inset: false, dark: true,
    isl: 0x2B1E2A, s1: 0x352634, s2: 0x42303F, s3: 0x503C4D, text: 0xF6ECF2, t2: 0xD7C4CF, t3: 0xB9A2B1,
    accent: 0xE7A6C8, onAccent: 0x2B1E2A, warn: 0xFFADA3,
    groups: (0x5A2E3A, 0xFFC7CC, 0x5E3556, 0xFFCDEB, 0x2F3F5E, 0xBFD8FF, 0x4A3D36, 0xEBD9C2), glow: 0xF2A9CF)

  /// Nachtblau des Desktop-Bilds aus mockups/einstellungen-licht-theme.html.
  static let mitternacht = light(
    "mitternacht", "Mitternacht", inset: false, dark: true,
    isl: 0x0D1120, s1: 0x141A2B, s2: 0x1B2236, s3: 0x252D45, text: 0xEEF1F8, t2: 0xB4BCD1, t3: 0x8F99B3,
    accent: 0x8DB0F2, onAccent: 0x0B0E18, warn: 0xE8A096,
    groups: (0x2E1E27, 0xF2B3AA, 0x16274A, 0xAFCAF7, 0x251F40, 0xC9BAF4, 0x22222C, 0xD6CDB6), glow: 0x6F8BD0)

  /// Thema aus den Mockup-Tokens; Rahmen = s2, Karte = s1 (pfirsich-skizze.html).
  private static func light(_ id: String, _ name: String, inset: Bool, dark: Bool = false,
                            isl: UInt32, s1: UInt32, s2: UInt32, s3: UInt32, text: UInt32, t2: UInt32, t3: UInt32,
                            accent: UInt32, onAccent: UInt32, warn: UInt32,
                            groups g: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32),
                            glow: UInt32) -> ThemePalette {
    let c = { (hex: UInt32) in Color(shellHex: hex) }
    let hair = dark ? Color.white.opacity(0.09) : Color.black.opacity(0.08)
    return ThemePalette(
      id: id, name: name, dark: dark, insetDefault: inset,
      island: c(isl), surface1: c(s1), surface2: c(s2), surface3: c(s3),
      text: c(text), t2: c(t2), t3: c(t3), hairline: hair,
      accent: c(accent), onAccent: c(onAccent), warn: c(warn),
      groupOverdue: c(g.0), groupOverdueText: c(g.1), groupToday: c(g.2), groupTodayText: c(g.3),
      groupLater: c(g.4), groupLaterText: c(g.5), groupNone: c(g.6), groupNoneText: c(g.7),
      glow: c(glow), insetFrame: c(s2), insetCard: c(s1),
      listen: c(glow), pillFill: c(s2), ringIdle: c(t3), window: c(isl), ink: c(text),
      tileTop: c(s1), tileBottom: c(s1), tileStroke: hair, knob: c(s2))
  }

  // MARK: Kontrast (WCAG 2)

  /// Relative Leuchtdichte einer deckenden Farbe (sRGB).
  static func luminance(_ color: Color) -> Double {
    guard let c = NSColor(color).usingColorSpace(.sRGB) else { return 0 }
    func lin(_ v: CGFloat) -> Double {
      let v = Double(v)
      return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
  }

  /// Kontrastverhältnis 1…21.
  static func contrast(_ a: Color, _ b: Color) -> Double {
    let (la, lb) = (luminance(a), luminance(b))
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
  }
}

// MARK: - Wurzel

private struct InsetCardKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  /// „Innenfläche als Karte“ aus den Einstellungen.
  var lumiInsetCard: Bool {
    get { self[InsetCardKey.self] }
    set { self[InsetCardKey.self] = newValue }
  }
}

extension ThemePalette {
  /// Setzt das aktive Thema aus den Einstellungen. Wurzel-Ansichten rufen das vor dem Aufbau ihres Inhalts.
  /// shortcut: ein Thema für alle Fenster als globaler Wert; `.lumiTheme` baut bei einem Wechsel per `.id` neu auf,
  /// damit keine Ansicht alte Farben behält. Reicht, solange es nur ein aktives Thema gibt.
  @discardableResult static func activate(_ settings: TabySettings?) -> ThemePalette {
    let p = named(settings?.theme ?? "ruhig")
    if Theme.palette.id != p.id { Theme.palette = p }
    return p
  }
}

extension View {
  /// Wurzel einer Insel oder eines Fensters im aktiven Thema; bei einem Wechsel neu aufgebaut.
  func lumiTheme(_ palette: ThemePalette, insetCard: Bool) -> some View {
    environment(\.colorScheme, palette.dark ? .dark : .light)
      .preferredColorScheme(palette.dark ? .dark : .light)
      .environment(\.lumiInsetCard, insetCard)
      .id(palette.id)
  }
}

/// Wurzel für Fenster: liest das Thema aus dem Modell und baut den Inhalt erst danach.
public struct LumiThemed<Content: View>: View {
  @EnvironmentObject private var model: AppModel
  private let content: () -> Content
  public init(@ViewBuilder content: @escaping () -> Content) { self.content = content }
  public var body: some View {
    let s = model.state?.settings
    let p = ThemePalette.activate(s)
    return content().background(p.window).lumiTheme(p, insetCard: s?.insetCard ?? false)
  }
}

public extension View {
  /// Eigenes Fenster im aktiven Thema (Grund, Erscheinungsbild, Neuaufbau beim Wechsel). Ohne Modell: Ruhig dunkel.
  @ViewBuilder func lumiWindow(_ model: AppModel?) -> some View {
    if let model {
      LumiThemed { self }.environmentObject(model)
    } else {
      background(ThemePalette.ruhig.window).environment(\.colorScheme, .dark)
    }
  }
}
