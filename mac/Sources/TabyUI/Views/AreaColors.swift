// Die sechs Bereichsfarben von „Heute nach Bereich“ (Plan Y 4.3): die einzigen neuen Farb-Tokens. Je Platz ein Wert für
// dunkle und für helle Themen. Farbe steht nie allein: Punkt und Streifen tragen immer den Namen des Bereichs daneben.
import SwiftUI
import TabyCore

enum AreaPalette {
  struct Slot: Equatable {
    let name: String
    let dark: UInt32
    let light: UInt32
  }

  /// Plätze 0…5: Blau (= Akzent), Bernstein, Violett, Grün, Türkis, Orchidee.
  static let slots: [Slot] = [
    Slot(name: "Blau", dark: 0x7EA6E8, light: 0x2F5FB8),
    Slot(name: "Bernstein", dark: 0xE3B26B, light: 0x9A5F0B),
    Slot(name: "Violett", dark: 0xB39AE6, light: 0x6B4BB8),
    Slot(name: "Grün", dark: 0x7FC79A, light: 0x2E7D4F),
    Slot(name: "Türkis", dark: 0x6FC9C9, light: 0x1B7C80),
    Slot(name: "Orchidee", dark: 0xD88FD0, light: 0x9C3F96),
  ]

  /// Flächen, auf denen die Marken stehen (Ruhig dunkel: Insel und s2, Ruhig hell: Insel und s2).
  static let darkSurfaces: [UInt32] = [0x050506, 0x17181C]
  static let lightSurfaces: [UInt32] = [0xFBFBFC, 0xF0F1F4]

  /// Platz auf 0…5 begrenzt; ab dem siebten Bereich wiederholen sich die Farben (der Name unterscheidet).
  static func slot(_ i: Int) -> Slot { slots[((i % slots.count) + slots.count) % slots.count] }

  /// Nächster freier Platz für einen neuen Bereich; sind alle belegt, der am seltensten benutzte (kleinster zuerst).
  static func nextFreeSlot(used: [Int]) -> Int {
    let n = slots.count
    var counts = [Int](repeating: 0, count: n)
    for u in used { counts[((u % n) + n) % n] += 1 }
    return counts.firstIndex(of: counts.min() ?? 0) ?? 0
  }

  // MARK: Kontrast (WCAG 2)

  static func luminance(_ hex: UInt32) -> Double {
    func lin(_ v: UInt32) -> Double {
      let c = Double(v) / 255
      return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * lin((hex >> 16) & 0xFF) + 0.7152 * lin((hex >> 8) & 0xFF) + 0.0722 * lin(hex & 0xFF)
  }

  static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
  }

  /// Kleinster Kontrast eines Platzes über beide Flächen im jeweiligen Modus.
  static func minContrast(_ slot: Slot, dark: Bool) -> Double {
    (dark ? darkSurfaces : lightSurfaces).map { contrast(dark ? slot.dark : slot.light, $0) }.min() ?? 0
  }
}

extension Theme {
  /// Farbe eines Bereichsplatzes im aktiven Thema.
  static func area(_ slot: Int) -> Color {
    let s = AreaPalette.slot(slot)
    return Color(shellHex: palette.dark ? s.dark : s.light)
  }
}
