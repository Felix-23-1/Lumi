// Liste + Detail des ruhigen Designs (Mockup 5, MOCKUP-SPEC §5): links 280 pt Liste, Abstand 32,
// rechts das Detail. Genutzt von Notizen, Mail und Nachrichten.
// Schmal (geteilte Ansicht, 470): nur die Liste; das Detail öffnet an gleicher Stelle mit Zurück-Pfeil.
import SwiftUI
import TabyCore

enum ListDetailLayout {
  static let listWidth: CGFloat = 280
  static let gap: CGFloat = 32
  /// Unter dieser Seitenbreite gibt es nur eine Spalte (Liste oder Detail).
  static let narrowBelow: CGFloat = 600

  static func isNarrow(_ pageWidth: CGFloat) -> Bool { pageWidth < narrowBelow }

  /// Gewählte Zeile: ausdrücklich gewählte, sonst (breit) die erste sichtbare; schmal gibt es keine Vorauswahl.
  static func effective(selected: String?, ids: [String], narrow: Bool) -> String? {
    if let s = selected, ids.contains(s) { return s }
    return narrow ? nil : ids.first
  }
}

/// Zwei Spalten (breit) oder eine (schmal). `selection` = Kennung des angezeigten Eintrags (nil = Liste).
struct ListDetail<ListContent: View, DetailContent: View>: View {
  let selection: String?
  var backTitle = "Zurück"
  let onBack: () -> Void
  @ViewBuilder var list: () -> ListContent
  @ViewBuilder var detail: () -> DetailContent
  @Environment(\.tabyPageWidth) private var pageWidth
  @Environment(\.tabyContentCap) private var cap
  @Environment(\.tabyDetached) private var detached
  @Environment(\.tabyFillHeight) private var fillHeight

  private var narrow: Bool { !detached && ListDetailLayout.isNarrow(pageWidth) }
  private var fills: Bool { detached || fillHeight }
  /// Höhe unterhalb der Kopfzeile: Deckel der Insel abzüglich Seitenrand.
  private var height: CGFloat { max(240, cap - 2 * Theme.pad) }

  var body: some View {
    Group {
      if narrow {
        if selection != nil {
          VStack(alignment: .leading, spacing: 8) {
            Button(action: onBack) {
              HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                Text(backTitle).font(.system(size: 12, weight: .semibold))
              }
              .foregroundStyle(Theme.secondary)
              .frame(height: 24)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zurück zur Liste")
            detail().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          }
        } else {
          list().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
      } else {
        HStack(alignment: .top, spacing: ListDetailLayout.gap) {
          list().frame(width: ListDetailLayout.listWidth).frame(maxHeight: .infinity, alignment: .top)
          detail().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .frame(height: fills ? nil : height, alignment: .top)
    .frame(maxHeight: fills ? .infinity : nil, alignment: .top)
  }
}

/// Scrollt in der App; in Snapshots (Renderer) zeichnet es den Inhalt oben ausgerichtet und beschnitten.
struct ListScroll<Content: View>: View {
  @ViewBuilder var content: () -> Content
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    if snapshot {
      content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
    } else {
      ScrollView(.vertical, showsIndicators: false) {
        content().frame(maxWidth: .infinity, alignment: .topLeading)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
  }
}

/// Listenzeile `li`: Titel (600 wenn ungelesen, sonst 400) mit Akzentpunkt, Zeit rechts 11 pt, Vorschau 12 pt.
struct ListRow: View {
  let title: String
  let time: String
  let preview: String
  var unread = false
  var selected = false
  var flagged = false
  var accessibilityValue: String? = nil
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 1) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          HStack(spacing: 7) {
            if unread { Circle().fill(Theme.blue).frame(width: 6, height: 6) }
            Text(title)
              .font(.system(size: 13, weight: unread ? .semibold : .regular))
              .foregroundStyle(Theme.text)
              .lineLimit(1)
          }
          Spacer(minLength: 4)
          if flagged { Image(systemName: "flag.fill").font(.system(size: 9)).foregroundStyle(Theme.amber) }
          Text(time).font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
        }
        Text(preview.isEmpty ? " " : preview)
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(selected || hover ? Theme.surface2 : .clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { h in withAnimation(.easeOut(duration: 0.18)) { hover = h } }
    .accessibilityValue(accessibilityValue ?? (unread ? "ungelesen" : "gelesen"))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// Detail wechselt in 180 ms mit 6 pt Hochgleiten (in Snapshots sofort sichtbar). `.id(selection)` setzt es neu.
private struct DetailRise: ViewModifier {
  @State private var shown = false
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.accessibilityReduceMotion) private var reduce

  func body(content: Content) -> some View {
    let on = shown || snapshot
    content
      .opacity(on ? 1 : 0)
      .offset(y: on || reduce ? 0 : 6)
      .onAppear { withAnimation(.easeOut(duration: reduce ? 0.01 : 0.18)) { shown = true } }
  }
}

extension View {
  /// Blendet das Detail beim Wechsel der Auswahl ein; `key` ist die Kennung des Eintrags.
  func detailRise(key: String) -> some View { modifier(DetailRise()).id(key) }
}

/// Titel (600 17) und Meta (12, t3) eines Details.
struct DetailHeading: View {
  let title: String
  var meta: String? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      if let meta { Text(meta).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1) }
    }
  }
}

/// Absätze in t2, höchstens 440 breit.
struct DetailParagraphs: View {
  let text: String

  var body: some View {
    let paragraphs = text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    VStack(alignment: .leading, spacing: 10) {
      ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, p in
        Text(p).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true)
          .textSelection(.enabled)
      }
    }
    .frame(maxWidth: 440, alignment: .leading)
  }
}

enum DetailButtonKind { case primary, secondary, link, danger }

/// Knöpfe des Details: 28 hoch, Pille, 600 12. Primär Akzent, sekundär s2, Link ohne Fläche.
struct DetailButtonStyle: ButtonStyle {
  var kind: DetailButtonKind = .secondary
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    StyleBody(configuration: configuration, kind: kind, enabled: enabled)
  }

  private struct StyleBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: DetailButtonKind
    let enabled: Bool
    @State private var hover = false

    var body: some View {
      configuration.label
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(foreground)
        .padding(.horizontal, kind == .link || kind == .danger ? 10 : 14)
        .frame(height: 28)
        .background(Capsule().fill(fill))
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .opacity(enabled ? 1 : 0.45)
        .contentShape(Capsule())
        .onHover { h in withAnimation(.easeOut(duration: 0.18)) { hover = h } }
        .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private var foreground: Color {
      switch kind {
      case .primary: Color(red: 0.05, green: 0.06, blue: 0.09)
      case .secondary: Theme.text
      case .link: Theme.blue
      case .danger: Theme.red
      }
    }

    private var fill: Color {
      switch kind {
      case .primary: hover ? Theme.blue.opacity(0.88) : Theme.blue
      case .secondary: hover ? Theme.surface3 : Theme.surface2
      case .link, .danger: hover ? Theme.surface2 : .clear
      }
    }
  }
}

/// Ruhiger Umschalter: Pille s2, Segmente 24 hoch, aktiv s3 und 600.
struct QuietSegment<ID: Hashable>: View {
  let items: [(id: ID, title: String)]
  @Binding var selection: ID

  var body: some View {
    HStack(spacing: 2) {
      ForEach(items, id: \.id) { item in
        let on = item.id == selection
        Button { withAnimation(.easeOut(duration: 0.18)) { selection = item.id } } label: {
          Text(item.title)
            .font(.system(size: 12, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Theme.text : Theme.secondary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(on ? Theme.surface3 : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
      }
    }
    .padding(2)
    .background(Capsule().fill(Theme.surface2))
    .fixedSize()
  }
}

/// Textknopf `link` für den Kennzeichen-Filter: aktiv Akzent und 600, sonst t3; kein Chip, kein Rahmen.
struct QuietPill: View {
  let text: String
  let selected: Bool
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      Text(text)
        .font(.system(size: 12, weight: selected ? .semibold : .regular))
        .foregroundStyle(selected ? Theme.blue : Theme.tertiary)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Theme.surface2 : .clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .fixedSize()
    .onHover { h in withAnimation(.easeOut(duration: 0.18)) { hover = h } }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// Eingabefeld `field`: 40 hoch, Radius 12, s2, Symbol, Text, Fokus mit 2 pt Akzentring.
struct QuietField<Trailing: View>: View {
  let symbol: String
  let placeholder: String
  @Binding var text: String
  var onSubmit: () -> Void = {}
  @ViewBuilder var trailing: () -> Trailing
  @FocusState private var focused: Bool
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Theme.tertiary).frame(width: 16)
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
      Text("⏎").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiary)
        .padding(.horizontal, 7).frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.surface3))
        .accessibilityHidden(true)
    }
    .padding(.leading, 14).padding(.trailing, 8)
    .frame(height: 40)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
      .strokeBorder(Theme.blue.opacity(focused ? 0.9 : 0), lineWidth: 2))
    .animation(.easeOut(duration: 0.18), value: focused)
  }
}

extension QuietField where Trailing == EmptyView {
  init(symbol: String, placeholder: String, text: Binding<String>, onSubmit: @escaping () -> Void = {}) {
    self.init(symbol: symbol, placeholder: placeholder, text: text, onSubmit: onSubmit) { EmptyView() }
  }
}

/// Kleiner runder Symbolknopf ohne Fläche (Hover s2) für Aktionen im Detail und im Feld.
struct QuietIconButton: View {
  let symbol: String
  let label: String
  var size: CGFloat = 28
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary)
        .frame(width: size, height: size)
        .background(Circle().fill(hover ? Theme.surface3 : .clear))
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .onHover { h in withAnimation(.easeOut(duration: 0.18)) { hover = h } }
    .help(label)
    .accessibilityLabel(label)
  }
}
