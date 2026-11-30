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

  /// Sofort speichern; die Insel baut sich im neuen Thema neu auf und öffnet wieder diese Seite.
  private func applyAppearance() {
    SettingsPage.requested = page
    commit()
  }
}

/// Sechs Farbmuster mit Namen; das gewählte trägt einen Akzentring und einen Haken. Pfeiltasten wechseln.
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
