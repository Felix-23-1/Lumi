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
      Text("Lumi leuchtet als Saum an der Notch und als Schein im offenen Fenster. Fehler bleiben immer in der Warnfarbe.")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .tabyCard()
  }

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
