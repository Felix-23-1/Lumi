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

  /// Der Saum liest `store.appState?.settings`; nach dem Speichern muss dort sofort der neue Stand stehen.
  @MainActor static func lightSettingsReachStore() async throws {
    let (store, model, _, _) = ShellChecks.makeStore()
    await model.refresh()
    try expectEqual(LumiLightTuning(settings: store.appState?.settings), .standard, "Standard vor dem Speichern")
    _ = await model.services.updateSettings(SettingsPatch(lightRest: true, lightSize: 4, lightBrightness: 5, lightAlertBrightness: 2), apiKey: nil)
    await model.refresh()
    try expectEqual(LumiLightTuning(settings: store.appState?.settings),
                    LumiLightTuning(rest: true, size: 4, brightness: 5, alert: 2), "Insel sieht den neuen Stand")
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
      CheckCase("Licht: gespeicherte Regler erreichen die Insel ohne Neustart (Speichern → AppModel → IslandStore → Tuning)") {
        try await lightSettingsReachStore()
      },
      CheckCase("Licht: Größe und Helligkeit (Stufen, Grenzen, Standard, Ruhe, Hinweise, Deckkraft, Zurücksetzen, Patch)") {
        try expectEqual(LumiLightTuning.sizeFactors, [0.5, 0.75, 1, 1.4, 1.8])
        try expectEqual(LumiLightTuning.brightnessFactors, [0.4, 0.7, 1, 1.35, 1.7])
        for (i, f) in LumiLightTuning.sizeFactors.enumerated() { try expectEqual(LumiLightTuning.sizeFactor(i + 1), f) }
        for (i, f) in LumiLightTuning.brightnessFactors.enumerated() { try expectEqual(LumiLightTuning.brightnessFactor(i + 1), f) }
        try expectEqual(LumiLightTuning.sizeFactor(0), 0.5, "unter 1 wird 1")
        try expectEqual(LumiLightTuning.sizeFactor(99), 1.8, "über 5 wird 5")
        try expectEqual(LumiLightTuning.brightnessFactor(-4), 0.4)
        try expectEqual(LumiLightTuning(size: 7, brightness: 0, alert: 3).size, 5)
        try expectEqual(LumiLightTuning(size: 7, brightness: 0, alert: 3).brightness, 1)
        try expectEqual(LumiLightTuning.valueText("normal", 3), "normal · 3 von 5")
        // Standard = heutiges Aussehen.
        let std = LumiLightTuning(settings: TabySettings.defaults)
        try expect(std.isStandard && std == .standard, "Standardwerte")
        try expectEqual(std.sizeFactor, 1)
        let all: [LumiLightState] = [.rest, .sleep, .focus, .thinking, .listening, .has, .done, .error]
        for st in all {
          try expectEqual(std.level(st), st.level, "Standard \(st) wie heute")
          try expectEqual(std.opacity(0.42, st), 0.42 * st.level)
        }
        try expectEqual(std.level(.rest), 0, "Ruhe aus bei Schalter aus")
        try expectEqual(LumiLightTuning(rest: false, brightness: 5).level(.rest), 0, "auch bei hoher Helligkeit")
        try expectEqual(std.lampOpacity(.done, dark: true), 0.30)
        try expectEqual(std.lampOpacity(.rest, dark: false), 0.26 * 0.55)
        // Ruhe an: 0,75 mal Helligkeitsfaktor (vorher 0,35: auf Wallpaper nahezu unsichtbar, Snapshots licht-saum-notch-*).
        try expectEqual(LumiLightTuning.restShare, 0.75)
        try expectEqual(LumiLightTuning(rest: true).level(.rest), 0.75)
        try expect(LumiLightTuning(rest: true).opacity(0.42, .rest) >= 0.3, "Ruhe bei Stufe 3 deutlich sichtbar")
        try expect(LumiLightTuning(rest: true).level(.rest) < LumiLightState.has.level, "Ruhe bleibt leiser als „hat etwas“")
        try expect(LumiLightTuning(rest: true).opacity(0.55, .rest) > 0, "Ruhe sichtbar")
        try expectEqual(LumiLightTuning(rest: true, brightness: 5).level(.rest), 0.75 * 1.7)
        try expectEqual(LumiLightTuning(rest: true, alert: 1).level(.rest), 0.75, "Ruhe folgt Helligkeit, nicht Hinweise")
        // Fehler, Zuhören, „hat etwas“ folgen „Hinweise und Fehler“, die übrigen „Helligkeit“.
        let t = LumiLightTuning(brightness: 5, alert: 1)
        for st in [LumiLightState.error, .listening, .has] { try expectEqual(t.level(st), 0.4, "\(st) folgt alert") }
        for st in [LumiLightState.done, .thinking, .focus, .sleep] { try expectEqual(t.level(st), st.level * 1.7, "\(st) folgt Helligkeit") }
        try expectEqual(LumiLightTuning(brightness: 1, alert: 5).level(.error), 1.7)
        // Deckkraft nie über 1.
        let max = LumiLightTuning(rest: true, size: 5, brightness: 5, alert: 5)
        for st in all {
          for base in [0.42, 0.55, 1] { try expect(max.opacity(base, st) <= 1, "Deckkraft \(st) ≤ 1") }
          for dark in [true, false] { try expect(max.lampOpacity(st, dark: dark) <= 1) }
        }
        try expectEqual(max.opacity(0.55, .error), 0.55 * 1.7, "0,935")
        try expectEqual(LumiLightTuning(brightness: 5).opacity(1, .done), 1, "begrenzt auf 1")
        // Einstellungen → Tuning; Zurücksetzen lässt Farben; Patch-Diff.
        var s = TabySettings.defaults
        s.lightRest = true; s.lightSize = 5; s.lightBrightness = 2; s.lightAlertBrightness = 4
        s.lightDark = "9FC98F"; s.lightLight = "3F6A3F"
        try expectEqual(LumiLightTuning(settings: s), LumiLightTuning(rest: true, size: 5, brightness: 2, alert: 4))
        try expectEqual(LumiLightTuning(settings: nil), .standard)
        let p = SettingsLogic.patch(from: .defaults, to: s)
        try expectEqual(p.lightRest, true); try expectEqual(p.lightSize, 5)
        try expectEqual(p.lightBrightness, 2); try expectEqual(p.lightAlertBrightness, 4)
        try expectEqual(SettingsLogic.patch(from: s, to: s).lightSize, nil)
        try expect(SettingsLogic.isEmpty(SettingsLogic.patch(from: s, to: s)), "unverändert = leerer Patch")
        LumiLightTuning.reset(&s)
        try expect(LumiLightTuning(settings: s).isStandard, "Zurücksetzen = Standard")
        try expectEqual(s.lightDark, "9FC98F", "Farben bleiben")
        try expectEqual(s.lightLight, "3F6A3F", "Farben bleiben")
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
    out += lightSnapshots
    return out
  }

  /// Gruppe „Licht“ (Seite Allgemein, dunkel/hell) und Saum-Vergleich für Größe, Helligkeit, Ruhe und Fehler.
  @MainActor private static var lightSnapshots: [SnapshotSpec] {
    var out: [SnapshotSpec] = []
    for (p, tag) in [(ThemePalette.ruhig, "dunkel"), (.pfirsich, "hell")] {
      out.append(SnapshotSpec("licht-einstellungen-\(tag)", size: CGSize(width: TabLayout.contentWidth, height: 1500)) {
        Theme.palette = p
        let fake = FakeServices()
        ThemePalette.select(p.id, in: &fake.current.settings)
        fake.current.settings.lightRest = true
        fake.current.settings.lightSize = 4
        fake.current.settings.lightBrightness = 4
        let model = AppModel(services: fake)
        let s = fake.current
        var view = SettingsView(settings: s.settings, sources: s.calendarSources, jobs: s.jobs, page: .general, privacyState: s)
        view.pageHeight = 1480
        return ViewSnapshots.wrapPicker(view.tabyPage().frame(maxHeight: .infinity, alignment: .top).background(p.island), model)
      })
    }
    // Vergleich: geschlossene Notch (Saum) und Schein, je Zeile andere Werte.
    let rows: [(String, LumiLightTuning, LumiLightState)] = [
      ("Standard 3/3/3", .standard, .done),
      ("Größe 1", LumiLightTuning(size: 1), .done), ("Größe 5", LumiLightTuning(size: 5), .done),
      ("Helligkeit 1", LumiLightTuning(brightness: 1), .done), ("Helligkeit 5", LumiLightTuning(brightness: 5), .done),
      ("Ruhe aus", .standard, .rest), ("Ruhe an", LumiLightTuning(rest: true), .rest),
      ("Fehler 1", LumiLightTuning(alert: 1), .error), ("Fehler 5", LumiLightTuning(alert: 5), .error),
    ]
    for (p, tag) in [(ThemePalette.ruhig, "dunkel"), (.pfirsich, "hell")] {
      out.append(SnapshotSpec("licht-saum-vergleich-\(tag)", size: CGSize(width: 520, height: 1000)) {
        Theme.palette = p
        var base = TabySettings.defaults
        ThemePalette.select(p.id, in: &base)
        return AnyView(VStack(alignment: .leading, spacing: 14) {
          ForEach(0..<rows.count, id: \.self) { LightCompareRow(label: rows[$0].0, tuning: rows[$0].1, state: rows[$0].2, base: base) }
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(p.dark ? Color(shellHex: 0x12141D) : Color(shellHex: 0xECEFF5)))
      })
    }
    // Echte Lage: geschlossene Notch oben mittig auf dunklem bzw. hellem Hintergrund unter halbtransparenter Menüleiste.
    let cells: [(String, LumiLightTuning, LumiLightState)] = [
      ("Ruhe aus", .standard, .rest),
      ("Ruhe an · Hell. 1", LumiLightTuning(rest: true, brightness: 1), .rest),
      ("Ruhe an · Hell. 3", LumiLightTuning(rest: true), .rest),
      ("Ruhe an · Hell. 5", LumiLightTuning(rest: true, brightness: 5), .rest),
      ("Ruhe an · Größe 1", LumiLightTuning(rest: true, size: 1), .rest),
      ("Ruhe an · Größe 5", LumiLightTuning(rest: true, size: 5), .rest),
      ("denken", .standard, .thinking), ("zuhören", .standard, .listening), ("hat etwas", .standard, .has),
    ]
    for (p, tag) in [(ThemePalette.ruhig, "dunkel"), (.pfirsich, "hell")] {
      for (wall, wtag) in [(Color(shellHex: 0x1B2A3A), "dunkles-wallpaper"), (Color(shellHex: 0xD9E2EE), "helles-wallpaper")] {
        out.append(SnapshotSpec("licht-saum-notch-\(tag)-\(wtag)", size: CGSize(width: 780, height: 330)) {
          Theme.palette = p
          var base = TabySettings.defaults
          ThemePalette.select(p.id, in: &base)
          let wallDark = wtag.hasPrefix("dunkles")
          return AnyView(LazyVGrid(columns: Array(repeating: GridItem(.fixed(250), spacing: 8), count: 3), spacing: 8) {
            ForEach(0..<cells.count, id: \.self) { i in
              var st = base
              let t = cells[i].1
              st.lightRest = t.rest; st.lightSize = t.size; st.lightBrightness = t.brightness; st.lightAlertBrightness = t.alert
              return ZStack(alignment: .top) {
                wall
                Rectangle().fill((wallDark ? Color.black : Color.white).opacity(0.35)).frame(height: 24).frame(maxHeight: .infinity, alignment: .top)
                LumiSaum(shape: IslandShape(width: 200, height: 32, bottomRadius: 14, ear: 8), state: cells[i].2, settings: st)
                  .frame(width: 216, height: 32)
                Text(cells[i].0).font(.system(size: 11)).foregroundStyle(wallDark ? Color.white : Color.black).padding(.top, 70)
              }
              .frame(width: 250, height: 100).clipped()
            }
          }.padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color.gray))
        })
      }
    }
    return out
  }
}

/// Eine Zeile des Saum-Vergleichs: Notch mit Saum und Fenster mit Schein.
private struct LightCompareRow: View {
  let label: String
  let tuning: LumiLightTuning
  let state: LumiLightState
  let base: TabySettings

  var body: some View {
    var st = base
    st.lightRest = tuning.rest; st.lightSize = tuning.size; st.lightBrightness = tuning.brightness; st.lightAlertBrightness = tuning.alert
    return HStack(spacing: 18) {
      Text(label).font(.system(size: 12)).foregroundStyle(Theme.text).frame(width: 110, alignment: .leading)
      LumiSaum(shape: UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12), state: state, settings: st)
        .frame(width: 110, height: 22)
        .frame(width: 150, height: 40, alignment: .top)
      ZStack(alignment: .top) {
        Theme.palette.island
        LumiLamp(state: state, settings: st, width: 190, height: 84)
      }
      .frame(width: 190, height: 84).clipped()
    }
  }
}
