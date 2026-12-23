// Auswahlliste beim „/“ (Plan S2): kleine Palette über dem Eingabefeld (s3, Radius 14, Haarlinie wie ⌘K).
// Gezeichnet wird, was SlashMenuLogic liefert; die Tasten (↑ ↓ ⏎ Tab Esc) fängt ChatView am Eingabefeld.
import SwiftUI
import TabyCore

struct SlashMenuView: View {
  let menu: SlashMenuLogic.Menu
  var onPick: (SlashMenuLogic.Entry) -> Void = { _ in }
  var onHover: (Int) -> Void = { _ in }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if menu.noHit { noHit } else { list }
      footer
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface3))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    .shadow(color: .black.opacity(0.55), radius: 32, y: 24)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Befehle")
  }

  private var list: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(menu.groups) { g in
        RuhigCap(text: g.title).padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 2)
        ForEach(g.entries) { e in
          row(e, menu.entries.firstIndex(where: { $0.id == e.id }) ?? 0)
        }
      }
    }
    .padding(.horizontal, 6).padding(.bottom, 6)
  }

  private func row(_ e: SlashMenuLogic.Entry, _ i: Int) -> some View {
    let on = i == menu.selected
    return Button { onPick(e) } label: {
      HStack(spacing: 10) {
        if e.kind == .hermes { HermesMark(size: 16).opacity(e.disabled ? 0.6 : 1).frame(width: 16) }
        else { Image(systemName: e.symbol).font(.system(size: 13)).frame(width: 16)
          .foregroundStyle(e.disabled ? Theme.tertiary : Theme.secondary) }
        if let label = e.label {
          Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1).fixedSize()
        } else {
          commandText(e).frame(width: 112, alignment: .leading)
        }
        Text(e.detail).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).truncationMode(.tail)
        Spacer(minLength: 8)
        if let meta = e.meta { Text(meta).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).fixedSize() }
        if let hint = e.hint { Text(hint).font(.system(size: 12)).foregroundStyle(Theme.accent).lineLimit(1).fixedSize() }
      }
      .padding(.horizontal, 10).frame(height: 36)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.text.opacity(on ? 0.08 : 0)))
      .opacity(e.disabled ? 0.8 : 1)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { if $0 { onHover(i) } }
    .accessibilityLabel((e.label ?? e.command) + ", " + e.detail + (e.meta.map { ", " + $0 } ?? "") + (e.hint.map { ", " + $0 } ?? ""))
    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
  }

  /// Der getippte Teil in Akzent, der Rest in Text (600), wie der Treffer in der Palette.
  private func commandText(_ e: SlashMenuLogic.Entry) -> some View {
    let typed = min(e.command.count, 1 + menu.query.count)
    let head = String(e.command.prefix(typed)), tail = String(e.command.dropFirst(typed))
    let base: Color = e.disabled ? Theme.tertiary : Theme.text
    return (Text(head).foregroundStyle(menu.query.isEmpty || e.disabled ? base : Theme.accent) + Text(tail).foregroundStyle(base))
      .font(.system(size: 13, weight: .semibold)).lineLimit(1)
  }

  private var noHit: some View {
    VStack(spacing: 4) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Theme.tertiary)
        Text(SlashMenuLogic.noHitText).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
        Text("„/\(menu.query)“").font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
      }
      Text(SlashMenuLogic.noHitNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
    }
    .frame(maxWidth: .infinity).padding(.vertical, 16)
  }

  private var footer: some View {
    HStack(spacing: 14) {
      ForEach(Array(menu.footer.keys.enumerated()), id: \.offset) { _, k in
        HStack(spacing: 5) {
          HStack(spacing: 3) { ForEach(k.keys, id: \.self) { RuhigKbd(key: $0) } }
          Text(k.label).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
      }
      Spacer(minLength: 8)
      if let t = menu.footer.trailing { Text(t).font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
    }
    .padding(.horizontal, 14).frame(height: 36)
    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
  }
}
