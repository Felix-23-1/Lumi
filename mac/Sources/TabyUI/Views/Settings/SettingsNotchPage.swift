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

  /// Reiter in der Leiste ein- und ausschalten, anordnen (Reihenfolge und Gruppe) und zurücksetzen.
  var tabsCard: some View {
    let saved = model.state?.settings.tabOrder ?? []
    let tabs = OpenBoardTabs.ordered(saved).filter { $0 != .settings }
    return VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "rectangle.3.group", title: "Reiter in der Notch", info: "Schalte Reiter ein/aus; ausgeschaltete liegen unter „Mehr“. Mit den Pfeilen änderst du die Reihenfolge, mit ··· die Gruppe. Ziehen in der Notch geht auch.")
      ForEach(OpenBoardTabs.grouped(tabs, saved: saved), id: \.group) { section in
        RuhigCap(text: OpenBoardTabs.groupTitle(section.group)).padding(.top, 4)
        ForEach(section.tabs) { t in tabRow(t, group: section.group, saved: saved) }
      }
      Button {
        Task {
          _ = await model.services.updateSettings(SettingsPatch(tabOrder: []), apiKey: nil)
          await model.refresh()
          notify(model.state?.saveError, success: "Reihenfolge zurückgesetzt")
        }
      } label: {
        Label("Reiter-Reihenfolge zurücksetzen", systemImage: "arrow.counterclockwise")
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
    }
    .tabyCard()
  }

  private func tabRow(_ t: TabyTab, group: Int, saved: [String]) -> some View {
    let up = OpenBoardTabs.shift(t, by: -1, saved: saved)
    let down = OpenBoardTabs.shift(t, by: 1, saved: saved)
    return HStack(spacing: 4) {
      Image(systemName: TabSymbol.name(t)).font(.system(size: 13)).foregroundStyle(Theme.tertiary).frame(width: 18)
      PillToggle(title: t.title, isOn: Binding(
        get: { !form.hiddenTabs.contains(t.rawValue) },
        set: { on in if on { form.hiddenTabs.removeAll { $0 == t.rawValue } } else { form.hiddenTabs.append(t.rawValue) } }))
      Button { saveTabOrder(up) } label: { Image(systemName: "chevron.up") }
        .buttonStyle(RoundIconButtonStyle(size: 24)).disabled(up == nil).opacity(up == nil ? 0.3 : 1)
        .help("Nach oben").accessibilityLabel("\(t.title) nach oben")
      Button { saveTabOrder(down) } label: { Image(systemName: "chevron.down") }
        .buttonStyle(RoundIconButtonStyle(size: 24)).disabled(down == nil).opacity(down == nil ? 0.3 : 1)
        .help("Nach unten").accessibilityLabel("\(t.title) nach unten")
      Menu {
        ForEach(0..<4, id: \.self) { g in
          Button(OpenBoardTabs.groupTitle(g)) { saveTabOrder(OpenBoardTabs.move(t, before: nil, group: g, saved: saved)) }
            .disabled(g == group)
        }
      } label: { Image(systemName: "ellipsis") }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("In andere Gruppe").accessibilityLabel("\(t.title) in andere Gruppe")
    }
  }

  private func saveTabOrder(_ order: [String]?) {
    guard let order else { return }
    Task {
      _ = await model.services.updateSettings(SettingsPatch(tabOrder: order), apiKey: nil)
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
