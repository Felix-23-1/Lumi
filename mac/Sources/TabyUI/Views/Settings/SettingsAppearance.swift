// Gruppe „Darstellung“ (Seite Allgemein): Thema als Reihe kleiner Farbmuster und der Schalter
// „Innenfläche als Karte“. Ein Wechsel gilt sofort (speichert ohne Wartezeit).
import SwiftUI
import TabyCore

extension SettingsView {
  var appearanceSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "paintpalette", title: "Darstellung")
      ThemeSwatchRow(selected: form.theme) { id in
        ThemePalette.select(id, in: &form)
        applyAppearance()
      }
      PillToggle(title: "Innenfläche als Karte", isOn: Binding(get: { form.insetCard }, set: { v in
        form.insetCard = v
        applyAppearance()
      }))
      Text("Zeigt die Seite als helle Karte im farbigen Rahmen der Insel. Beim Wechsel des Themas gilt dessen Vorschlag.")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .tabyCard()
  }

  /// Gruppe „Licht“: Farbe des Saums an der Notch und des Scheins im offenen Fenster, je Design.
  var lightSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      SectionHeader(symbol: "lightbulb", title: "Licht")
      LumiLightPicker(title: "Dunkles Design", dark: true, stored: form.lightDark) { v in
        form.lightDark = v
        applyAppearance()
      }
      LumiLightPicker(title: "Helles Design", dark: false, stored: form.lightLight) { v in
        form.lightLight = v
        applyAppearance()
      }
      lightTuningControls
      Text("Lumi leuchtet als Saum an der Notch und als Schein im offenen Fenster. „Größe“ und „Helligkeit“ gelten für beide Designs, nur die Farbe ist je Design. „Hinweise und Fehler“ stellt Zuhören, „hat etwas“ und Fehler getrennt ein; Fehler bleiben immer in der Warnfarbe.")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .tabyCard()
  }

  /// Größe, Helligkeit, Hinweise und Fehler, Ruhe-Schalter, Zurücksetzen und Live-Vorschau.
  private var lightTuningControls: some View {
    let t = LumiLightTuning(settings: form)
    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 8) {
          LumiLightSlider(title: "Größe", step: form.lightSize, words: LumiLightTuning.sizeWords) { v in
            form.lightSize = v; saveLight()
          }
          LumiLightSlider(title: "Helligkeit", step: form.lightBrightness, words: LumiLightTuning.brightnessWords) { v in
            form.lightBrightness = v; saveLight()
          }
          LumiLightSlider(title: "Hinweise und Fehler", step: form.lightAlertBrightness,
                          words: LumiLightTuning.brightnessWords) { v in
            form.lightAlertBrightness = v; saveLight()
          }
        }
        LumiLightPreview(tuning: t, color: LumiLightColor.color(settings: form, dark: Theme.palette.dark))
      }
      PillToggle(title: "In Ruhe leise leuchten", isOn: Binding(get: { form.lightRest }, set: { v in
        form.lightRest = v; saveLight()
      }), info: "Aus: In Ruhe zeigt die geschlossene Notch keinen Saum. An: Der Saum bleibt auch in Ruhe leise sichtbar und folgt „Helligkeit“.")
      PillToggle(title: "Schein im offenen Fenster", isOn: Binding(get: { form.lightInside }, set: { v in
        form.lightInside = v; saveLight()
      }), info: "Aus: Im geöffneten Lumi ist kein Licht. Der Saum außen an der Notch bleibt und lässt sich oben einstellen. An: Von der Notch fällt ein weicher Lichtkegel ins Fenster.")
      HStack {
        Spacer(minLength: 0)
        Button("Zurücksetzen") {
          LumiLightTuning.reset(&form); saveLight()
        }
        .buttonStyle(RuhigLinkStyle(muted: true))
        .disabled(t.isStandard)
        .opacity(t.isStandard ? 0.4 : 1)
        .help("Alle Regler normal, Ruhe aus; die Farben bleiben")
      }
    }
  }

  /// Regler und Schalter speichern wie die Farbwahl; die Insel baut sich danach neu auf (verzögert, nicht mitten im Ziehen).
  private func saveLight() { SettingsPage.requested = page }

  /// Sofort speichern; die Insel baut sich im neuen Thema neu auf und öffnet wieder diese Seite.
  private func applyAppearance() {
    SettingsPage.requested = page
    commit()
  }
}

/// Farbmuster mit Namen (eins je Thema); das gewählte trägt einen Akzentring und einen Haken. Pfeiltasten wechseln.
struct ThemeSwatchRow: View {
  let selected: String
  let choose: (String) -> Void
  @FocusState private var focused: Bool

  var body: some View {
    let current = ThemePalette.named(selected)
    // Bricht in der schmalen Insel-Ansicht in zwei Reihen um, statt über den Rand zu laufen.
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 8, alignment: .top)],
              alignment: .leading, spacing: 10) {
      ForEach(ThemePalette.all, id: \.id) { p in
        Button { choose(p.id) } label: { swatch(p, on: p.id == current.id) }
          .buttonStyle(.plain)
          .accessibilityLabel("Thema \(p.name)")
          .accessibilityAddTraits(p.id == current.id ? .isSelected : [])
      }
    }
    .focusable()
    .focused($focused)
    .focusEffectDisabled()
    .onKeyPress(.leftArrow) { step(-1, from: current) }
    .onKeyPress(.rightArrow) { step(1, from: current) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Thema")
  }

  private func step(_ d: Int, from p: ThemePalette) -> KeyPress.Result {
    let all = ThemePalette.all
    guard let i = all.firstIndex(where: { $0.id == p.id }) else { return .ignored }
    choose(all[(i + d + all.count) % all.count].id)
    return .handled
  }

  private func swatch(_ p: ThemePalette, on: Bool) -> some View {
    VStack(spacing: 6) {
      ZStack(alignment: .bottomTrailing) {
        // Mini-Insel: Grund, Fläche, Balken und Akzent des Themas.
        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.island)
          .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 3) {
              RoundedRectangle(cornerRadius: 2).fill(p.groupOverdue).frame(width: 30, height: 6)
              RoundedRectangle(cornerRadius: 2).fill(p.groupToday).frame(width: 22, height: 6)
              Circle().fill(p.accent).frame(width: 8, height: 8)
            }
            .padding(7)
          }
          .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        if on {
          Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.onAccent)
            .frame(width: 16, height: 16).background(Circle().fill(Theme.accent))
            .offset(x: 4, y: 4)
        }
      }
      .frame(width: 64, height: 44)
      .padding(3)
      .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
        .strokeBorder(on ? Theme.accent : (focused ? Theme.hairline : .clear), lineWidth: 2))
      Text(p.name).font(.system(size: 11, weight: on ? .semibold : .regular))
        .foregroundStyle(on ? Theme.text : Theme.secondary)
        .lineLimit(1).minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity)
    .contentShape(Rectangle())
  }
}

/// Lichtfarbe eines Designs: Voreinstellungen als runde Muster, „Eigene“ über den Farbkreis des Systems,
/// Live-Vorschau (Mini-Notch mit Saum) und Hinweis, wenn die Farbe auf dem Grund kaum zu sehen ist.
struct LumiLightPicker: View {
  let title: String
  let dark: Bool
  /// Gespeichert: "RRGGBB" oder "" (= erste Voreinstellung).
  let stored: String
  let choose: (String) -> Void
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let hex = LumiLightColor.hex(stored, dark: dark)
    let presets = LumiLightColor.presets(dark: dark)
    let custom = !presets.contains { LumiLightColor.parse($0.hex) == hex }
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
        Spacer(minLength: 8)
        preview(Color(shellHex: hex))
      }
      HStack(spacing: 8) {
        ForEach(presets, id: \.id) { p in
          let on = LumiLightColor.parse(p.hex) == hex
          Button { choose(p.hex) } label: { dot(Color(shellHex: LumiLightColor.parse(p.hex) ?? 0), on: on) }
            .buttonStyle(.plain)
            .help(p.name)
            .accessibilityLabel("Licht \(p.name)")
            .accessibilityAddTraits(on ? .isSelected : [])
        }
        customWell(hex: hex, on: custom)
        Spacer(minLength: 0)
        if !stored.isEmpty {
          Button("Zurücksetzen") { choose("") }.buttonStyle(RuhigLinkStyle(muted: true))
        }
      }
      if !LumiLightColor.visible(hex, dark: dark) {
        HStack(spacing: 8) {
          Text(dark ? "Auf Dunkel kaum sichtbar" : "Auf Hell kaum sichtbar")
            .font(.system(size: 11)).foregroundStyle(Theme.secondary)
          Button("Sichtbar machen") { choose(String(format: "%06X", LumiLightColor.makeVisible(hex, dark: dark))) }
            .buttonStyle(RuhigLinkStyle())
        }
      }
    }
  }

  /// Systemfarbkreis (NSColorPanel) für eine eigene Farbe; in Snapshots nur ein Muster.
  @ViewBuilder private func customWell(hex: UInt32, on: Bool) -> some View {
    if snapshot {
      dot(Color(shellHex: hex), on: on)
    } else {
      ColorPicker("Eigene", selection: Binding(
        get: { Color(shellHex: hex) },
        set: { c in if let s = LumiLightColor.string(c) { choose(s) } }), supportsOpacity: false)
        .labelsHidden()
        .help("Eigene Farbe")
        .accessibilityLabel("Eigene Lichtfarbe")
        .overlay(alignment: .bottomTrailing) {
          if on { Circle().fill(Theme.accent).frame(width: 7, height: 7).offset(x: 2, y: 2) }
        }
    }
  }

  private func dot(_ c: Color, on: Bool) -> some View {
    Circle().fill(c)
      .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 1))
      .frame(width: 20, height: 20)
      .padding(3)
      .overlay(Circle().strokeBorder(on ? Theme.accent : .clear, lineWidth: 2))
  }

  /// Mini-Notch mit Saum auf dem Grund des Designs.
  private func preview(_ c: Color) -> some View {
    let notch = UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6)
    return ZStack(alignment: .top) {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(dark ? Color(shellHex: 0x12141D) : Color(shellHex: 0xECEFF5))
      notch.fill(Color.black)
        .shadow(color: c.opacity(0.42), radius: 7, y: 4)
        .shadow(color: c.opacity(0.55), radius: 2, y: 1)
        .frame(width: 54, height: 12)
    }
    .frame(width: 96, height: 30)
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    .accessibilityHidden(true)
  }
}

/// Regler mit fünf Stufen; Wert als Wort und Zahl daneben („normal · 3 von 5“), auch für VoiceOver.
struct LumiLightSlider: View {
  let title: String
  let step: Int
  let words: [String]
  let set: (Int) -> Void
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let s = LumiLightTuning.clamp(step)
    VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
        Spacer(minLength: 8)
        Text(LumiLightTuning.valueText(words[s - 1], s))
          .font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.secondary)
      }
      if snapshot {
        // Native Regler zeichnet ImageRenderer nicht; Ersatz nur für Bilder.
        GeometryReader { g in
          ZStack(alignment: .leading) {
            Capsule().fill(Theme.surface3).frame(height: 4)
            Capsule().fill(Theme.accent).frame(width: g.size.width * CGFloat(s - 1) / 4, height: 4)
            Circle().fill(.white).frame(width: 16, height: 16)
              .offset(x: (g.size.width - 16) * CGFloat(s - 1) / 4)
          }
          .frame(maxHeight: .infinity)
        }
        .frame(height: 24)
      } else {
        Slider(value: Binding(get: { Double(s) }, set: { set(LumiLightTuning.clamp(Int($0.rounded()))) }), in: 1...5, step: 1)
          .tint(Theme.accent)
          .accessibilityLabel(title)
          .accessibilityValue("\(s) von 5, \(words[s - 1])")
      }
      HStack {
        Text(words[0]); Spacer(); Text(words[4])
      }
      .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
    }
  }
}

/// Live-Vorschau: oben die geschlossene Mini-Notch mit Saum, darunter ein Mini-Fenster mit Lampenschein.
struct LumiLightPreview: View {
  let tuning: LumiLightTuning
  let color: Color

  var body: some View {
    let dark = Theme.palette.dark
    let notch = UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6)
    let z = tuning.sizeFactor
    // Vorschau zeigt den aktiven Zustand (Ruhe-Schalter wirkt nur an der echten Notch).
    let state = LumiLightState.done
    ZStack(alignment: .top) {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(dark ? Color(shellHex: 0x12141D) : Color(shellHex: 0xECEFF5))
      notch.fill(Color.black)
        .shadow(color: color.opacity(tuning.opacity(0.42, state)), radius: 7 * z, y: 4)
        .shadow(color: color.opacity(tuning.opacity(0.55, state)), radius: 2 * z, y: 1)
        .frame(width: 54, height: 12)
      ZStack(alignment: .top) {
        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(dark ? Color(shellHex: 0x050506) : Color(shellHex: 0xFBFBFC))
        Rectangle()
          .fill(EllipticalGradient(colors: [color.opacity(tuning.lampOpacity(state, dark: dark)), color.opacity(0)],
                                   center: .top, startRadiusFraction: 0, endRadiusFraction: 0.5))
          .frame(width: 70 * z, height: 36 * z)
        UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4).fill(Color.black)
          .frame(width: 36, height: 7)
      }
      .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
      .frame(width: 84, height: 40)
      .padding(.top, 26)
    }
    .frame(width: 104, height: 70)
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    .accessibilityHidden(true)
  }
}
