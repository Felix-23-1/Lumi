// Seite „Notch“: Wohnort, Notch-Text, Countdown und Zeilen, die in der Notch durchrollen.
import AppKit
import SwiftUI
import TabyCore

extension SettingsView {
  // MARK: Notch

  var notchSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      tabsCard
      splitCard
      VStack(alignment: .leading, spacing: 10) {
        SectionHeader(symbol: "menubar.rectangle", title: "Notch")
        homeCityGroup
        notchTextGroup
        tickerGroup
      }
      .tabyCard()
    }
  }

  /// Geteilte Ansicht: welche Reiter von selbst einen zweiten daneben zeigen.
  var splitCard: some View {
    let pairable: [TabyTab] = (OpenBoardTabs.left + OpenBoardTabs.right).filter { $0 != .settings }
    return VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "rectangle.split.2x1", title: "Geteilte Ansicht")
      PillToggle(title: "Zwei Felder nebeneinander", isOn: $form.twoPanes,
                 info: "Aus: Die Insel zeigt immer ein Feld, das bei Bedarf von selbst breiter wird. An: Zusätzlich kannst du mit dem Griff am Rand oder dem Knopf links ein zweites Feld daneben aufziehen.")
      if form.twoPanes {
        PillToggle(title: "Reiter automatisch teilen", isOn: $form.autoSplit,
                   info: "Wählst du einen Reiter, zeigt die Insel von selbst einen zweiten daneben und wird dafür breiter.")
      }
      if form.twoPanes && form.autoSplit {
        ForEach(pairable) { tab in
          FieldRow(label: tab.title, inline: true) { partnerMenu(for: tab, among: pairable) }
        }
        Button { form.tabPairs = TabPairs.defaults } label: {
          Label("Standard-Paare wiederherstellen", systemImage: "arrow.counterclockwise")
        }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      }
    }
    .calm(Theme.spring, value: form.autoSplit)
    .calm(Theme.spring, value: form.twoPanes)
    .tabyCard()
  }

  private func partnerMenu(for tab: TabyTab, among all: [TabyTab]) -> some View {
    let current = TabPairs.partner(of: tab, in: form.tabPairs)
    return Menu {
      Button { form.tabPairs = TabPairs.setting(nil, for: tab, in: form.tabPairs) } label: {
        Label("Kein zweiter Reiter", systemImage: current == nil ? "checkmark" : "minus")
      }
      Divider()
      ForEach(all.filter { $0 != tab }) { other in
        Button { form.tabPairs = TabPairs.setting(other, for: tab, in: form.tabPairs) } label: {
          Label(other.title, systemImage: current == other ? "checkmark" : TabSymbol.name(other))
        }
      }
    } label: {
      HStack(spacing: 6) {
        Text(current?.title ?? "Keiner").font(.system(size: 13)).foregroundStyle(current == nil ? Theme.tertiary : Theme.secondary)
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(Theme.tertiary)
      }
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .accessibilityLabel("Zweiter Reiter zu \(tab.title)")
  }

  /// Reiter in der Leiste: ein-/ausschalten, per Ziehen ordnen (auch in andere Gruppen), Gruppen benennen und anlegen.
  var tabsCard: some View {
    let saved = model.state?.settings.tabOrder ?? []
    let names = model.state?.settings.tabGroupNames ?? []
    let tabs = OpenBoardTabs.ordered(saved).filter { $0 != .settings }
    let filled = Dictionary(uniqueKeysWithValues: OpenBoardTabs.grouped(tabs, saved: saved).map { ($0.group, $0.tabs) })
    let groups = [0, 1, 2, 3] + OpenBoardTabs.customGroups(names: names, saved: saved)
    return VStack(alignment: .leading, spacing: 6) {
      SectionHeader(symbol: "rectangle.3.group", title: "Reiter in der Notch", info: "Zieh Reiter an die gewünschte Stelle, auch in eine andere Gruppe. Gruppennamen kannst du direkt umschreiben. Schalter aus = Reiter liegt unter „Mehr“. Ohne Ziehen: ··· am Reiter.")
      ForEach(groups, id: \.self) { g in
        GroupNameField(title: OpenBoardTabs.groupTitle(g, names: names), custom: g >= 5,
                       onRename: { saveTabs(nil, names: OpenBoardTabs.rename(g, to: $0, names: names)) },
                       onRemove: { let r = OpenBoardTabs.removeGroup(g, names: names, saved: saved); saveTabs(r.order, names: r.names) })
          .padding(.top, 8)
          .tabDrop(nil) { dropTab($0, before: nil, group: g, saved: saved) }
        let members = filled[g] ?? []
        if members.isEmpty {
          Text("Leer – Reiter hierher ziehen").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .tabDrop(nil) { dropTab($0, before: nil, group: g, saved: saved) }
        }
        ForEach(members) { t in
          tabRow(t, group: g, groups: groups, names: names, saved: saved)
            .tabDrop(t.rawValue) { dropTab($0, before: t, group: g, saved: saved) }
        }
      }
      HStack(spacing: 8) {
        Button {
          saveTabs(nil, names: OpenBoardTabs.addGroup("Neue Gruppe", names: names, saved: saved).names)
        } label: { Label("Neue Gruppe", systemImage: "plus") }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button {
          saveTabs([], names: [])
          notify(nil, success: "Reihenfolge und Gruppen zurückgesetzt")
        } label: { Label("Zurücksetzen", systemImage: "arrow.counterclockwise") }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      }
      .padding(.top, 8)
    }
    .tabyCard()
  }

  private func tabRow(_ t: TabyTab, group: Int, groups: [Int], names: [String], saved: [String]) -> some View {
    HStack(spacing: 6) {
      Image(systemName: "line.3.horizontal").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        .help("Ziehen zum Verschieben")
      Image(systemName: TabSymbol.name(t)).font(.system(size: 13)).foregroundStyle(Theme.tertiary).frame(width: 18)
      PillToggle(title: t.title, isOn: Binding(
        get: { !form.hiddenTabs.contains(t.rawValue) },
        set: { on in if on { form.hiddenTabs.removeAll { $0 == t.rawValue } } else { form.hiddenTabs.append(t.rawValue) } }))
      if snapshot {
        Image(systemName: "ellipsis").foregroundStyle(Theme.secondary).frame(width: 20)
      } else { Menu {
        Button("Nach oben") { saveTabs(OpenBoardTabs.shift(t, by: -1, saved: saved)) }
          .disabled(OpenBoardTabs.shift(t, by: -1, saved: saved) == nil)
        Button("Nach unten") { saveTabs(OpenBoardTabs.shift(t, by: 1, saved: saved)) }
          .disabled(OpenBoardTabs.shift(t, by: 1, saved: saved) == nil)
        Divider()
        ForEach(groups, id: \.self) { g in
          Button("In „\(OpenBoardTabs.groupTitle(g, names: names))“") {
            saveTabs(OpenBoardTabs.move(t, before: nil, group: g, saved: saved))
          }
          .disabled(g == group)
        }
      } label: { Image(systemName: "ellipsis") }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Verschieben").accessibilityLabel("\(t.title) verschieben") }
    }
    .contentShape(Rectangle())
  }

  private func dropTab(_ items: [String], before target: TabyTab?, group: Int, saved: [String]) -> Bool {
    guard let raw = items.first, let from = TabyTab(rawValue: raw),
          let order = OpenBoardTabs.move(from, before: target, group: group, saved: saved) else { return false }
    saveTabs(order)
    return true
  }

  private func saveTabs(_ order: [String]?, names: [String]? = nil) {
    guard order != nil || names != nil else { return }
    Task {
      _ = await model.services.updateSettings(SettingsPatch(tabOrder: order, tabGroupNames: names), apiKey: nil)
      await model.refresh()
    }
  }

  /// Welche Zeilen in der geschlossenen Notch durchrollen (angehakt = nicht ausgeblendet).
  var tickerGroup: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("In der Notch durchrollen").font(.system(size: 13)).foregroundStyle(Theme.text)
      ForEach(TickerKind.allCases, id: \.self) { kind in
        PillToggle(title: kind == .timer ? "Timer" : kind.title, isOn: Binding(
          get: { !form.hiddenTickerKinds.contains(kind.rawValue) },
          set: { on in
            if on { form.hiddenTickerKinds.removeAll { $0 == kind.rawValue } } else { form.hiddenTickerKinds.append(kind.rawValue) }
          }))
      }
    }
  }

  /// Wohnort für das Wetter-Mod in der Notch.
  var homeCityGroup: some View {
    VStack(alignment: .leading, spacing: 6) {
      InfoLabel(title: "Wohnort", info: "Für das Wetter in der Notch (Mod „Wetter in der Notch“).")
      RuhigField(placeholder: "z. B. Köln", text: $form.homeCity, icon: "mappin", showsReturn: false) { EmptyView() }
    }
  }

  /// Eigener Text und optionaler Countdown für die geschlossene Notch.
  var notchTextGroup: some View {
    VStack(alignment: .leading, spacing: 6) {
      InfoLabel(title: "Notch-Text", info: "Erscheint in der geschlossenen Notch, wenn gerade nichts Wichtigeres ansteht.")
      RuhigField(placeholder: "Eigener Text (max. 40 Zeichen)", text: Binding(
        get: { form.notchText },
        set: { form.notchText = String($0.prefix(40)) }), icon: "textformat", showsReturn: false) { EmptyView() }
      PillToggle(title: "Countdown", isOn: Binding(
        get: { !form.notchCountdown.isEmpty },
        set: { on in form.notchCountdown = on ? NowResolver.today(nowEnv) : "" }))
      if !form.notchCountdown.isEmpty {
        FieldRow(label: "Countdown bis", inline: true) {
          DatePicker("", selection: Binding(
            get: { Self.notchDayFormatter.date(from: form.notchCountdown) ?? Date() },
            set: { form.notchCountdown = Self.notchDayFormatter.string(from: $0) }),
            displayedComponents: .date)
            .labelsHidden()
        }
      }
    }
  }


  /// Speicherformat des Countdowns: "YYYY-MM-DD".
  static let notchDayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f
  }()

}

/// Gruppenname in den Einstellungen: direkt umschreiben (Eingabe speichert), eigene Gruppen auflösen.
struct GroupNameField: View {
  let title: String
  let custom: Bool
  let onRename: (String) -> Void
  let onRemove: () -> Void
  @State private var text = ""
  @FocusState private var focused: Bool
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    HStack(spacing: 6) {
      if snapshot {
        RuhigCap(text: title)
      } else {
        TextField("Gruppenname", text: $text)
          .textFieldStyle(.plain)
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(Theme.tertiary)
          .focused($focused)
          .onSubmit { onRename(text) }
          .onChange(of: focused) { _, f in if !f && text != title { onRename(text) } }
          .accessibilityLabel("Gruppenname")
      }
      if custom {
        Button { onRemove() } label: { Image(systemName: "trash").font(.system(size: 11)) }
          .buttonStyle(.plain).foregroundStyle(Theme.tertiary)
          .help("Gruppe auflösen – ihre Reiter gehen in ihre alte Gruppe zurück")
          .accessibilityLabel("Gruppe \(title) auflösen")
      }
    }
    .onAppear { text = title }
    .onChange(of: title) { _, t in if !focused { text = t } }
  }
}

/// Reiter ziehen (payload) und ablegen; im Snapshot-Renderer aus (er kann beides nicht zeichnen).
private struct TabDrop: ViewModifier {
  let payload: String?
  let onDrop: ([String]) -> Bool
  @Environment(\.tabySnapshot) private var snapshot

  func body(content: Content) -> some View {
    if snapshot {
      content
    } else if let payload {
      content.draggable(payload).dropDestination(for: String.self) { items, _ in onDrop(items) }
    } else {
      content.dropDestination(for: String.self) { items, _ in onDrop(items) }
    }
  }
}

extension View {
  fileprivate func tabDrop(_ payload: String?, onDrop: @escaping ([String]) -> Bool) -> some View {
    modifier(TabDrop(payload: payload, onDrop: onDrop))
  }
}
