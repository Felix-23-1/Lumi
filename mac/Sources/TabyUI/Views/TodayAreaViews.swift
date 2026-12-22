// Bausteine von „Heute nach Bereich“ (Plan Y, Mockup heute-bereiche.html): der Umschalter „Alle | Arbeit | Privat …“ mit
// gleitender Markierung und Überlauf „… N“, Punkt und Streifen, Konflikt-Zeilen, „Ausgeblendet“-Zeile und leerer Bereich.
// Nur Bausteine des Designs „Ruhig (Flow)“ und die sechs Bereichsfarben (`Theme.area`). Farbe steht nie allein.
import AppKit
import SwiftUI
import TabyCore

// MARK: - Punkt und Streifen

/// Bereichs-Punkt (8 pt); „ohne“ (slot nil, nicht „Alle“) nur als Umriss.
struct AreaDot: View {
  let slot: Int?
  var size: CGFloat = 8

  var body: some View {
    Group {
      if let slot { Circle().fill(Theme.area(slot)) }
      else { Circle().strokeBorder(Theme.tertiary, lineWidth: 1.5) }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

/// 3-pt-Streifen links an einer Zeile (nur in „Alle“); „ohne“ nur als Umriss.
struct AreaStripe: View {
  let slot: Int?

  var body: some View {
    Group {
      if let slot { RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Theme.area(slot)) }
      else { RoundedRectangle(cornerRadius: 2, style: .continuous).strokeBorder(Theme.tertiary, lineWidth: 1) }
    }
    .frame(width: 3)
    .padding(.vertical, 11)
    .accessibilityHidden(true)
  }
}

// MARK: - Umschalter

struct TodayAreaSwitcher: View {
  let segments: [TodayAreaLogic.Segment]
  let selected: String
  /// Schmal: Zähler nur am aktiven Segment, Herkunft ausgeblendet.
  let compact: Bool
  /// Breite der Fläche, in der der Umschalter steht.
  let width: CGFloat
  let hint: String?
  var showsMenu = true
  let onSelect: (String) -> Void
  @Namespace private var mark
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  // Segmentmaße (Plan 3): Höhe 28, Innenabstand 12 (schmal 10), Punkt 8, Abstand 6.
  private var pad: CGFloat { compact ? 10 : 12 }

  /// Breite eines Segments inkl. Abstand 2; der fette Text ist immer reserviert, damit nichts verrutscht.
  func segmentWidth(_ s: TodayAreaLogic.Segment) -> CGFloat {
    func text(_ t: String, _ w: NSFont.Weight) -> CGFloat {
      ceil(NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: w)]).size().width)
    }
    var w = pad * 2 + text(s.name, .semibold)
    if s.id != TodayAreaLogic.all { w += 8 + 6 }
    if !compact || s.id == selected { w += 6 + text("\(s.count)", .regular) }
    if s.conflict { w += 6 + 6 }
    return w + 2
  }

  private var layout: (visible: [TodayAreaLogic.Segment], hidden: [TodayAreaLogic.Segment]) {
    let widths = Dictionary(uniqueKeysWithValues: segments.map { ($0.id, segmentWidth($0)) })
    let more: CGFloat = pad * 2 + 22
    let r = TodayAreaLogic.overflow(ids: segments.map(\.id), widths: widths, available: width - 4, selected: selected, moreWidth: more)
    return (segments.filter { r.visible.contains($0.id) }, segments.filter { r.hidden.contains($0.id) })
  }

  var body: some View {
    let l = layout
    let usedWidth = l.visible.reduce(0) { $0 + segmentWidth($1) } + (l.hidden.isEmpty ? 0 : pad * 2 + 22) + 4
    HStack(spacing: 12) {
      HStack(spacing: 2) {
        ForEach(l.visible) { seg in segmentButton(seg) }
        if !l.hidden.isEmpty { moreSegment(l.hidden) }
      }
      .padding(2)
      .background(Capsule().fill(Theme.surface2))
      .focusable()
      .focusEffectDisabled()
      .onKeyPress(.leftArrow) { move(-1); return .handled }
      .onKeyPress(.rightArrow) { move(1); return .handled }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Bereich")
      if let hint, !compact, usedWidth + 12 + hintWidth(hint) <= width {
        HStack(spacing: 6) {
          RuhigDot(kind: .accent)
          Text(hint).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        }
        .fixedSize()
      }
      Spacer(minLength: 0)
    }
  }

  private func hintWidth(_ t: String) -> CGFloat {
    12 + ceil(NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 12)]).size().width)
  }

  private func move(_ delta: Int) {
    if let id = TodayAreaLogic.step(from: selected, by: delta, in: segments) { pick(id) }
  }

  private func pick(_ id: String) {
    withAnimation(reduceMotion ? Theme.snappy : Theme.spring) { onSelect(id) }
  }

  private func label(_ s: TodayAreaLogic.Segment, on: Bool) -> some View {
    HStack(spacing: 6) {
      if s.id != TodayAreaLogic.all { AreaDot(slot: s.slot) }
      ZStack {
        Text(s.name).font(.system(size: 12, weight: .semibold)).hidden()
        Text(s.name).font(.system(size: 12, weight: on ? .semibold : .regular))
          .foregroundStyle(on ? Theme.text : Theme.secondary)
      }
      .lineLimit(1)
      if !compact || on {
        Text("\(s.count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(on ? Theme.secondary : Theme.tertiary)
      }
      if s.conflict { Circle().fill(Theme.warn).frame(width: 6, height: 6).accessibilityHidden(true) }
    }
    .padding(.horizontal, pad).frame(height: 28)
  }

  private func segmentButton(_ s: TodayAreaLogic.Segment) -> some View {
    let on = s.id == selected
    return Button { pick(s.id) } label: {
      label(s, on: on)
        .background {
          if on { Capsule().fill(Theme.surface3).matchedGeometryEffect(id: "mark", in: mark) }
        }
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .help(s.shortcut.map { "\(s.name) · ⌥\($0)" } ?? s.name)
    .accessibilityLabel("\(s.name), \(s.count) offen\(s.conflict ? ", mit Konflikt" : "")")
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  /// „… N“: die hintersten Bereiche in einem Menü (Punkt-Namen, Zähler, Kürzel; ↑↓ ⏎ Esc wie jedes Menü).
  @ViewBuilder private func moreSegment(_ hidden: [TodayAreaLogic.Segment]) -> some View {
    let face = Text("… \(hidden.count)").font(.system(size: 12)).foregroundStyle(Theme.secondary)
      .padding(.horizontal, pad).frame(height: 28)
    if showsMenu {
      Menu {
        ForEach(hidden) { s in
          Button { pick(s.id) } label: {
            Text("\(s.name) · \(s.count)" + (s.shortcut.map { "   ⌥\($0)" } ?? "") + (s.conflict ? "   ⚠︎" : ""))
          }
        }
      } label: { face.contentShape(Capsule()) }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Weitere Bereiche")
        .accessibilityLabel("\(hidden.count) weitere Bereiche")
    } else {
      face.accessibilityLabel("\(hidden.count) weitere Bereiche")
    }
  }
}

// MARK: - Konflikt-Zeilen

struct AreaConflictLineView: View {
  let line: TodayAreaLogic.ConflictLine
  let defs: [TaskCategoryDef]
  let onOpen: () -> Void

  private func area(_ id: String) -> (slot: Int?, name: String) {
    (defs.first { $0.id == id }?.colorSlot, TodayAreaLogic.name(id, defs: defs))
  }

  private func event(_ title: String, _ areaId: String, labelled: Bool) -> some View {
    let a = area(areaId)
    return HStack(spacing: 6) {
      AreaDot(slot: a.slot)
      Text(title).font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(1)
      if labelled { Text("(\(a.name))").font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1) }
    }
  }

  private var warnIcon: some View {
    Image(systemName: "exclamationmark.triangle").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.warn)
      .accessibilityHidden(true)
  }

  var body: some View {
    let range = "\(line.from)–\(line.to)"
    WrapLayout(spacing: 8) {
      switch line.kind {
      case .full:
        HStack(spacing: 5) { warnIcon; Text("Konflikt \(range)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary) }
        event(line.aTitle, line.aArea, labelled: true)
        Text("und").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        event(line.bTitle, line.bArea, labelled: true)
      case .within:
        HStack(spacing: 5) { warnIcon; Text("Konflikt \(range)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary) }
        event(line.aTitle, line.aArea, labelled: false)
        Text("und").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        event(line.bTitle, line.bArea, labelled: false)
      case .touching(let other, let title):
        HStack(spacing: 5) {
          warnIcon
          Text("1 Konflikt mit \(area(other).name)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
        }
        Text("\(range) · \(title)").font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
      case .quiet:
        HStack(spacing: 5) { warnIcon; Text("Konflikt in anderen Bereichen").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
        Text(quietText(range)).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
      }
      Button("Ansehen", action: onOpen).buttonStyle(RuhigLinkStyle())
        .help("Zeigt beide Termine im Kalender")
    }
    .frame(minHeight: 30, alignment: .leading)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(spoken(range))
  }

  private func quietText(_ range: String) -> String {
    let (a, b) = (area(line.aArea).name, area(line.bArea).name)
    return (a == b ? "in \(a)" : "\(a) und \(b)") + " · \(range)"
  }

  private func spoken(_ range: String) -> String {
    switch line.kind {
    case .full, .within:
      "Konflikt \(range): \(line.aTitle) (\(area(line.aArea).name)) und \(line.bTitle) (\(area(line.bArea).name))"
    case .touching(let other, let title): "1 Konflikt mit \(area(other).name), \(range), \(title)"
    case .quiet: "Konflikt in anderen Bereichen, \(quietText(range))"
    }
  }
}

// MARK: - Ausgeblendet und leerer Bereich

/// Ganz unten: „Ausgeblendet: ● Privat 5 · ● Homelab 3 · Alle zeigen“ (leise, ohne Titel).
struct AreaHiddenLine: View {
  let hidden: [TodayAreaLogic.Segment]
  let onShowAll: () -> Void

  var body: some View {
    WrapLayout(spacing: 10) {
      Text("Ausgeblendet:").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      ForEach(hidden) { s in
        HStack(spacing: 5) {
          AreaDot(slot: s.slot, size: 7)
          Text("\(s.name) \(s.count)").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
      }
      Button("Alle zeigen", action: onShowAll).buttonStyle(RuhigLinkStyle())
    }
    .accessibilityElement(children: .contain)
  }
}

/// Nichts im gewählten Bereich: Weg heraus („Alle zeigen“) und eine Aufgabe, die direkt im Bereich angelegt wird.
struct AreaEmptyBlock: View {
  let name: String
  let symbol: String
  let elsewhere: Int
  let onCreate: () -> Void
  let onShowAll: () -> Void

  var body: some View {
    VStack(spacing: 10) {
      EmptyState(symbol: symbol, title: "Nichts bei \(name) heute",
                 subtitle: "Anderswo \(elsewhere == 1 ? "ist noch 1 Eintrag" : "sind noch \(elsewhere) Einträge") offen.")
      HStack(spacing: 8) {
        Button("Aufgabe bei \(name) anlegen", action: onCreate).buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        Button("Alle zeigen", action: onShowAll).buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 18)
  }
}
