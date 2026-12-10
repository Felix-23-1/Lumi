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

  /// Reiter in der Leiste ein- und ausschalten, Reihenfolge zurücksetzen (ganz oben auf der Seite).
  var tabsCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "rectangle.3.group", title: "Reiter in der Notch", info: "Schalte Reiter ein/aus; ausgeschaltete liegen unter „Mehr“. Reihenfolge und Gruppe per Ziehen in der Notch, auch in eine andere Gruppe.")
      WrapLayout(spacing: 6) {
        ForEach((OpenBoardTabs.left + OpenBoardTabs.right).filter { $0 != .settings }) { t in
          let on = !form.hiddenTabs.contains(t.rawValue)
          // Haken zusätzlich zur Farbe: an/aus bleibt auch ohne Farbsicht lesbar.
          ChoiceChip(text: t.title, symbol: on ? "checkmark" : nil, selected: on) {
            if let i = form.hiddenTabs.firstIndex(of: t.rawValue) { form.hiddenTabs.remove(at: i) }
            else { form.hiddenTabs.append(t.rawValue) }
          }
          .accessibilityValue(on ? "an" : "aus")
        }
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
