// Wiederverwendbare Bausteine der Ansichten: Farben, Knopfstile, Karte,
// Abschnittsüberschrift, Chips, Eingabekapsel, Häkchen, Tipp-Punkte und ein
// Scrollbereich mit natürlicher Höhe (die Insel federt auf unsere Höhe).
import SwiftUI
import TabyCore

// MARK: - Theme

enum Theme {
  // Ruhiges Design (Mockup "5 Ruhig", MOCKUP-SPEC §2): eine Akzentfarbe, Status nur über Text und Punkt.
  // Alle Farben kommen aus dem aktiven Thema (ThemePalette.swift); "ruhig" sind die bisherigen Werte.
  nonisolated(unsafe) static var palette: ThemePalette = .ruhig
  /// Flächen s1 (#101114), s2 (#17181C), s3 (#202228).
  static var surface1: Color { palette.surface1 }
  static var surface2: Color { palette.surface2 }
  static var surface3: Color { palette.surface3 }
  /// Haarlinie: weiß 8 %.
  static var hairline: Color { palette.hairline }
  // Alte Namen bleiben, damit die Aufrufer übersetzen; sie zeigen auf s1/s2/s3.
  static var card: Color { surface1 }
  static var cardStroke: Color { hairline }
  static var raised: Color { surface2 }
  static var raisedHover: Color { surface3 }
  static var capsule: Color { surface2 }
  static var capsuleHover: Color { surface3 }

  static var text: Color { palette.text }  // #F4F1EA
  static var secondary: Color { palette.t2 }  // #B4B8C0 (t2)
  static var tertiary: Color { palette.t3 }  // #8E939C (t3)

  /// Chat-Eingabepille: rgba(58,58,60,.85).
  static var pillFill: Color { palette.pillFill }
  /// Akzent #7EA6E8 und Text darauf #0B0C0E.
  static var accent: Color { palette.accent }
  static var onAccent: Color { palette.onAccent }
  /// „Hört zu“-Ring der Eingabepille #8FD3FF.
  static var listen: Color { palette.listen }
  /// Warnpunkt #D9958B.
  static var warn: Color { palette.warn }
  /// Vordergrund, der früher fest weiß war (Ruhig: weiß, helle Themen: Textfarbe).
  static var ink: Color { palette.ink }

  // Alte Farbnamen auf die ruhige Palette: Warnung/überfällig = warn, aktiv/Erfolg = Akzent, Deko = t2/t3.
  static var red: Color { warn }
  static var amber: Color { warn }
  static var orange: Color { warn }
  static var green: Color { accent }
  static var blue: Color { accent }
  static var purple: Color { secondary }
  static var teal: Color { secondary }

  // Eine Bewegungsfamilie (180 / 320 / 520 ms, cubic-bezier .22,.7,.2,1). Die Feder gibt es nur beim Öffnen der Insel.
  static func ease(_ seconds: Double, delay: Double = 0) -> Animation {
    .timingCurve(0.22, 0.7, 0.2, 1, duration: seconds).delay(delay)
  }
  static let snappy = ease(0.18)
  static let spring = ease(0.32)
  static let pop = ease(0.32)
  static let slow = ease(0.52)
  /// Feder des Mockups (cubic-bezier .34,1.14,.5,1) nur für Öffnen/Schließen der Insel.
  static let openSpring = Animation.timingCurve(0.34, 1.14, 0.5, 1, duration: 0.52)
  /// Ring der offenen Aufgabe #646A74.
  static var ringIdle: Color { palette.ringIdle }

  /// Innenabstand des Inhaltsbereichs.
  static let pad: CGFloat = 12
  static let radius: CGFloat = 18

  /// Einfügen/Entfernen von Listenzeilen.
  static let rowTransition = AnyTransition.asymmetric(
    insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .top)),
    removal: .opacity.combined(with: .scale(scale: 0.92))
  )
}

extension CalendarSourceKind {
  var color: Color {
    switch self {
    case .local: Theme.accent
    case .apple: Theme.secondary
    case .notion: Theme.tertiary
    case .ics: Theme.secondary
    case .caldav: Theme.tertiary
    case .microsoft: Theme.accent
    }
  }

  var germanName: String {
    switch self {
    case .local: "Lokal"
    case .apple: "Apple Kalender"
    case .notion: "Notion"
    case .ics: "ICS-Abo"
    case .caldav: "CalDAV"
    case .microsoft: "Outlook"
    }
  }

  var symbol: String {
    switch self {
    case .local: "internaldrive"
    case .apple: "applelogo"
    case .notion: "doc.text"
    case .ics: "link"
    case .caldav: "server.rack"
    case .microsoft: "envelope.badge"
    }
  }
}

// MARK: - "Jetzt" für Ansichten

private struct TabyNowKey: EnvironmentKey {
  static let defaultValue: String? = nil
}

private struct TabySnapshotKey: EnvironmentKey {
  static let defaultValue = false
}

private struct IslandIdleStillKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  /// true, wenn die offene Insel seit 10 s unbedient ist (`IslandStore.mascotStill`); Figuren im Inhalt ruhen dann.
  var islandIdleStill: Bool {
    get { self[IslandIdleStillKey.self] }
    set { self[IslandIdleStillKey.self] = newValue }
  }

  /// true beim Rendern per ImageRenderer: AppKit-gestützte Bausteine
  /// (ScrollView, TextField, TextEditor, DatePicker) werden dort nicht
  /// gezeichnet und deshalb durch einfache Text-/Stapel-Ansichten ersetzt.
  var tabySnapshot: Bool {
    get { self[TabySnapshotKey.self] }
    set { self[TabySnapshotKey.self] = newValue }
  }

  /// Lokaler ISO-Zeitpunkt "YYYY-MM-DDTHH:mm" für Anzeige-Logik (Fälligkeit,
  /// "Heute"). Snapshots/Prüfungen setzen ihn fest; sonst Systemzeit.
  var tabyNow: String? {
    get { self[TabyNowKey.self] }
    set { self[TabyNowKey.self] = newValue }
  }

  /// Höchstens sichtbare Inhaltshöhe der Insel (eingeklappt 380, ausgeklappt mehr).
  /// Listen (`CappedScroll`) wachsen um denselben Zuwachs.
  var tabyContentCap: CGFloat {
    get { self[TabyContentCapKey.self] }
    set { self[TabyContentCapKey.self] = newValue }
  }

  /// true im eigenen Fenster für Chat und Agenten: Listen füllen die Höhe und scrollen, statt zu deckeln.
  var tabyFillHeight: Bool {
    get { self[TabyFillHeightKey.self] }
    set { self[TabyFillHeightKey.self] = newValue }
  }

  /// true, wenn die Seitenspalte der Insel das Kontrollfeld des Agenten-Reiters zeigt (sonst steht es im Reiter).
  var agentControlsInSidePane: Bool {
    get { self[AgentControlsInSidePaneKey.self] }
    set { self[AgentControlsInSidePaneKey.self] = newValue }
  }
}

private struct TabyContentCapKey: EnvironmentKey {
  static let defaultValue: CGFloat = TabLayout.maxContentHeight
}

private struct AgentControlsInSidePaneKey: EnvironmentKey {
  static let defaultValue = false
}

private struct TabyFillHeightKey: EnvironmentKey {
  static let defaultValue = false
}

/// Abschnittsstil: `.card` (Fläche mit Rahmen, Standard) oder `.plain` (Linie und Abstand, ohne Fläche).
enum TabyCardStyle { case card, plain }

private struct TabyCardStyleKey: EnvironmentKey {
  static let defaultValue: TabyCardStyle = .card
}

extension EnvironmentValues {
  var tabyCardStyle: TabyCardStyle {
    get { self[TabyCardStyleKey.self] }
    set { self[TabyCardStyleKey.self] = newValue }
  }
}

extension View {
  /// Fester Zeitpunkt für die Ansichten (Vorschau, Snapshots, Integrator mit Clock).
  public func tabyNow(_ iso: String?) -> some View { environment(\.tabyNow, iso) }

  /// Sichtbare Inhaltshöhe deckeln (eigenes Fenster: sehr groß = keine Deckelung).
  public func tabyContentCap(_ cap: CGFloat) -> some View { environment(\.tabyContentCap, cap) }
}

enum NowResolver {
  static func now(_ env: String?) -> String { env ?? LocalTime.format(Date()) }
  static func today(_ env: String?) -> String { LocalTime.datePart(now(env)) }
}

// MARK: - Knöpfe

/// Bei "Bewegung reduzieren": nur Einblenden/Ausblenden (180 ms), keine Verschiebung und kein Skalieren.
private struct CalmAnimation<V: Equatable>: ViewModifier {
  let animation: Animation
  let value: V
  @Environment(\.accessibilityReduceMotion) private var reduce
  func body(content: Content) -> some View {
    content.animation(reduce ? Theme.snappy : animation, value: value)
  }
}

extension View {
  /// `.animation(_:value:)` der ruhigen Kurve, bei reduzierter Bewegung auf 180 ms Überblenden begrenzt.
  func calm<V: Equatable>(_ animation: Animation = Theme.snappy, value: V) -> some View {
    modifier(CalmAnimation(animation: animation, value: value))
  }
}

/// Knopfarten des ruhigen Designs. `PillKind` und `DetailButtonKind` sind dasselbe.
enum QuietButtonKind { case primary, secondary, ghost, link, danger }
typealias PillKind = QuietButtonKind

/// Kapsel-Knopf "btn": 28 hoch, s2 (Hover s3), 600 12, Druck 0,97; primär Akzent mit Text auf Akzent.
/// `compact` ist 24 hoch (Zeilen). ghost/link ohne Fläche, danger = Warnfarbe als Text.
struct PillButtonStyle: ButtonStyle {
  var kind: PillKind = .secondary
  var compact = false

  func makeBody(configuration: Configuration) -> some View {
    QuietButtonBody(configuration: configuration, kind: kind, compact: compact)
  }
}

/// Runder Symbol-Knopf "xb": 28 rund, s2 mit s3 beim Darüberfahren; `filled` = Akzent (z. B. Senden).
struct RoundIconButtonStyle: ButtonStyle {
  var size: CGFloat = 28
  var filled = false
  var tint: Color = Theme.secondary

  func makeBody(configuration: Configuration) -> some View {
    IconBody(configuration: configuration, size: size, filled: filled, tint: tint)
  }

  private struct IconBody: View {
    let configuration: Configuration
    let size: CGFloat
    let filled: Bool
    let tint: Color
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
      configuration.label
        .font(.system(size: size * 0.46, weight: .semibold))
        .foregroundStyle(filled ? Theme.onAccent : (hover ? Theme.text : tint))
        .frame(width: size, height: size)
        .background(Circle().fill(filled ? Theme.accent : (hover ? Theme.surface3 : Theme.surface2)))
        .brightness(filled && hover ? 0.06 : 0)
        // Trefferfläche mindestens 28 pt, damit kleine Knöpfe gut zu treffen sind.
        .frame(width: max(size, 28), height: max(size, 28))
        .contentShape(Circle())
        .scaleEffect(configuration.isPressed && !reduce ? 0.97 : 1)
        .opacity(enabled ? 1 : 0.4)
        .calm(value: configuration.isPressed)
        .calm(value: hover)
        .onHover { hover = $0 }
    }
  }
}

/// Kleine Tastenkapsel ("N", "Y") in Knöpfen: 600 10, Haarlinie, Radius 4.
struct KeyCap: View {
  let key: String
  var dark = false
  var body: some View {
    Text(key)
      .font(.system(size: 10, weight: .semibold))
      .foregroundStyle(dark ? Theme.onAccent.opacity(0.6) : Theme.tertiary)
      .frame(minWidth: 16, minHeight: 16)
      .overlay(
        RoundedRectangle(cornerRadius: 4)
          .strokeBorder(dark ? Theme.onAccent.opacity(0.3) : Theme.hairline, lineWidth: 1)
      )
  }
}

// MARK: - Karte, Überschrift, Chips

/// Keine Karte mehr: Abstand nach oben und eine Haarlinie als Trennung. `tint`/`padding` bleiben für die Aufrufer.
struct CardModifier: ViewModifier {
  var tint: Color? = nil
  var padding: CGFloat = 12

  func body(content: Content) -> some View {
    content
      .padding(.top, 14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
  }
}

extension View {
  /// Erhöhte Fläche (Abschnitt) auf der Inhaltskarte.
  func tabyCard(tint: Color? = nil, padding: CGFloat = 12) -> some View {
    modifier(CardModifier(tint: tint, padding: padding))
  }

  /// Wurzel eines Reiters: Inhalt direkt auf dem Schwarz der Insel (die Kachel malt nur die geteilte Ansicht).
  func tabyPage() -> some View { modifier(TabyPageModifier()) }
}

/// Breite der Seite: 470 (`TabLayout.contentWidth`), die Hülle setzt 680 für eine einzelne Fläche.
private struct TabyPageWidthKey: EnvironmentKey { static let defaultValue: CGFloat = TabLayout.contentWidth }
extension EnvironmentValues {
  var tabyPageWidth: CGFloat {
    get { self[TabyPageWidthKey.self] }
    set { self[TabyPageWidthKey.self] = newValue }
  }
}

private struct TabyPageModifier: ViewModifier {
  @Environment(\.tabyPageWidth) private var width
  func body(content: Content) -> some View {
    content
      .padding(Theme.pad)
      .frame(width: width, alignment: .topLeading)
      .environment(\.colorScheme, Theme.palette.dark ? .dark : .light)
  }
}

/// Abschnittskopf "cap": 600 11 GROSS, Laufweite +0,5, t3. Symbol und Tönung bleiben nur für die Aufrufer.
struct SectionHeader: View {
  let symbol: String
  let title: String
  var count: Int? = nil
  var tint: Color = Theme.secondary
  /// Erklärung hinter dem ⓘ neben der Überschrift (statt einer losen Hinweiszeile darunter).
  var info: String? = nil

  var body: some View {
    HStack(spacing: 6) {
      Text(title)
        .font(.system(size: 11, weight: .semibold))
        .textCase(.uppercase)
        .kerning(0.5)
      if let count {
        Text("\(count)").font(.system(size: 11)).monospacedDigit().opacity(0.7)
          .contentTransition(.numericText())
          .calm(Theme.spring, value: count)
      }
      if let info { InfoTip(text: info) }
      Spacer(minLength: 0)
    }
    .foregroundStyle(Theme.tertiary)
    .frame(minHeight: 16)
    .accessibilityAddTraits(.isHeader)
  }
}

/// Abschnitt mit Einklapp-Pfeil in der Überschrift (für lange Listen). `collapsed`
/// gehört dem Aufrufer, damit er den Zustand merken kann. `trailing` z. B. ein Knopf.
struct CollapsibleSection<Trailing: View, Content: View>: View {
  let symbol: String
  let title: String
  var count: Int? = nil
  @Binding var collapsed: Bool
  @ViewBuilder var trailing: () -> Trailing
  @ViewBuilder var content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Button { withAnimation(Theme.spring) { collapsed.toggle() } } label: {
          HStack(spacing: 6) {
            Image(systemName: collapsed ? "chevron.right" : "chevron.down")
              .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiary)
              .frame(width: 12)
            SectionHeader(symbol: symbol, title: title, count: count)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(collapsed ? "eingeklappt" : "ausgeklappt")
        trailing()
      }
      if !collapsed { content() }
    }
  }
}

extension CollapsibleSection where Trailing == EmptyView {
  init(symbol: String, title: String, count: Int? = nil, collapsed: Binding<Bool>,
       @ViewBuilder content: @escaping () -> Content) {
    self.init(symbol: symbol, title: title, count: count, collapsed: collapsed,
              trailing: { EmptyView() }, content: content)
  }
}

/// Kleine Kennzeichnung: nur Text (und optional ein Symbol) in der Tönung, ohne Kapsel.
struct Chip: View {
  let text: String
  var symbol: String? = nil
  var tint: Color = Theme.secondary

  var body: some View {
    HStack(spacing: 3) {
      if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .semibold)) }
      Text(text).font(.system(size: 11)).lineLimit(1)
    }
    .foregroundStyle(tint)
  }
}

/// Auswählbarer Textknopf (Filter, Schnellwahl): aktiv Akzent 600, sonst t2. Kein Chip.
struct ChoiceChip: View {
  let text: String
  var symbol: String? = nil
  let selected: Bool
  let action: () -> Void

  var body: some View {
    RuhigTab(text: text, symbol: symbol, selected: selected, action: action)
  }
}

struct PressScaleStyle: ButtonStyle {
  var scale: CGFloat = 0.97
  @Environment(\.accessibilityReduceMotion) private var reduce
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduce ? scale : 1)
      .calm(value: configuration.isPressed)
  }
}

/// 6-pt-Punkt, ohne Glow.
struct StatusDot: View {
  let color: Color
  var size: CGFloat = 6
  var body: some View {
    Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
  }
}

/// Hinweis-/Warnzeile: 6-pt-Punkt und Text, ohne Fläche und Rahmen. `symbol` bleibt nur für die Aufrufer.
struct Banner: View {
  let symbol: String
  let text: String
  var tint: Color = Theme.warn

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Circle().fill(tint).frame(width: 6, height: 6).padding(.top, 5).accessibilityHidden(true)
      Text(text).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding(.vertical, 4)
  }
}

/// Leerer Zustand: ein ruhiger Satz in t2, optional t3-Zeile. Das Symbol bleibt nur für die Aufrufer.
struct EmptyState: View {
  let symbol: String
  let title: String
  var subtitle: String? = nil

  var body: some View {
    VStack(spacing: 4) {
      Text(title).font(.system(size: 13)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
      if let subtitle {
        Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.tertiary).multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 18)
  }
}

// MARK: - Eingabe

/// Kleine Lumi-Kugel (flach, blau, zwei weiße Striche) als Marke in Eingabefeldern; die große Figur ist `TabyMascot`.
struct LumiOrb: View {
  var size: CGFloat = 18

  var body: some View {
    let rgb = MascotSkin.bodyRGB(.idle)
    let top = MascotSkin.color(MascotSkin.mix(rgb, (0, 0, 0), 0.06))
    let bottom = MascotSkin.color(MascotSkin.mix(rgb, (1, 1, 1), 0.26))
    Circle()
      .fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
      .frame(width: size, height: size)
      .overlay {
        HStack(spacing: size * 0.2) {
          Capsule().fill(MascotSkin.eye).frame(width: size * 0.1, height: size * 0.28)
          Capsule().fill(MascotSkin.eye).frame(width: size * 0.1, height: size * 0.28)
        }
        .offset(x: size * 0.08, y: -size * 0.1)
      }
      .accessibilityHidden(true)
  }
}

/// Eingabefeld "field" (40 hoch, s2, Radius 12, 2-pt-Akzentring bei Fokus) mit eigenem Platzhalter (bleibt auch
/// in Snapshots sichtbar). Mit `orb` die Chat-Pille (54 hoch, rund, halbtransparent). Enter: `.onSubmit` am Aufrufer (wirkt auf das Feld).
struct InputCapsule<Trailing: View>: View {
  let placeholder: String
  @Binding var text: String
  var secure = false
  var mono = false
  /// Jede Änderung setzt den Fokus ins Feld (z. B. nach einem Beispiel-Tipp), ohne abzuschicken.
  var focusTick = 0
  /// Wächst mit dem Text bis zu 6 Zeilen (Chat); Return sendet weiter, Option+Return macht eine neue Zeile.
  var grows = false
  /// Kleine Lumi-Kugel links im Feld (Chat), wie in der Referenz.
  var orb = false
  @ViewBuilder var trailing: () -> Trailing
  @FocusState private var focused: Bool
  @Environment(\.tabySnapshot) private var snapshot

  /// Feld "field": 40 hoch, Radius 12. Mit `orb` (Chat) die Pille: 54 hoch, rund.
  private var fieldShape: some InsettableShape {
    RoundedRectangle(cornerRadius: orb ? 27 : 12, style: .continuous)
  }

  var body: some View {
    HStack(alignment: grows ? .bottom : .center, spacing: 6) {
      if orb { LumiOrb(size: 18).padding(.trailing, 2).padding(.bottom, grows ? 7 : 0) }
      ZStack(alignment: .leading) {
        if text.isEmpty {
          Text(placeholder).foregroundStyle(Theme.tertiary).lineLimit(1).allowsHitTesting(false)
        }
        Group {
          if snapshot {
            Text(secure ? String(repeating: "•", count: text.count) : text).lineLimit(grows ? 6 : 1)
              .frame(maxWidth: .infinity, alignment: .leading)
          } else if secure {
            SecureField("", text: $text)
          } else if grows {
            TextField("", text: $text, axis: .vertical).lineLimit(1...6)
          } else {
            TextField("", text: $text)
          }
        }
        .textFieldStyle(.plain)
        .focused($focused)
      }
      .font(.system(size: 13, design: mono ? .monospaced : .default))
      .foregroundStyle(Theme.text)
      trailing()
    }
    .padding(.leading, orb ? 12 : 14)
    .padding(.trailing, orb ? 12 : 8)
    .frame(minHeight: orb ? 54 : 40)
    .padding(.vertical, grows ? 3 : 0)
    .background(fieldShape.fill(orb ? Theme.pillFill : Theme.surface2))
    .overlay(fieldShape.strokeBorder(orb ? Theme.hairline : Theme.accent, lineWidth: orb ? 1 : 2).opacity(orb || focused ? 1 : 0))
    .shadow(color: .black.opacity(orb ? 0.28 : 0), radius: 12, y: 8)
    .calm(value: focused)
    .calm(value: grows ? text.filter { $0 == "\n" }.count : 0)
    .onChange(of: focusTick) { _, _ in focused = true }
  }
}

extension InputCapsule where Trailing == EmptyView {
  init(placeholder: String, text: Binding<String>, secure: Bool = false, mono: Bool = false) {
    self.init(placeholder: placeholder, text: text, secure: secure, mono: mono) { EmptyView() }
  }
}

/// Mehrzeiliges Feld (Notizen, eigene Anweisungen).
struct TextArea: View {
  let placeholder: String
  @Binding var text: String
  var minHeight: CGFloat = 60
  @FocusState private var focused: Bool
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    ZStack(alignment: .topLeading) {
      if text.isEmpty {
        Text(placeholder).foregroundStyle(Theme.tertiary).padding(.top, 1).padding(.leading, 5)
          .allowsHitTesting(false)
      }
      if snapshot {
        Text(text).foregroundStyle(Theme.text).padding(.leading, 5).padding(.top, 1)
          .frame(maxWidth: .infinity, alignment: .topLeading)
      } else {
        TextEditor(text: $text)
          .scrollContentBackground(.hidden)
          .focused($focused)
          .foregroundStyle(Theme.text)
      }
    }
    .font(.system(size: 13))
    .padding(8)
    .frame(minHeight: minHeight, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
      .strokeBorder(Theme.accent, lineWidth: 2).opacity(focused ? 1 : 0))
    .calm(value: focused)
  }
}

/// Eigener Schalter (rendert auch in Snapshots, anders als der AppKit-Toggle).
/// Kleines ⓘ: der Text erscheint beim Darüberfahren (Hilfe-Blase) und beim Anklicken (Fenster, auch für Tastatur und Trackpad).
/// Ersetzt lose graue Hinweiszeilen, damit die Einstellungen aufgeräumt bleiben.
struct InfoTip: View {
  let text: String
  @State private var open = false

  var body: some View {
    Button { open.toggle() } label: {
      Image(systemName: "info.circle").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        .frame(width: 18, height: 18).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(text)
    .accessibilityLabel("Info")
    .accessibilityHint(text)
    .popover(isPresented: $open, arrowEdge: .bottom) {
      Text(text).font(.system(size: 12)).foregroundStyle(Theme.text)
        .frame(width: 260, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(12)
    }
  }
}

extension View {
  /// Hängt ein ⓘ mit Erklärung rechts neben die Ansicht (z. B. einen Knopf).
  func withInfo(_ text: String) -> some View {
    HStack(spacing: 6) { self; InfoTip(text: text) }
  }
}

/// Beschriftung mit ⓘ dahinter, wie die Zeilentitel in den Einstellungen.
struct InfoLabel: View {
  let title: String
  let info: String
  var body: some View {
    HStack(spacing: 4) {
      Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
      InfoTip(text: info)
    }
  }
}

private struct TitleWidthKey: PreferenceKey {
  static let defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct PillToggle: View {
  let title: String
  @Binding var isOn: Bool
  /// Erklärung hinter dem ⓘ direkt nach dem Titel (statt einer losen Hinweiszeile darunter).
  var info: String? = nil
  @State private var titleWidth: CGFloat = 0

  var body: some View {
    Button {
      withAnimation(Theme.spring) { isOn.toggle() }
    } label: {
      HStack {
        Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
          .background(GeometryReader { g in Color.clear.preference(key: TitleWidthKey.self, value: g.size.width) })
        Spacer()
        ZStack(alignment: isOn ? .trailing : .leading) {
          Capsule().fill(isOn ? Theme.accent : Theme.surface3).frame(width: 34, height: 20)
          Circle().fill(.white).frame(width: 16, height: 16).padding(2)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onPreferenceChange(TitleWidthKey.self) { titleWidth = $0 }
    .overlay(alignment: .leading) {
      if let info { InfoTip(text: info).padding(.leading, titleWidth + 4) }
    }
    .accessibilityValue(isOn ? "an" : "aus")
  }
}

/// Zahl mit − / + (Erinnerungsvorlauf).
struct NumberStepper: View {
  @Binding var value: Int
  var step = 5
  var range: ClosedRange<Int> = 0...240
  var unit = ""

  var body: some View {
    HStack(spacing: 2) {
      Button { withAnimation(Theme.snappy) { value = max(range.lowerBound, value - step) } } label: {
        Image(systemName: "minus")
      }
      .buttonStyle(RoundIconButtonStyle(size: 24))
      .accessibilityLabel("Weniger")
      Text(value == 0 ? "aus" : "\(value)\(unit)")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.text)
        .contentTransition(.numericText(value: Double(value)))
        .frame(minWidth: 52)
      Button { withAnimation(Theme.snappy) { value = min(range.upperBound, value + step) } } label: {
        Image(systemName: "plus")
      }
      .buttonStyle(RoundIconButtonStyle(size: 24))
      .accessibilityLabel("Mehr")
    }
    .padding(2)
    .background(Capsule().fill(Theme.capsule))
  }
}

// MARK: - Häkchen

/// Runde, federnde Checkbox.
struct CheckCircle: View {
  let checked: Bool
  var tint: Color = Theme.accent
  var size: CGFloat = 20
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      ZStack {
        Circle()
          .strokeBorder(checked ? tint : (hover ? Theme.accent : Theme.ringIdle), lineWidth: 1.5)
        Circle()
          .fill(tint)
          .scaleEffect(checked ? 1 : 0.001)
        Image(systemName: "checkmark")
          .font(.system(size: size * 0.5, weight: .semibold))
          .foregroundStyle(Theme.onAccent)
          .scaleEffect(checked ? 1 : 0.2)
          .opacity(checked ? 1 : 0)
      }
      .frame(width: size, height: size)
      .contentShape(Circle())
    }
    .buttonStyle(PressScaleStyle(scale: 0.9))
    .onHover { hover = $0 }
    .animation(Theme.pop, value: checked)
    .animation(Theme.snappy, value: hover)
    .accessibilityLabel(checked ? "Erledigt" : "Abhaken")
  }
}

// MARK: - Tipp-Punkte

/// Drei hüpfende Punkte ("denkt…").
struct TypingDots: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    // 15 Bilder/s reichen für drei Punkte; ohne Grenze zeichnet ProMotion 120-mal pro Sekunde.
    // Ohne Bewegung (Bedienungshilfe, Stromsparmodus) stehen die Punkte still.
    let still = reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
    TimelineView(.animation(minimumInterval: 1.0 / 15, paused: still)) { tl in
      let t = still ? 0 : tl.date.timeIntervalSinceReferenceDate
      HStack(spacing: 4) {
        ForEach(0..<3, id: \.self) { i in
          let phase = sin(t * 6 - Double(i) * 0.8)
          Circle()
            .fill(Theme.tertiary.opacity(0.5 + 0.5 * max(0, phase)))
            .frame(width: 5, height: 5)
            .offset(y: -2 * max(0, phase))
        }
      }
    }
    .padding(.vertical, 9)
    .accessibilityLabel("denkt")
  }
}

// MARK: - Natürliche Höhe mit Scroll-Grenze

/// Nimmt die natürliche Höhe des Inhalts an, höchstens `maxHeight`; darüber
/// scrollt der Inhalt (so wächst die Insel mit, Eingaben bleiben sichtbar).
struct CappedHeight: Layout {
  let maxHeight: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let first = subviews.first else { return .zero }
    let ideal = first.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
    return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, maxHeight))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                          proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
  }
}

/// Scrollbereich, der höchstens `maxHeight` hoch wird.
struct CappedScroll<Content: View>: View {
  let maxHeight: CGFloat
  @ViewBuilder var content: () -> Content
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.tabyContentCap) private var contentCap
  @Environment(\.tabyFillHeight) private var fillHeight

  /// Ausgeklappt wächst die Grenze um den Zuwachs der Inhaltshöhe.
  static func limit(_ maxHeight: CGFloat, contentCap: CGFloat) -> CGFloat {
    maxHeight + max(0, contentCap - TabLayout.maxContentHeight)
  }

  @ViewBuilder var body: some View {
    if fillHeight {
      // Eigenes Fenster: die Liste nimmt den ganzen Platz, ohne Deckel.
      Group {
        if snapshot {
          content().frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
          ScrollView(.vertical, showsIndicators: true) {
            content().frame(maxWidth: .infinity, alignment: .topLeading)
          }
          .scrollBounceBehavior(.basedOnSize)
          .frame(maxHeight: .infinity)
        }
      }
    } else {
      insetScroll
    }
  }

  private var insetScroll: some View {
    CappedHeight(maxHeight: Self.limit(maxHeight, contentCap: contentCap)) {
      if snapshot {
        content().frame(maxWidth: .infinity, alignment: .topLeading)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxHeight: .infinity, alignment: .top)
      } else {
        ScrollView(.vertical, showsIndicators: false) {
          content().frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
      }
    }
    .clipShape(Rectangle())
  }
}

/// Hover-Zustand für Zeilen (Papierkorb einblenden usw.).
struct HoverRow<Content: View>: View {
  @ViewBuilder var content: (Bool) -> Content
  @State private var hover = false

  var body: some View {
    content(hover)
      .padding(.horizontal, 8)
      .padding(.vertical, 6)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.surface2 : .clear))
      .contentShape(Rectangle())
      .onHover { h in withAnimation(Theme.snappy) { hover = h } }
  }
}

/// Kompakter Datums-/Zeitwähler; im Snapshot als Kapsel mit Text.
struct CompactDatePicker: View {
  @Binding var date: Date
  var time = false
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    if snapshot {
      Text(time ? LocalTime.formatTime(date) : GermanDate.short(LocalTime.formatDate(date)))
        .font(.system(size: 12))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(Theme.capsule))
    } else {
      DatePicker("", selection: $date, displayedComponents: time ? .hourAndMinute : .date)
        .labelsHidden()
        .datePickerStyle(.field)
        .frame(width: time ? 56 : 92)
    }
  }
}

/// Freie Uhrzeit "HH:mm": tippen (18:30, 1830, 9) oder mit −/+ in 15-Minuten-Schritten.
struct TimeOfDayField: View {
  @Binding var time: String
  @State private var text = ""
  @FocusState private var focused: Bool
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    // Vorschauen zeigen nur den Wert: das native Eingabefeld rendert dort mit einem Verbotssymbol.
    if snapshot {
      Text(time.isEmpty ? "HH:mm" : time)
        .font(.system(size: 13, weight: .semibold).monospacedDigit())
        .foregroundStyle(Theme.text)
        .frame(width: 88)
        .padding(.horizontal, 4).padding(.vertical, 3)
        .background(Capsule().fill(Theme.surface2))
    } else {
      liveField
    }
  }

  private var liveField: some View {
    HStack(spacing: 2) {
      stepButton("minus", label: "15 Minuten früher") { time = SettingsLogic.shiftTime(time, by: -15) }
      TextField("HH:mm", text: $text)
        .textFieldStyle(.plain)
        .font(.system(size: 13, weight: .semibold).monospacedDigit())
        .multilineTextAlignment(.center)
        .frame(width: 52)
        .focused($focused)
        .onSubmit(commit)
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
      stepButton("plus", label: "15 Minuten später") { time = SettingsLogic.shiftTime(time, by: 15) }
    }
    .padding(.horizontal, 4).padding(.vertical, 3)
    .background(Capsule().fill(Theme.surface2))
    .onAppear { text = time }
    .onChange(of: time) { _, t in text = t }
    .accessibilityLabel("Uhrzeit \(time)")
  }

  private func commit() {
    if let t = SettingsLogic.normalizeTime(text) { time = t; text = t } else { text = time }
  }

  private func stepButton(_ symbol: String, label: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 10, weight: .semibold))
        .frame(width: 22, height: 22)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(Theme.secondary)
  }
}
