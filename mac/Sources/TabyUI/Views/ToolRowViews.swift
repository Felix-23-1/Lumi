// Werkzeugzeile und eingereihte Nachricht im Chat. Nur Bausteine aus „Ruhig (Flow)“: leise Zeile (t3, 12 pt)
// wie „Geprüft im Code …“, Symbol vorne, Textknöpfe (RuhigLinkStyle), Haarlinie links beim Aufklappen.
import SwiftUI
import TabyCore

/// Drei kleine Punkte für „läuft“ (stehen still in Snapshots und bei reduzierter Bewegung).
private struct RowDots: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let still = reduceMotion || snapshot || ProcessInfo.processInfo.isLowPowerModeEnabled
    TimelineView(.animation(minimumInterval: 1.0 / 10, paused: still)) { tl in
      let t = still ? 0 : tl.date.timeIntervalSinceReferenceDate
      HStack(spacing: 3) {
        ForEach(0..<3, id: \.self) { i in
          Circle().fill(Theme.tertiary.opacity(still ? 0.6 : 0.25 + 0.75 * max(0, sin(t * 5 - Double(i) * 0.8))))
            .frame(width: 3, height: 3)
        }
      }
    }
    .accessibilityLabel("läuft")
  }
}

struct ToolRowView: View {
  let row: ToolRow
  var onUndo: () -> Void = {}
  var onRetry: () -> Void = {}
  var onCancel: () -> Void = {}
  @State private var open = false

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        icon.frame(width: 18)
        line
          .font(.system(size: 12))
          .lineLimit(1)
          .strikethrough(row.undone)
        if row.undone { Text("zurückgenommen").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
        if row.phase != .running, !row.detail.isEmpty {
          Button { withAnimation(Theme.snappy) { open.toggle() } } label: {
            Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .semibold))
              .foregroundStyle(Theme.tertiary).frame(width: 16, height: 16)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(open ? "Einklappen" : "Details")
        }
        if row.undoAvailable {
          Button("Rückgängig", action: onUndo).buttonStyle(RuhigLinkStyle())
        }
        if row.phase == .failed, row.retry {
          Button("Nochmal", action: onRetry).buttonStyle(RuhigLinkStyle())
        }
        if row.phase == .running {
          Button("Abbrechen", action: onCancel).buttonStyle(RuhigLinkStyle(muted: true))
        }
        Spacer(minLength: 0)
      }
      .frame(minHeight: 22)
      if open, !row.detail.isEmpty {
        VStack(alignment: .leading, spacing: 1) {
          ForEach(row.detail, id: \.self) { Text($0).lineLimit(1) }
        }
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        .padding(.leading, 12)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 2) }
        .padding(.leading, 24).padding(.vertical, 2)
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// Fester Teil in t3, der Titel dazu in t2; Fehlschlag in der Warnfarbe.
  private var line: Text {
    let color: Color = row.isError ? Theme.warn : Theme.tertiary
    var t = Text(row.title).foregroundColor(color)
    if let s = row.subject, !s.isEmpty {
      t = t + Text(": ").foregroundColor(color) + Text(s).foregroundColor(row.isError ? Theme.warn : Theme.secondary)
    }
    if let n = row.note, !n.isEmpty { t = t + Text(" · " + n).foregroundColor(Theme.tertiary) }
    return t
  }

  @ViewBuilder private var icon: some View {
    switch row.phase {
    case .running: RowDots()
    case .waiting: RuhigDot(kind: .warn)
    case .done:
      Image(systemName: "checkmark.circle").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
    case .failed:
      Image(systemName: "xmark.circle").font(.system(size: 11))
        .foregroundStyle(row.isError ? Theme.warn : Theme.tertiary)
    }
  }
}

/// Eingereihte Nachricht: blasse Blase, darunter „Wartet auf Lumi · Zurückziehen“.
struct QueuedMessageView: View {
  let text: String
  let pageWidth: CGFloat
  var onWithdraw: () -> Void

  var body: some View {
    VStack(alignment: .trailing, spacing: 2) {
      HStack {
        Spacer(minLength: 0)
        Text(text)
          .font(.system(size: 13)).foregroundStyle(Theme.text)
          .padding(.horizontal, 14).padding(.vertical, 8)
          .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface2))
          .opacity(0.55)
          .frame(maxWidth: pageWidth * 0.7, alignment: .trailing)
      }
      HStack(spacing: 2) {
        Text("Wartet auf Lumi ·").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        Button("Zurückziehen", action: onWithdraw).buttonStyle(RuhigLinkStyle())
      }
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
    .accessibilityElement(children: .contain)
  }
}
