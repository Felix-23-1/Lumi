// Liste + Detail des ruhigen Designs (Mockup 5, MOCKUP-SPEC §5): links 280 pt Liste, Abstand 32,
// rechts das Detail (Liste per Knopf im Zwischenraum einklappbar). Genutzt von Notizen, Mail und Nachrichten.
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
  /// Breit: Liste eingeklappt (nur das Detail).
  @State private var listHidden = false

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
        HStack(alignment: .top, spacing: 0) {
          if !listHidden {
            list().frame(width: ListDetailLayout.listWidth).frame(maxHeight: .infinity, alignment: .top)
              .transition(.move(edge: .leading).combined(with: .opacity))
          }
          // Im Zwischenraum: Liste ein-/ausklappen, damit das Detail die ganze Breite bekommt.
          Button { withAnimation(Theme.spring) { listHidden.toggle() } } label: {
            Image(systemName: "sidebar.left")
          }
          .buttonStyle(RoundIconButtonStyle(size: 24))
          .frame(width: ListDetailLayout.gap)
          .help(listHidden ? "Liste einblenden" : "Liste ausblenden")
          .accessibilityLabel(listHidden ? "\(backTitle) einblenden" : "\(backTitle) ausblenden")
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
            if unread { Circle().fill(Theme.accent).frame(width: 6, height: 6) }
            Text(title)
              .font(.system(size: 13, weight: unread ? .semibold : .regular))
              .foregroundStyle(Theme.text)
              .lineLimit(1)
          }
          Spacer(minLength: 4)
          if flagged { Image(systemName: "flag.fill").font(.system(size: 9)).foregroundStyle(Theme.accent) }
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
    .onHover { h in withAnimation(Theme.snappy) { hover = h } }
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
