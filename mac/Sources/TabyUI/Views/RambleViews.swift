// Drauflosreden (J2): Vorschlagsliste, Zusammenfassung und die ruhigen Hinweise (leer, ohne Modell, angehalten).
// Design: docs/design-team/mockups/drauflosreden.html – nur Ruhig-Bausteine (RuhigCap, RuhigRow, RuhigMeta, RuhigDot,
// RuhigLinkStyle, RuhigButtonStyle, RuhigKbd, RuhigField) und Theme-Tokens, keine neuen Farben, Rahmen oder Karten.
import AppKit
import SwiftUI
import TabyCore

/// Kopf: Titel und Untertitel (der Mockup-Kopf der Insel, hier als Zeile der Karte).
struct RambleHeader: View {
  let title: String
  let subtitle: String

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

/// Ruhige Meldung mit Punkt: Titel, Zusatz und eine Aktion rechts (Haarlinie statt Karte).
struct RambleNotice: View {
  let title: String
  var detail: String?
  var dot: RuhigDot.Kind = .warn
  var action: (title: String, run: () -> Void)?

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      RuhigDot(kind: dot).padding(.top, 5)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 13)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        if let detail {
          Text(detail).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 8)
      if let action {
        Button(action.title, action: action.run).buttonStyle(RuhigLinkStyle())
      }
    }
    .accessibilityElement(children: .contain)
  }
}

/// Auswahl-Haken: Quadrat mit Akzentfüllung und Haken, sonst nur Haarlinie.
struct RambleTick: View {
  let on: Bool
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? Theme.accent : .clear)
      RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(on ? .clear : Theme.tertiary.opacity(0.6), lineWidth: 1.5)
      if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.onAccent) }
    }
    .frame(width: 16, height: 16)
    .accessibilityHidden(true)
  }
}

// MARK: - Live-Liste

/// Link-Menü im Stil der Ruhig-Links (im Bild ein einfacher Text, das Menü rendert nur im echten Fenster).
struct RambleMenuLink: View {
  let title: String
  var muted = false
  let items: [(id: String, title: String)]
  let onPick: (String) -> Void
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let label = Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(muted ? Theme.tertiary : Theme.accent)
    if snapshot {
      label.padding(.horizontal, 6)
    } else {
      Menu {
        ForEach(items, id: \.id) { item in Button(item.title) { onPick(item.id) } }
      } label: { label }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
  }
}

/// Während des Diktats: die Zeilen wachsen mit (gedämpft), Überschneidungen kommen erst nach dem Sprechen.
struct RambleLiveView: View {
  @ObservedObject var ramble: RambleModel
  @Environment(\.tabySnapshot) private var snapshot

  private var rowList: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(ramble.proposals) { p in RambleProposalRow(ramble: ramble, proposal: p) }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      RuhigCap(text: RambleLogic.liveCap(ramble.proposals.count))
      Group {
        if snapshot { rowList } else { ScrollView(.vertical, showsIndicators: false) { rowList }.frame(maxHeight: 170).fixedSize(horizontal: false, vertical: true) }
      }
      .opacity(ramble.finalizing ? 0.6 : 0.8)
      if !ramble.finalizing {
        HStack(spacing: 6) {
          TypingDots()
          Text("hört weiter zu …").font(.system(size: 11)).foregroundStyle(Theme.secondary)
          Spacer(minLength: 0)
        }
      }
    }
    .accessibilityElement(children: .contain)
  }
}

// MARK: - Vorschlagsliste

struct RambleListView: View {
  @ObservedObject var ramble: RambleModel
  let locked: Bool
  let onEditText: () -> Void
  let onOpenSettings: () -> Void
  let onFreigeben: () -> Void
  let onDiscard: () -> Void
  let onCreated: () -> Void
  /// Die Insel zeigt die Schnellerfassung höchstens 420 hoch: Hinweise nehmen der Liste Platz.
  private var maxListHeight: CGFloat {
    let notices = (locked ? 1 : 0) + (ramble.fallback != nil ? 1 : 0) + (ramble.truncated ? 1 : 0)
    return max(110, 220 - CGFloat(notices) * 50)
  }
  @Environment(\.tabySnapshot) private var snapshot
  @FocusState private var keysFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      RambleHeader(title: "Drauflosreden",
                   subtitle: RambleLogic.listSubtitle(count: ramble.proposals.count, usedFallback: ramble.fallback != nil))
      if locked {
        RambleNotice(title: RambleLogic.lockedTitle, detail: RambleLogic.lockedDetail,
                     action: ("Freigeben", onFreigeben))
      }
      heardRow
      if let f = ramble.fallback {
        RambleNotice(title: RambleLogic.fallbackTitle, detail: RambleLogic.fallbackDetail(f),
                     action: f == .noModel ? ("Modell einstellen", onOpenSettings) : nil)
      }
      if ramble.truncated {
        RambleNotice(title: "Das waren \(RambleLogic.maxItems) Einträge – mehr liest Lumi auf einmal nicht.",
                     detail: "Falls du mehr gesagt hast: „Text bearbeiten“ holt deinen Text zurück.", dot: .off)
      }
      HStack(spacing: 6) {
        RuhigCap(text: RambleLogic.capTitle(selected: ramble.selectedCount, total: ramble.proposals.count))
        Button("Alle wählen") { ramble.selectAll() }.buttonStyle(RuhigLinkStyle(muted: true))
        Button("Keine") { ramble.selectNone() }.buttonStyle(RuhigLinkStyle(muted: true))
      }
      rows
      actions
      if let n = ramble.notice {
        Label(n, systemImage: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(Theme.warn)
      }
    }
    // Pfeiltasten wählen die Zeile, Leertaste setzt den Haken, ⏎ legt an (wie bisher).
    .focusable().focusEffectDisabled().focused($keysFocused)
    .onAppear { keysFocused = true }
    .onKeyPress(.downArrow) { ramble.moveCursor(1); return .handled }
    .onKeyPress(.upArrow) { ramble.moveCursor(-1); return .handled }
    .onKeyPress(.space) { guard ramble.cursor != nil else { return .ignored }; ramble.toggleCursor(); return .handled }
  }

  private var rowList: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(ramble.proposals) { p in RambleProposalRow(ramble: ramble, proposal: p) }
    }
    .padding(.horizontal, 10)
  }

  /// Bis zu `maxListHeight` hoch, darüber scrollt die Liste (ImageRenderer zeichnet ScrollViews nicht: Bilder zeigen alle Zeilen).
  @ViewBuilder private var rows: some View {
    if snapshot {
      rowList.padding(.horizontal, -10)
    } else {
      ScrollView(.vertical, showsIndicators: false) { rowList }
        .padding(.horizontal, -10)
        .frame(maxHeight: maxListHeight)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var heardRow: some View {
    HStack(spacing: 6) {
      Text("Gehört:").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      Text("„\(RambleLogic.heardLine(ramble.heard))“").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .lineLimit(1).truncationMode(.tail)
      Spacer(minLength: 4)
      Button("Text bearbeiten", action: onEditText).buttonStyle(RuhigLinkStyle())
    }
  }

  private var actions: some View {
    let b = ramble.buttons
    return HStack(spacing: 8) {
      Button(action: onDiscard) {
        HStack(spacing: 6) { Text("Verwerfen"); RuhigKbd(key: "esc") }
      }
      .buttonStyle(DetailButtonStyle(kind: .ghost))
      Spacer(minLength: 0)
      if let held = RambleLogic.heldBackShort(ramble.heldBack) {
        Text(held).font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
      }
      if let second = b.secondary {
        Button(second) { Task { await create(all: b.primaryIsChosen) } }
          .buttonStyle(RuhigButtonStyle())
          .disabled(locked || ramble.busy)
      }
      Button {
        Task { await create(all: !b.primaryIsChosen) }
      } label: {
        HStack(spacing: 6) { Text(b.primary); RuhigKbd(key: "⏎") }
      }
      .buttonStyle(RuhigButtonStyle(primary: true))
      .keyboardShortcut(.defaultAction)
      .disabled(!b.canCreate || locked || ramble.busy)
    }
  }

  private func create(all: Bool) async {
    await ramble.create(all: all)
    if ramble.phase == .created { onCreated() }
  }
}

/// Eine Zeile: Haken, Art-Symbol (Menü zum Ändern), Titel, Zeit; darunter Überschneidung oder Hinweis in Worten.
struct RambleProposalRow: View {
  @ObservedObject var ramble: RambleModel
  let proposal: CaptureProposal

  @State private var focusTick = 0
  @Environment(\.tabySnapshot) private var snapshot
  private var on: Bool { ramble.selected.contains(proposal.id) }
  private var choice: RambleLogic.Choice { ramble.choice(proposal) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      RuhigRow(minHeight: 34, spacing: 10) {
        Button { ramble.toggle(proposal.id) } label: { RambleTick(on: on) }
          .buttonStyle(.plain)
          .accessibilityLabel(on ? "Abwählen" : "Auswählen")
        kindMenu
        VStack(alignment: .leading, spacing: 0) {
          Text(proposal.title).font(.system(size: 13)).foregroundStyle(on ? Theme.text : Theme.tertiary)
            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
          if let n = proposal.notes, !n.isEmpty {
            Text(n).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
          }
        }
        Spacer(minLength: 8)
        RuhigMeta(text: RambleLogic.rowTime(proposal))
      }
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ramble.cursor == proposal.id ? Theme.surface2 : .clear))
      .contentShape(Rectangle())
      .onTapGesture { ramble.cursor = proposal.id; ramble.toggle(proposal.id) }
      sub
        .padding(.leading, 54).padding(.bottom, 6)
    }
    .accessibilityElement(children: .contain)
    .onChange(of: ramble.editingTime) { _, new in if new == proposal.id { focusTick += 1 } }
  }

  /// Art-Symbol; ein Klick bietet die anderen Arten an (Kern: `editCaptureProposal`).
  @ViewBuilder private var kindMenu: some View {
    if snapshot { kindIcon } else { kindMenuControl }
  }

  private var kindIcon: some View {
    Image(systemName: RambleLogic.kindSymbol(proposal.kind))
      .font(.system(size: 13)).foregroundStyle(Theme.tertiary).frame(width: 18, height: 18)
  }

  private var kindMenuControl: some View {
    Menu {
      ForEach([CaptureKind.task, .event, .note].filter { $0 != proposal.kind }, id: \.self) { k in
        Button("Als \(RambleLogic.kindTitle(k))") { Task { await ramble.edit(proposal.id, kind: k) } }
      }
      if proposal.kind == .task, !ramble.categories.isEmpty {
        Divider()
        ForEach(ramble.categories) { c in
          Button("Kategorie: \(c.name)") { Task { await ramble.setCategory(proposal.id, c.id) } }
        }
        if proposal.category != nil { Button("Ohne Kategorie") { Task { await ramble.setCategory(proposal.id, nil) } } }
      }
    } label: { kindIcon }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    .help("Art ändern (\(RambleLogic.kindTitle(proposal.kind)))")
    .accessibilityLabel("\(RambleLogic.kindTitle(proposal.kind)), Art ändern")
  }

  @ViewBuilder private var sub: some View {
    if !proposal.conflicts.isEmpty {
      conflictLine
      slotLine
    } else if proposal.hint != nil {
      hintLine
    }
    calendarLine
    if proposal.kind == .task, let name = ramble.categoryName(proposal) {
      Text("Kategorie: \(name)").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
    }
    if let e = ramble.rowErrors[proposal.id] {
      Text(e).font(.system(size: 12)).foregroundStyle(Theme.warn)
    }
  }

  /// Termin: in welchen Kalender er geschrieben wird (nur, wenn es mehr als einen beschreibbaren gibt).
  @ViewBuilder private var calendarLine: some View {
    if proposal.kind == .event, ramble.offersCalendars, let name = ramble.calendarName(proposal) {
      HStack(spacing: 2) {
        Text(RambleLogic.calendarLine(name)).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        RambleMenuLink(title: "ändern", muted: true,
                       items: ramble.otherCalendars(proposal).map { ($0.id, $0.name) }) { id in
          Task { await ramble.setCalendar(proposal.id, id) }
        }
      }
    }
  }

  /// Verschiebe-Vorschlag des Codes: nächste freie Zeit am selben Tag, ein Klick übernimmt sie; ohne freie Zeit steht das da.
  @ViewBuilder private var slotLine: some View {
    if proposal.kind == .event, let slot = ramble.slots[proposal.id] {
      let t = RambleLogic.slotText(slot)
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(t.line).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        if let action = t.action {
          Button(action) { Task { await ramble.takeSlot(proposal.id) } }.buttonStyle(RuhigLinkStyle())
        }
      }
    }
  }

  private var conflictText: String { proposal.conflicts.joined(separator: " · ") }

  @ViewBuilder private var conflictLine: some View {
    VStack(alignment: .leading, spacing: 2) {
      switch choice {
      case .undecided:
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          RuhigDot(kind: .warn)
          Text(conflictText).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 4) {
          Button("Trotzdem anlegen") { ramble.acceptConflict(proposal.id) }.buttonStyle(RuhigLinkStyle())
          Button("Nicht anlegen") { ramble.declineConflict(proposal.id) }.buttonStyle(RuhigLinkStyle(muted: true))
        }
        .padding(.leading, -6)
      case .accepted, .declined:
        Text((choice == .accepted ? "Wird trotz Überschneidung angelegt. " : "Wird nicht angelegt (Überschneidung). ") + conflictText)
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        Button("Ändern") { ramble.reopenConflict(proposal.id) }.buttonStyle(RuhigLinkStyle()).padding(.leading, -6)
      }
    }
  }

  @ViewBuilder private var hintLine: some View {
    if ramble.editingTime == proposal.id {
      RuhigField(placeholder: "z. B. 15 Uhr oder Donnerstag 9:30", text: $ramble.timeDraft, icon: "clock",
                 focusTick: focusTick, showsReturn: true, onSubmit: { Task { await ramble.submitTime(proposal.id) } }) {
        Button("Abbrechen") { ramble.editingTime = nil; ramble.timeDraft = "" }.buttonStyle(RuhigLinkStyle(muted: true))
      }
    } else {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(proposal.hint ?? "").font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 4)
        if RambleLogic.isMissingTimeHint(proposal.hint) {
          Button("Uhrzeit ergänzen") { ramble.editingTime = proposal.id; ramble.timeDraft = "" }.buttonStyle(RuhigLinkStyle())
        }
      }
    }
  }
}

// MARK: - Zusammenfassung

struct RambleSummaryView: View {
  @ObservedObject var ramble: RambleModel
  let locked: Bool
  let onOpenTab: (TabyTab) -> Void
  let onMore: () -> Void
  let onDone: () -> Void
  let onFreigeben: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      RambleHeader(title: "Drauflosreden",
                   subtitle: ramble.undone ? "\(RambleLogic.plural(ramble.created.count, "Eintrag", "Einträge")) zurückgenommen"
                                           : RambleLogic.summarySubtitle(created: ramble.created.count, failed: ramble.failures.count))
      if locked {
        RambleNotice(title: RambleLogic.lockedTitle, detail: RambleLogic.lockedDetail, action: ("Freigeben", onFreigeben))
      }
      if !ramble.created.isEmpty {
        HStack(spacing: 6) {
          RuhigCap(text: ramble.undone ? "Zurückgenommen" : "Angelegt", count: ramble.created.count)
          if !ramble.undone {
            Button("Alles rückgängig") { Task { await ramble.undoAll() } }
              .buttonStyle(RuhigLinkStyle()).disabled(ramble.busy)
              .help("Nimmt alle gerade angelegten Einträge zurück (Termine auch aus dem Kalender)")
          }
          if ramble.canRestore, !ramble.undoneIds.isEmpty {
            Button(ramble.undoneIds.count == 1 ? RambleLogic.restoreText : "Alle wiederherstellen") { Task { await ramble.restoreAll() } }
              .buttonStyle(RuhigLinkStyle(muted: true)).disabled(locked || ramble.busy)
              .help(RambleLogic.restoreHelp)
          }
        }
        ForEach(ramble.created) { p in createdRow(p) }
      }
      ForEach(ramble.failures) { f in failureRow(f) }
      if !ramble.skipped.isEmpty {
        RuhigCap(text: "Nicht angelegt", count: ramble.skipped.count)
        ForEach(ramble.skipped) { p in
          RuhigRow(minHeight: 30, spacing: 10) {
            Image(systemName: RambleLogic.kindSymbol(p.kind)).font(.system(size: 13)).foregroundStyle(Theme.tertiary).frame(width: 18)
            Text(p.title).font(.system(size: 13)).foregroundStyle(Theme.tertiary).lineLimit(1)
            Spacer(minLength: 8)
            RuhigMeta(text: RambleLogic.skippedReason(p, declined: ramble.declined.contains(p.id)))
            Button(RambleLogic.lateCreate) { Task { await ramble.createLater(p.id) } }
              .buttonStyle(RuhigLinkStyle(muted: true)).disabled(locked || ramble.busy)
          }
        }
      }
      if let n = ramble.notice {
        Label(n, systemImage: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(Theme.warn)
      }
      footer
      if let n = ramble.toast {
        HStack(spacing: 8) {
          Text(RambleLogic.toastText(n)).font(.system(size: 12)).foregroundStyle(Theme.text)
          Spacer(minLength: 4)
          if !ramble.undone { Button("Alle rückgängig") { Task { await ramble.undoAll() } }.buttonStyle(RuhigLinkStyle()).disabled(locked || ramble.busy) }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface2))
        .transition(.opacity)
      }
    }
  }

  private func createdRow(_ p: CaptureProposal) -> some View {
    let gone = ramble.undoneIds.contains(p.id)
    return RuhigRow(minHeight: 34, spacing: 10) {
      Image(systemName: gone ? RambleLogic.kindSymbol(p.kind) : "checkmark.circle")
        .font(.system(size: 13)).foregroundStyle(gone ? Theme.tertiary : Theme.accent).frame(width: 18)
      if gone {
        RuhigStrikeText(text: p.title, struck: true)
      } else {
        Text(p.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
      }
      Spacer(minLength: 8)
      RuhigMeta(text: gone ? "zurückgenommen" : RambleLogic.whereText(p))
      if !gone, ramble.canRestore {
        Button("Rückgängig") { Task { await ramble.undoOne(p.id) } }
          .buttonStyle(RuhigLinkStyle()).disabled(locked || ramble.busy)
          .help("Nimmt nur diesen Eintrag zurück (Termine auch aus dem Kalender)")
      }
      if gone, ramble.canRestore {
        Button(RambleLogic.restoreText) { Task { await ramble.restore(p.id) } }
          .buttonStyle(RuhigLinkStyle(muted: true)).disabled(locked || ramble.busy).help(RambleLogic.restoreHelp)
      }
    }
  }

  private func failureRow(_ f: RambleModel.Failure) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      RuhigDot(kind: .warn)
      Text("„\(f.title)“ nicht angelegt: \(f.message)").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 4)
      let others = ramble.proposals.first(where: { $0.id == f.id && $0.kind == .event }).map { ramble.otherCalendars($0) } ?? []
      if !others.isEmpty {
        RambleMenuLink(title: RambleLogic.otherCalendar, items: others.map { ($0.id, $0.name) }) { id in
          Task { await ramble.retry(f.id, calendar: id) }
        }
        .disabled(locked || ramble.busy)
      }
      Button("Nochmal") { Task { await ramble.retry(f.id) } }.buttonStyle(RuhigLinkStyle(muted: !others.isEmpty))
        .disabled(locked || ramble.busy)
    }
  }

  private var footer: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 4) {
        if ramble.created.contains(where: { $0.kind == .task }) {
          Button("Aufgaben öffnen") { onOpenTab(.tasks) }.buttonStyle(RuhigLinkStyle())
        }
        if ramble.created.contains(where: { $0.kind == .note }) {
          Button("Notizen öffnen") { onOpenTab(.notes) }.buttonStyle(RuhigLinkStyle())
        }
        if ramble.created.contains(where: { $0.kind == .event }) {
          Button("Kalender öffnen") { onOpenTab(.calendar) }.buttonStyle(RuhigLinkStyle())
        }
      }
      .padding(.leading, -6)
      HStack(spacing: 8) {
        Spacer(minLength: 0)
        Button("Noch etwas sagen", action: onMore).buttonStyle(RuhigButtonStyle())
        Button { onDone() } label: { HStack(spacing: 6) { Text("Fertig"); RuhigKbd(key: "⏎") } }
          .buttonStyle(RuhigButtonStyle(primary: true))
          .keyboardShortcut(.defaultAction)
      }
    }
  }
}

// MARK: - Nichts erkannt

struct RambleEmptyView: View {
  let heard: String
  let onDiscard: () -> Void
  let onKeepAsNote: () -> Void
  let onSpeakAgain: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      RambleHeader(title: "Schnellerfassung", subtitle: "Nichts zum Anlegen gefunden")
      RambleNotice(title: RambleLogic.emptyTitle, detail: "Gehört: „\(RambleLogic.heardLine(heard))“", dot: .off)
      HStack(spacing: 8) {
        Button("Verwerfen", action: onDiscard).buttonStyle(DetailButtonStyle(kind: .ghost))
        Spacer(minLength: 0)
        Button("Als Notiz behalten", action: onKeepAsNote).buttonStyle(RuhigButtonStyle())
        Button { onSpeakAgain() } label: {
          HStack(spacing: 6) { Image(systemName: "mic.fill").font(.system(size: 11)); Text("Nochmal sprechen") }
        }
        .buttonStyle(RuhigButtonStyle(primary: true))
      }
    }
  }
}

// MARK: - Zuhör-Ring ums Feld

/// Der bestehende Zuhör-Ring (ListenRing-Regeln, Theme.listen), hier um das rechteckige Eingabefeld der Schnellerfassung.
struct FieldListenRing: View {
  let listening: Bool
  let level: Float?
  let reduceMotion: Bool
  let snapshot: Bool

  var body: some View {
    if listening {
      let breathe = level == nil && !reduceMotion && !snapshot
      TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !breathe)) { tl in
        let t = breathe ? tl.date.timeIntervalSinceReferenceDate : 0
        let spread = ListenRing.spread(level: level, reduceMotion: reduceMotion)
        RoundedRectangle(cornerRadius: 12 + spread, style: .continuous)
          .inset(by: -(0.75 + spread)).stroke(Theme.listen, lineWidth: 1.5)
          .opacity(ListenRing.opacity(level: level, reduceMotion: reduceMotion, t: t))
      }
      .animation(.linear(duration: 0.12), value: level)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }
}
