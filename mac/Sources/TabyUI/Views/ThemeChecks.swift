// Prüfungen und Vorschauen der Farb-Themes (ThemePalette.swift): Tokens, Kontrast, Ruhig unverändert,
// Kartenvorschlag beim Wechsel; Snapshots der Insel je Thema und der Gruppe „Darstellung“.
import AppKit
import SwiftUI
import TabyCore

enum ThemeChecks {
  /// sRGB-Komponenten (0…255) einer Farbe, für Vergleiche ohne Rundungsrauschen.
  static func rgba(_ c: Color) -> [Int] {
    guard let n = NSColor(c).usingColorSpace(.sRGB) else { return [] }
    return [n.redComponent, n.greenComponent, n.blueComponent, n.alphaComponent].map { Int(($0 * 255).rounded()) }
  }

  /// Alle Farb-Tokens eines Themas mit Namen.
  static func tokens(_ p: ThemePalette) -> [(String, Color)] {
    [("island", p.island), ("surface1", p.surface1), ("surface2", p.surface2), ("surface3", p.surface3),
     ("text", p.text), ("t2", p.t2), ("t3", p.t3), ("hairline", p.hairline), ("accent", p.accent),
     ("onAccent", p.onAccent), ("warn", p.warn),
     ("groupOverdue", p.groupOverdue), ("groupOverdueText", p.groupOverdueText),
     ("groupToday", p.groupToday), ("groupTodayText", p.groupTodayText),
     ("groupLater", p.groupLater), ("groupLaterText", p.groupLaterText),
     ("groupNone", p.groupNone), ("groupNoneText", p.groupNoneText),
     ("glow", p.glow), ("insetFrame", p.insetFrame), ("insetCard", p.insetCard),
     ("listen", p.listen), ("pillFill", p.pillFill), ("ringIdle", p.ringIdle), ("window", p.window), ("ink", p.ink),
     ("tileTop", p.tileTop), ("tileBottom", p.tileBottom), ("tileStroke", p.tileStroke), ("knob", p.knob)]
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Themes: sieben Themen mit Namen, jedes Token gesetzt, unbekannt = Ruhig") {
        try expectEqual(ThemePalette.all.map(\.id), ["ruhig", "pfirsich", "salbei", "flieder", "rose", "pflaume", "mitternacht"])
        try expectEqual(ThemePalette.all.map(\.name),
                        ["Ruhig dunkel", "Pfirsich", "Salbei", "Fliederwolke", "Rosenerde", "Pflaumenabend", "Mitternacht"])
        for p in ThemePalette.all {
          for (name, c) in tokens(p) { try expect(rgba(c).count == 4, "\(p.id).\(name) ist eine sRGB-Farbe") }
        }
        try expectEqual(ThemePalette.named("gibt-es-nicht").id, "ruhig")
        try expectEqual(ThemePalette.named("").id, "ruhig")
      },
      CheckCase("Licht: Zustand aus Stimmung, Farbe aus Einstellung, Sichtbarkeit") {
        try expectEqual(LumiLightState.of(mood: .idle, listening: false, focus: false), .rest)
        try expectEqual(LumiLightState.of(mood: .thinking, listening: false, focus: false), .thinking)
        try expectEqual(LumiLightState.of(mood: .idle, listening: true, focus: true), .listening)
        try expectEqual(LumiLightState.of(mood: .alert, listening: false, focus: false), .has)
        try expectEqual(LumiLightState.of(mood: .love, listening: false, focus: false), .done)
        try expectEqual(LumiLightState.of(mood: .error, listening: true, focus: false), .error, "Fehler hat Vorrang")
        try expectEqual(LumiLightState.of(mood: .idle, listening: false, focus: true), .focus)
        try expectEqual(LumiLightState.of(mood: .sleepy, listening: false, focus: false), .sleep)
        try expectEqual(LumiLightState.rest.level, 0, "Ruhe: nichts neben der Notch")
        try expectEqual(LumiLightColor.parse("#e9e4d8"), 0xE9E4D8)
        try expectEqual(LumiLightColor.parse("xyz123"), nil)
        try expectEqual(LumiLightColor.hex("", dark: true), 0xE9E4D8, "Standard dunkel Mondweiß")
        try expectEqual(LumiLightColor.hex("kaputt", dark: false), 0x5F7FB5, "Standard hell Perl")
        try expectEqual(LumiLightColor.hex("9FC98F", dark: true), 0x9FC98F)
        for p in LumiLightColor.darkPresets { try expect(LumiLightColor.visible(LumiLightColor.parse(p.hex)!, dark: true), "\(p.id) dunkel sichtbar") }
        for p in LumiLightColor.lightPresets { try expect(LumiLightColor.visible(LumiLightColor.parse(p.hex)!, dark: false), "\(p.id) hell sichtbar") }
        try expect(!LumiLightColor.visible(0x202020, dark: true), "Fast Schwarz auf Dunkel unsichtbar")
        try expect(LumiLightColor.visible(LumiLightColor.makeVisible(0x202020, dark: true), dark: true), "Sichtbar machen hilft (dunkel)")
        try expect(LumiLightColor.visible(LumiLightColor.makeVisible(0xF4F4F4, dark: false), dark: false), "Sichtbar machen hilft (hell)")
        var s = TabySettings.defaults
        try expectEqual(s.lightDark, "")
        s.lightLight = "3F6A3F"
        try expectEqual(LumiLightColor.hex(s.lightLight, dark: false), 0x3F6A3F)
      },
      CheckCase("Themes: Fließtext-Kontrast mindestens 4,5:1 (Text und t2 auf Karte, Insel und Rahmen; Balken)") {
        for p in ThemePalette.all {
          let pairs: [(String, Color, Color)] = [
            ("text/surface1", p.text, p.surface1), ("text/island", p.text, p.island), ("t2/surface1", p.t2, p.surface1),
            ("t2/island", p.t2, p.island), ("text/insetFrame", p.text, p.insetFrame), ("t3/surface1", p.t3, p.surface1),
            ("onAccent/accent", p.onAccent, p.accent),
            ("overdue", p.groupOverdueText, p.groupOverdue), ("today", p.groupTodayText, p.groupToday),
            ("later", p.groupLaterText, p.groupLater), ("none", p.groupNoneText, p.groupNone),
          ]
          for (name, fg, bg) in pairs {
            let r = ThemePalette.contrast(fg, bg)
            try expect(r >= 4.5, "\(p.id) \(name): \(String(format: "%.2f", r)):1 < 4,5")
          }
        }
        // Gegenprobe des Rechners: Schwarz auf Weiß 21:1, gleiche Farben 1:1.
        try expect(abs(ThemePalette.contrast(.black, .white) - 21) < 0.01, "Schwarz/Weiß 21:1")
        try expect(abs(ThemePalette.contrast(.white, .white) - 1) < 0.001, "gleich 1:1")
      },
      CheckCase("Themes: Ruhig dunkel hat die bisherigen Werte (Theme liest daraus)") {
        let r = ThemePalette.ruhig
        let old: [(String, Color, Color)] = [
          ("surface1", r.surface1, Color(red: 0.063, green: 0.067, blue: 0.078)),
          ("surface2", r.surface2, Color(red: 0.090, green: 0.094, blue: 0.110)),
          ("surface3", r.surface3, Color(red: 0.125, green: 0.133, blue: 0.157)),
          ("hairline", r.hairline, Color.white.opacity(0.08)),
          ("text", r.text, Color(red: 0.957, green: 0.945, blue: 0.918)),
          ("t2", r.t2, Color(red: 0.706, green: 0.722, blue: 0.753)),
          ("t3", r.t3, Color(red: 0.557, green: 0.576, blue: 0.612)),
          ("pillFill", r.pillFill, Color(red: 58 / 255, green: 58 / 255, blue: 60 / 255).opacity(0.85)),
          ("accent", r.accent, Color(red: 0.494, green: 0.651, blue: 0.910)),
          ("onAccent", r.onAccent, Color(red: 0.043, green: 0.047, blue: 0.055)),
          ("listen", r.listen, Color(red: 0x8F / 255, green: 0xD3 / 255, blue: 1)),
          ("warn", r.warn, Color(red: 0.851, green: 0.584, blue: 0.545)),
          ("ringIdle", r.ringIdle, Color(red: 0.392, green: 0.416, blue: 0.455)),
          ("island", r.island, .black), ("ink", r.ink, .white),
          ("glow", r.glow, Color(red: 0x7E / 255, green: 0xA6 / 255, blue: 0xE8 / 255)),
          ("window", r.window, Color(red: 0.055, green: 0.055, blue: 0.065)),
        ]
        for (name, a, b) in old { try expectEqual(rgba(a), rgba(b), "ruhig.\(name)") }
        try expect(r.dark && !r.insetDefault, "Ruhig: dunkel, Karte aus")
        let saved = Theme.palette
        defer { Theme.palette = saved }
        Theme.palette = .ruhig
        try expectEqual(rgba(Theme.surface1), rgba(r.surface1))
        try expectEqual(rgba(Theme.secondary), rgba(r.t2))
        try expectEqual(rgba(Theme.red), rgba(r.warn))
      },
      CheckCase("Themes: Wechsel setzt den Kartenvorschlag des Themas; danach frei schaltbar") {
        var s = TabySettings.defaults
        try expectEqual(s.theme, "ruhig")
        try expect(!s.insetCard, "Standard: Karte aus")
        for (id, inset) in [("pfirsich", true), ("salbei", true), ("flieder", true), ("rose", true),
                            ("pflaume", false), ("mitternacht", false), ("ruhig", false)] {
          ThemePalette.select(id, in: &s)
          try expectEqual(s.theme, id)
          try expectEqual(s.insetCard, inset, "\(id): Karte")
        }
        ThemePalette.select("pfirsich", in: &s)
        s.insetCard = false
        try expectEqual(s.theme, "pfirsich", "Schalter ändert das Thema nicht")
        ThemePalette.select("unbekannt", in: &s)
        try expectEqual(s.theme, "ruhig", "unbekannt fällt auf Ruhig zurück")
        // Einstellungs-Patch trägt beide Felder (Vertrag).
        let patch = SettingsLogic.patch(from: TabySettings.defaults, to: { var t = TabySettings.defaults
          ThemePalette.select("salbei", in: &t); return t }())
        try expectEqual(patch.theme, "salbei")
        try expectEqual(patch.insetCard, true)
      },
      CheckCase("Themes: activate setzt das aktive Thema aus den Einstellungen") {
        let saved = Theme.palette
        defer { Theme.palette = saved }
        var s = TabySettings.defaults
        s.theme = "flieder"
        try expectEqual(ThemePalette.activate(s).id, "flieder")
        try expectEqual(rgba(Theme.text), rgba(ThemePalette.flieder.text))
        try expectEqual(ThemePalette.activate(nil).id, "ruhig")
      },
    ]
  }

  // MARK: Snapshots

  /// Insel je Thema: Heute (Beispieltag), Aufgaben (Fälligkeitsbalken), Chat. Pfirsich zusätzlich ohne Karte.
  @MainActor static var snapshots: [SnapshotSpec] {
    var out: [SnapshotSpec] = []
    let variants: [(ThemePalette, Bool, String)] = ThemePalette.all.map { ($0, $0.insetDefault, $0.id) }
      + [(.pfirsich, false, "pfirsich-flat"), (.ruhig, true, "ruhig-card")]
    for (p, inset, name) in variants {
      func themed(_ s: IslandStore) {
        s.previewState?.settings.theme = p.id
        s.previewState?.settings.insetCard = inset
      }
      out.append(ShellSnapshots.islandAt("open-theme-\(name)-today", now: "2026-10-11T09:00") { s, _ in
        themed(s)
        s.previewContent = AnyView(TabContentView(tab: .today, preview: s.previewState))
        s.open(tab: .today)
      })
      out.append(ShellSnapshots.islandAt("open-theme-\(name)-tasks", now: "2026-10-11T09:00") { s, _ in
        themed(s)
        s.previewContent = AnyView(TabContentView(tab: .tasks, preview: s.previewState))
        s.open(tab: .tasks)
      })
      out.append(ShellSnapshots.island("open-theme-\(name)-chat") { s, _ in
        themed(s)
        s.previewState?.messages = [ChatMessage(role: .user, content: "Was steht heute an?"),
                                    ChatMessage(role: .assistant, content: "Drei Termine und vier Aufgaben. Die Steuererklärung ist überfällig, als Nächstes steht der Zahnarzt um 11:00 an.")]
        s.previewContent = AnyView(ChatView(state: s.previewState ?? AppState()))
        s.open(tab: .chat)
      })
    }
    // Gruppe „Darstellung“ in der Insel (Seite Allgemein) für Ruhig und Pfirsich.
    for p in [ThemePalette.ruhig, .pfirsich] {
      out.append(ShellSnapshots.island("open-theme-\(p.id)-settings") { s, _ in
        ThemePalette.select(p.id, in: &s.previewState!.settings)
        let st = s.previewState ?? AppState()
        s.previewContent = AnyView(SettingsView(settings: st.settings, sources: st.calendarSources, jobs: st.jobs,
                                                page: .general).tabyPage())
        s.open(tab: .settings)
      })
    }
    return out
  }
}
