// Seite „Tagesablauf“: Planung, Tagesabschluss, Fokus und „Nicht stören“.
import AppKit
import SwiftUI
import TabyCore

extension SettingsView {
  // MARK: Planung (Paket 4)

  private func askInterval(_ label: String, _ hours: Binding<Int>) -> some View {
    FieldRow(label: label, inline: true) {
      NumberStepper(value: hours, step: 1, range: 1...12, unit: " Std")
    }
    .transition(.move(edge: .top).combined(with: .opacity))
  }

  var planningSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 8) {
        SectionHeader(symbol: "wand.and.stars", title: "Tagesplan")
        FieldRow(label: "Block-Länge", info: "Aufgaben kommen in Blöcke dieser Länge in die freien Lücken bis Feierabend.", inline: true) {
          NumberStepper(value: $form.planBlockMinutes, step: 5, range: 5...240, unit: " Min")
        }
      }
      .tabyCard()

      VStack(alignment: .leading, spacing: 8) {
        SectionHeader(symbol: "person.2", title: "Meeting-Begleiter")
        PillToggle(title: "Vorbereitung vor Terminen, Stichpunkte danach", isOn: $form.meetingCompanion)
        if form.meetingCompanion {
          FieldRow(label: "Vorlauf", inline: true) {
            NumberStepper(value: $form.meetingLeadMinutes, step: 1, range: 1...60, unit: " Min")
          }
          .transition(.move(edge: .top).combined(with: .opacity))
          FieldRow(label: "Meeting-Notizen erinnern", info: "Lumi erinnert dich höchstens zweimal, wenn nach „Meeting zusammenfassen“ Aufgaben oder Zusammenfassung noch offen sind. Nie bei Fokus oder Terminen.", inline: true) {
            RuhigSeg(items: [(id: 0, title: "Nie"), (id: 5, title: "5 Min"), (id: 10, title: "10 Min"), (id: 15, title: "15 Min"), (id: 30, title: "30 Min")],
                     selected: form.meetingFollowUpMinutes) { form.meetingFollowUpMinutes = $0 }
          }
          .transition(.move(edge: .top).combined(with: .opacity))
        }
      }
      .calm(Theme.spring, value: form.meetingCompanion)
      .tabyCard()

      MeetingTemplateEditor(template: $form.meetingTemplate, auto: $form.meetingTemplateAuto, notes: model.state?.notes ?? [])
        .tabyCard()

      VStack(alignment: .leading, spacing: 8) {
        SectionHeader(symbol: "bell.badge", title: "Lumi fragt von selbst nach", info: "Nie während Fokus oder Terminen; Aufgaben nur in deiner Arbeitszeit. Aus: Lumi meldet sich dazu nicht von selbst.")
        PillToggle(title: "Überfällige Aufgaben", isOn: $form.overdueAsk)
        if form.overdueAsk {
          askInterval("Höchstens alle", $form.overdueAskHours)
        }
        PillToggle(title: "Ungelesene Mails", isOn: $form.mailReminder)
        if form.mailReminder {
          askInterval("Erinnerung alle", $form.mailReminderHours)
        }
      }
      .calm(Theme.spring, value: form.overdueAsk)
      .calm(Theme.spring, value: form.mailReminder)
      .tabyCard()

      VStack(alignment: .leading, spacing: 8) {
        SectionHeader(symbol: "calendar.badge.clock", title: "Wochenplanung")
        PillToggle(title: "Rückblick und 3 Ziele für die Woche fragen", isOn: $form.weeklyReviewEnabled)
        if form.weeklyReviewEnabled {
          FieldRow(label: "Wochentag", inline: true) {
            RuhigSeg(items: SettingsLogic.weekdays.map { (id: $0.day, title: $0.label) }, selected: form.weeklyReviewDay) {
              form.weeklyReviewDay = $0
            }
          }
          FieldRow(label: "Uhrzeit", inline: true) { TimeOfDayField(time: $form.weeklyReviewTime) }
        }
      }
      .calm(Theme.spring, value: form.weeklyReviewEnabled)
      .tabyCard()
    }
  }

  /// Eindeutige Mail-Konten aus den abgerufenen Mails (für „Was ist Arbeit“).
  var mailAccountNames: [String] {
    Array(Set(model.state?.mail?.messages.map(\.account) ?? [])).sorted()
  }

  // MARK: macOS-Fokus (Paket 4)

  var focusEnvironmentSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "moon.circle", title: "Nicht stören", info: "Wenn du in Lumi einen Fokus startest, kann Lumi deinen Mac und deine Chats mit umstellen: Nicht stören an, Status „Im Fokus“, ablenkende Apps weg. Am Ende stellt Lumi alles zurück. Alles hier ist freiwillig." + " " + "So schaltet Lumi „Nicht stören“ am Mac: Lege in der App „Kurzbefehle“ zwei Kurzbefehle mit der Aktion „Fokus festlegen“ an (einen für an, einen für aus) und trag ihre Namen hier ein.")
      PillToggle(title: "Chat-Status automatisch setzen", isOn: $form.autoStatus,
                 info: "Setzt in Slack den Status „Im Fokus“ bzw. „Im Termin“ und löscht ihn danach. Gilt nur, wenn Slack unter „Verbindungen“ verbunden ist.")
      shortcutRow("Kurzbefehl beim Start", $form.focusShortcutOn)
      shortcutRow("Kurzbefehl beim Ende", $form.focusShortcutOff)
      FieldRow(label: "Während Fokus ausblenden") {
        VStack(alignment: .leading, spacing: 6) {
          RuhigField(placeholder: "App suchen…", text: $appSearch, icon: "magnifyingglass", showsReturn: false) { EmptyView() }
          CappedScroll(maxHeight: 130) {
            VStack(alignment: .leading, spacing: 2) {
              ForEach(filteredApps) { app in
                PillToggle(title: app.name, isOn: hideBinding(app.id))
                  .padding(.horizontal, 8).padding(.vertical, 4)
              }
            }
          }
        }
      }
    }
    .tabyCard()
  }

  func shortcutRow(_ title: String, _ value: Binding<String>) -> some View {
    let empty = value.wrappedValue.isEmpty
    let label = HStack(spacing: 6) {
      Text(empty ? "Keiner" : value.wrappedValue).font(.system(size: 13))
        .foregroundStyle(empty ? Theme.tertiary : Theme.secondary).lineLimit(1)
      Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(Theme.tertiary)
    }
    return FieldRow(label: title, inline: true) {
      if snapshot {
        label.frame(width: 210, alignment: .trailing)
      } else {
        Menu {
          Button("Keiner") { value.wrappedValue = ""; commit() }
          ForEach(shortcutChoices(value.wrappedValue), id: \.self) { name in
            Button(name) { value.wrappedValue = name; commit() }
          }
        } label: {
          label
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 210, alignment: .trailing)
      }
    }
  }

  /// Kurzbefehle aus der App; ein gespeicherter, inzwischen fehlender Name bleibt wählbar.
  func shortcutChoices(_ current: String) -> [String] {
    var list = shortcutNames
    if !current.isEmpty && !list.contains(current) { list.insert(current, at: 0) }
    return list
  }

  var filteredApps: [AppInfo] {
    SettingsLogic.filterApps(apps, search: appSearch, selected: form.focusHideApps)
  }

  func hideBinding(_ id: String) -> Binding<Bool> {
    Binding(
      get: { form.focusHideApps.contains(id) },
      set: { on in
        if on {
          if !form.focusHideApps.contains(id) { form.focusHideApps.append(id) }
        } else {
          form.focusHideApps.removeAll { $0 == id }
        }
      })
  }

  // MARK: Tagesabschluss + Fokus

  var dayRhythmSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "moon.stars", title: "Tagesabschluss & Fokus")
      PillToggle(title: "Am Abend nach Offenem fragen", isOn: $form.dayEndEnabled)
      if form.dayEndEnabled {
        FieldRow(label: "Uhrzeit", inline: true) { TimeOfDayField(time: $form.dayEndTime) }
        .transition(.move(edge: .top).combined(with: .opacity))
      }
      FieldRow(label: "Fokus-Länge", inline: true) {
        RuhigSeg(items: SettingsLogic.focusChoices.map { (id: $0, title: "\($0) Min") }, selected: form.focusMinutes) {
          form.focusMinutes = $0
        }
      }
      FieldRow(label: "Pause danach", inline: true) {
        RuhigSeg(items: SettingsLogic.breakChoices.map { (id: $0, title: "\($0) Min") }, selected: form.breakMinutes) {
          form.breakMinutes = $0
        }
      }
    }
    .calm(Theme.spring, value: form.dayEndEnabled)
    .tabyCard()
  }

}
