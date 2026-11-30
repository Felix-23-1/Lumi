// Bausteine des Designs "Ruhig" (docs/design-team/MOCKUP-SPEC.md §5): Abschnittskopf, Listenzeile,
// Aufgaben-Ring, Status-Punkt, Fortschrittsbalken, Eingabefeld, Segment, Textknopf und Knopf.
// Nur diese Bausteine, keine neuen Farben, Rahmen oder Karten. Jeder Baustein hat genau eine Umsetzung;
// die Quiet*-/Detail*-Namen der Liste+Detail-Ansichten zeigen darauf.
import SwiftUI
import TabyCore

/// Abschnittskopf ("cap"): 600 11 GROSS t3, optional Anzahl.
struct RuhigCap: View {
  let text: String
  var count: Int?

  var body: some View {
    HStack(spacing: 6) {
      Text(text).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.5)
      if let count { Text("\(count)").font(.system(size: 11)).monospacedDigit().opacity(0.7) }
      Spacer(minLength: 0)
    }
    .foregroundStyle(Theme.tertiary)
    .frame(minHeight: 16)
    .accessibilityAddTraits(.isHeader)
  }
}

/// Getönter Gruppen-Balken (THEMES.md „Neue Überschrift“): ganze Breite, Höhe 28, Radius 8, 600 11 GROSS in der
/// Gruppen-Textfarbe auf der Gruppenfarbe, dahinter Anzahl und (einklappbar) der Pfeil rechts.
enum BandKind { case overdue, today, later, none }

struct RuhigBand<Trailing: View>: View {
  let text: String
  let kind: BandKind
  var count: Int?
  /// nil: nicht einklappbar (kein Pfeil).
  var folded: Bool?
  @ViewBuilder var trailing: () -> Trailing

  var body: some View {
    let (fill, ink) = Self.colors(kind)
    HStack(spacing: 8) {
      Text(text).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.5).lineLimit(1)
      if let count { Text("\(count)").font(.system(size: 11)).monospacedDigit().opacity(0.9) }
      Spacer(minLength: 0)
      trailing()
      if let folded {
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
          .rotationEffect(.degrees(folded ? -90 : 0))
          .accessibilityHidden(true)
      }
    }
    .foregroundStyle(ink)
    .padding(.horizontal, 10)
    .frame(height: 28)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill))
    // Kein Überstand wie im Mockup (-10): die Listen schneiden seitlich ab, sonst fehlten Ecken und Innenabstand.
    .accessibilityAddTraits(.isHeader)
  }

  static func colors(_ kind: BandKind) -> (fill: Color, text: Color) {
    let p = Theme.palette
    switch kind {
    case .overdue: return (p.groupOverdue, p.groupOverdueText)
    case .today: return (p.groupToday, p.groupTodayText)
    case .later: return (p.groupLater, p.groupLaterText)
    case .none: return (p.groupNone, p.groupNoneText)
    }
  }
}

extension RuhigBand where Trailing == EmptyView {
  init(text: String, kind: BandKind, count: Int? = nil, folded: Bool? = nil) {
    self.init(text: text, kind: kind, count: count, folded: folded) { EmptyView() }
  }
}

/// 6-pt-Punkt: Akzent, Warnung oder grau (Status).
struct RuhigDot: View {
  enum Kind { case accent, warn, off }
  var kind: Kind = .accent

  var body: some View {
    Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
  }

  private var color: Color {
    switch kind {
    case .accent: Theme.accent
    case .warn: Theme.warn
    case .off: Theme.tertiary.opacity(0.5)
    }
  }
}

/// Meta-Text rechts in der Zeile: 12 t3, optional Punkt davor.
struct RuhigMeta: View {
  let text: String
  var dot: RuhigDot.Kind?
  /// Warnungen in t2 statt t3 (Punkt + Text, kein Ausrufezeichen).
  var tone: Color = Theme.tertiary
  var lines = 1

  var body: some View {
    HStack(spacing: 6) {
      if let dot { RuhigDot(kind: dot) }
      Text(text).font(.system(size: 12)).foregroundStyle(tone).lineLimit(lines).truncationMode(.tail)
    }
  }
}

/// Listenzeile ("lrow"): min. 38 hoch, Innenabstand 10 (ragt 10 über die Textkante), Radius 8, Hover s2.
struct RuhigRow<Content: View>: View {
  var minHeight: CGFloat = 38
  var spacing: CGFloat = 12
  @ViewBuilder var content: () -> Content
  @State private var hover = false

  var body: some View {
    HStack(spacing: spacing) { content() }
      .padding(.horizontal, 10)
      .frame(minHeight: minHeight)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.surface2 : .clear))
      .contentShape(Rectangle())
      .onHover { h in withAnimation(Theme.ease(0.18)) { hover = h } }
      .padding(.horizontal, -10)
  }
}

/// Aufgaben-Ring: 22 pt, Abhaken zeichnet Ring (320 ms), Haken (180 ms, +200 ms).
struct RuhigRing: View {
  let checked: Bool
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      ZStack {
        Circle().stroke(hover && !checked ? Theme.accent : Theme.ringIdle, lineWidth: 1.5)
          .opacity(checked ? 0 : 1)
        Circle().trim(from: 0, to: checked ? 1 : 0)
          .stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
          .rotationEffect(.degrees(-90))
          .animation(Theme.ease(0.32), value: checked)
        RuhigCheck().trim(from: 0, to: checked ? 1 : 0)
          .stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
          .animation(Theme.ease(0.18, delay: checked ? 0.2 : 0), value: checked)
      }
      .frame(width: 20, height: 20)
      .frame(width: 22, height: 22)
      .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .onHover { hover = $0 }
    .accessibilityLabel(checked ? "Erledigt" : "Abhaken")
  }
}

private struct RuhigCheck: Shape {
  func path(in r: CGRect) -> Path {
    var p = Path()
    p.move(to: CGPoint(x: r.width * 0.3, y: r.height * 0.5))
    p.addLine(to: CGPoint(x: r.width * 0.46, y: r.height * 0.66))
    p.addLine(to: CGPoint(x: r.width * 0.72, y: r.height * 0.36))
    return p
  }
}

/// Titel mit Durchstreichlinie, die sich von links nach rechts zieht (320 ms, +120 ms).
struct RuhigStrikeText: View {
  let text: String
  let struck: Bool

  var body: some View {
    Text(text)
      .font(.system(size: 13))
      .foregroundStyle(struck ? Theme.tertiary : Theme.text)
      .lineLimit(1)
      .overlay(alignment: .leading) {
        Rectangle().fill(Theme.tertiary).frame(height: 1)
          .scaleEffect(x: struck ? 1 : 0, anchor: .leading)
      }
      .animation(Theme.ease(0.32, delay: struck ? 0.12 : 0), value: struck)
  }
}

/// Zusammenfalten der Zeile nach dem Abhaken (Höhe 0 + Fade, 320 ms).
struct RuhigFold: ViewModifier {
  let folded: Bool
  func body(content: Content) -> some View {
    content.opacity(folded ? 0 : 1).scaleEffect(x: 1, y: folded ? 0.01 : 1, anchor: .top)
  }
}

extension AnyTransition {
  static var ruhigFold: AnyTransition {
    .asymmetric(
      insertion: .opacity,
      removal: .modifier(active: RuhigFold(folded: true), identity: RuhigFold(folded: false)))
  }
}

/// Fortschrittsbalken: 3 hoch, s3, Füllung Akzent.
struct RuhigBar: View {
  let value: Double

  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Theme.surface3)
        Capsule().fill(Theme.accent).frame(width: g.size.width * min(1, max(0, value)))
      }
    }
    .frame(height: 3)
    .accessibilityElement()
    .accessibilityLabel("Fortschritt")
    .accessibilityValue("\(Int(min(1, max(0, value)) * 100)) Prozent")
  }
}

/// Textknopf ("link"): Akzent 600 12, Hover s2.
struct RuhigLinkStyle: ButtonStyle {
  var muted = false
  func makeBody(configuration: Configuration) -> some View {
    Inner(configuration: configuration, muted: muted)
  }

  private struct Inner: View {
    let configuration: Configuration
    let muted: Bool
    @State private var hover = false
    var body: some View {
      configuration.label
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(muted ? Theme.tertiary : Theme.accent)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Theme.surface2 : .clear))
        .onHover { hover = $0 }
    }
  }
}

/// Knopf ("btn"): 28 hoch, Pille, s2 (Hover s3), 600 12; primär Akzent.
struct RuhigButtonStyle: ButtonStyle {
  var primary = false
  func makeBody(configuration: Configuration) -> some View {
    QuietButtonBody(configuration: configuration, kind: primary ? .primary : .secondary, compact: false)
  }
}

typealias DetailButtonKind = QuietButtonKind
/// Knöpfe des Details: dieselbe Umsetzung wie `RuhigButtonStyle` und `PillButtonStyle`.
struct DetailButtonStyle: ButtonStyle {
  var kind: DetailButtonKind = .secondary
  func makeBody(configuration: Configuration) -> some View {
    QuietButtonBody(configuration: configuration, kind: kind, compact: false)
  }
}

/// Die eine Knopf-Umsetzung: 600 12, Pille, Druck 0,97, Hover s3 (primär: 6 % heller).
struct QuietButtonBody: View {
  let configuration: ButtonStyleConfiguration
  let kind: QuietButtonKind
  let compact: Bool
  @State private var hover = false
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduce

  var body: some View {
    configuration.label
      .font(.system(size: 12, weight: .semibold))
      .foregroundStyle(foreground)
      .padding(.horizontal, compact || kind != .primary && kind != .secondary ? 10 : 14)
      .frame(height: compact ? 24 : 28)
      .background(Capsule().fill(fill))
      .brightness(kind == .primary && hover ? 0.06 : 0)
      .contentShape(Capsule())
      .scaleEffect(configuration.isPressed && !reduce ? 0.97 : 1)
      .opacity(enabled ? 1 : 0.4)
      .calm(value: configuration.isPressed)
      .calm(value: hover)
      .onHover { hover = $0 }
  }

  private var foreground: Color {
    switch kind {
    case .primary: Theme.onAccent
    case .secondary: Theme.text
    case .ghost: hover ? Theme.text : Theme.secondary
    case .link: Theme.accent
    case .danger: Theme.warn
    }
  }

  private var fill: Color {
    switch kind {
    case .primary: Theme.accent
    case .secondary: hover ? Theme.surface3 : Theme.surface2
    case .ghost, .link, .danger: hover ? Theme.surface2 : .clear
    }
  }
}

/// Kleine Tastenkapsel (⏎): 600 10, Haarlinie, Radius 4.
struct RuhigKbd: View {
  let key: String
  var body: some View {
    Text(key).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiary)
      .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 16)
      .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.hairline, lineWidth: 1))
  }
}

/// Eingabefeld ("field"): 40 hoch, Radius 12, s2, Plus-Icon, Text, Zusatz, ⏎; Fokus: 2-pt-Akzentring.
struct RuhigField<Trailing: View>: View {
  let placeholder: String
  @Binding var text: String
  var icon = "plus"
  var focusTick = 0
  var showsReturn = true
  var onSubmit: () -> Void = {}
  @ViewBuilder var trailing: () -> Trailing
  @FocusState private var focused: Bool
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: icon).font(.system(size: 13, weight: .regular)).foregroundStyle(Theme.tertiary).frame(width: 16)
      ZStack(alignment: .leading) {
        if text.isEmpty { Text(placeholder).foregroundStyle(Theme.tertiary).lineLimit(1).allowsHitTesting(false) }
        if snapshot {
          Text(text).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        } else {
          TextField("", text: $text).textFieldStyle(.plain).focused($focused).onSubmit(onSubmit)
        }
      }
      .font(.system(size: 13))
      .foregroundStyle(Theme.text)
      trailing()
      if showsReturn { RuhigKbd(key: "⏎") }
    }
    .padding(.leading, 14).padding(.trailing, 8)
    .frame(height: 40)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2).opacity(focused ? 1 : 0))
    .calm(value: focused)
    .onChange(of: focusTick) { _, _ in focused = true }
  }
}

extension RuhigField where Trailing == EmptyView {
  init(placeholder: String, text: Binding<String>, icon: String = "plus", focusTick: Int = 0, showsReturn: Bool = true) {
    self.init(placeholder: placeholder, text: text, icon: icon, focusTick: focusTick, showsReturn: showsReturn) { EmptyView() }
  }
}

/// Segment ("seg"): Pille s2, Segmente 24 hoch, aktiv s3 + 600.
struct RuhigSeg<ID: Hashable>: View {
  let items: [(id: ID, title: String)]
  let selected: ID?
  let onPick: (ID) -> Void

  var body: some View {
    HStack(spacing: 2) {
      ForEach(items, id: \.id) { item in
        let on = item.id == selected
        Button { onPick(item.id) } label: {
          Text(item.title).font(.system(size: 12, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Theme.text : Theme.secondary)
            .padding(.horizontal, 12).frame(height: 24)
            .background(Capsule().fill(on ? Theme.surface3 : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
      }
    }
    .padding(2)
    .background(Capsule().fill(Theme.surface2))
    .calm(value: selected)
  }
}

/// Textknopf in einer Filterzeile (Kategorie, Ordner, Kennzeichen): ruhiger Text, aktiv Akzent + 600. Kein Chip, kein Rahmen.
struct RuhigTab: View {
  let text: String
  var symbol: String?
  let selected: Bool
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
        Text(text).font(.system(size: 12, weight: selected ? .semibold : .regular)).lineLimit(1)
      }
      .foregroundStyle(selected ? Theme.accent : (hover ? Theme.text : Theme.secondary))
      .padding(.horizontal, 6).padding(.vertical, 2)
      .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Theme.surface2 : .clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hover = $0 }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// Eingabefeld der Liste+Detail-Ansichten: dieselbe Umsetzung wie `RuhigField` (Symbol statt `icon`).
struct QuietField<Trailing: View>: View {
  let symbol: String
  let placeholder: String
  @Binding var text: String
  var onSubmit: () -> Void = {}
  @ViewBuilder var trailing: () -> Trailing

  var body: some View {
    RuhigField(placeholder: placeholder, text: $text, icon: symbol, onSubmit: onSubmit, trailing: trailing)
  }
}

extension QuietField where Trailing == EmptyView {
  init(symbol: String, placeholder: String, text: Binding<String>, onSubmit: @escaping () -> Void = {}) {
    self.init(symbol: symbol, placeholder: placeholder, text: text, onSubmit: onSubmit) { EmptyView() }
  }
}

/// Umschalter mit Binding: dieselbe Umsetzung wie `RuhigSeg`.
struct QuietSegment<ID: Hashable>: View {
  let items: [(id: ID, title: String)]
  @Binding var selection: ID

  var body: some View {
    RuhigSeg(items: items, selected: selection) { id in withAnimation(Theme.snappy) { selection = id } }
      .fixedSize()
  }
}

/// Textknopf im Filter: dieselbe Umsetzung wie `RuhigTab`.
typealias QuietPill = RuhigTab

/// Runder Symbolknopf (`xb`) für Aktionen im Detail und im Feld.
struct QuietIconButton: View {
  let symbol: String
  let label: String
  var size: CGFloat = 28
  let action: () -> Void

  var body: some View {
    Button(action: action) { Image(systemName: symbol) }
      .buttonStyle(RoundIconButtonStyle(size: size))
      .help(label)
      .accessibilityLabel(label)
  }
}
