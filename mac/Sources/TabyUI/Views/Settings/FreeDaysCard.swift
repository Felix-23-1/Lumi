// Freie Tage auf der Seite „Tagesablauf“: Feiertage, Urlaub, Feierabend, was an freien Tagen still bleibt,
// und welche Aufgaben und Mail-Konten als Arbeit gelten. Auswertung: TabyCore/Productivity/FreeDayRules.swift.
import SwiftUI
import TabyCore

struct FreeDaysCard: View {
  @Binding var freeDays: FreeDays
  /// Aufgaben-Kategorien aus dem Formular.
  let categories: [TaskCategoryDef]
  /// Mail-Konten aus den abgerufenen Mails.
  let mailAccounts: [String]
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.tabyNow) private var nowEnv
  @State private var vacationFrom: Date?
  @State private var vacationTo: Date?
  @State private var vacationError: String?

  private var now: String { NowResolver.now(nowEnv) }
  private var today: String { LocalTime.datePart(now) }
  private var defaultDate: Date { LocalTime.parse(now) ?? .distantPast }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("Freie Tage")

      sectionTitle("Zusätzlich frei")
      PillToggle(title: "Gesetzliche Feiertage", isOn: $freeDays.holidays)
      if freeDays.holidays {
        HStack(spacing: 12) {
          Text("Bundesland").font(.system(size: 13)).foregroundStyle(Theme.text)
          Spacer(minLength: 0)
          regionPicker
        }
        .padding(.top, 6)
        let next = FreeDayLogic.nextHolidays(region: freeDays.region, today: today)
        if !next.isEmpty {
          Text("Als Nächstes: " + next.joined(separator: " · "))
            .font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.45))
            .padding(.top, 4)
        }
      }
      PillToggle(title: "Feierabend gilt auch an Arbeitstagen", isOn: $freeDays.afterHours)
        .padding(.top, 6)

      sectionTitle("Urlaub")
      VStack(alignment: .leading, spacing: 0) {
        ForEach(freeDays.vacations, id: \.self) { range in vacationRow(range) }
      }
      if !snapshot { addVacationForm }

      sectionTitle("An freien Tagen still")
      quietToggle("Arbeitsaufgaben ausblenden", "Kategorie Arbeit verschwindet aus Heute und der Notch", $freeDays.hideWorkTasks)
      quietToggle("Arbeitsmails nicht melden", "Mails aus den Arbeitskonten melden sich an freien Tagen nicht", $freeDays.muteWorkMail)
      quietToggle("Keine Nachfragen zu Überfälligem", "Lumi fragt an freien Tagen nicht nach überfälligen Aufgaben", $freeDays.noOverdueAsk)
      quietToggle("Arbeitskalender leiser", "Keine Meeting-Vorbereitung", $freeDays.quietWorkCalendar)
      quietToggle("Kein Tagesstart mit Arbeitsplan", "An freien Tagen startet Lumi den Tag ohne Arbeitsplan", $freeDays.noWorkDayStart)
      quietToggle("Notfall durchlassen", "Markierte Mails kommen trotzdem", $freeDays.letUrgentThrough)

      sectionTitle("Was ist Arbeit")
      Text("Aufgaben-Kategorien").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiary)
        .padding(.bottom, 4)
      WrapLayout(spacing: 6) {
        ForEach(categories) { c in
          ChoiceChip(text: c.name, symbol: c.symbol, selected: freeDays.workCategories.contains(c.id)) {
            toggle(&freeDays.workCategories, c.id)
          }
        }
      }
      Text("Mail-Konten").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiary)
        .padding(.top, 10).padding(.bottom, 4)
      if mailAccounts.isEmpty {
        Text("Noch keine Mail-Konten gefunden.").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      } else {
        WrapLayout(spacing: 6) {
          ForEach(mailAccounts, id: \.self) { account in
            ChoiceChip(text: account, selected: freeDays.workMailAccounts.contains(account)) {
              toggle(&freeDays.workMailAccounts, account)
            }
          }
        }
      }
    }
    .animation(Theme.spring, value: freeDays.holidays)
  }

  // MARK: Bausteine

  private func sectionTitle(_ text: String) -> some View {
    Text(text.uppercased())
      .font(.system(size: 10, weight: .semibold))
      .tracking(0.6)
      .foregroundStyle(Color.white.opacity(0.35))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, 22)
      .padding(.bottom, 4)
  }

  private func quietToggle(_ title: String, _ hint: String, _ isOn: Binding<Bool>) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      PillToggle(title: title, isOn: isOn)
      Text(hint)
        .font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.45))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 4)
    }
    .padding(.bottom, 6)
  }

  @ViewBuilder private var regionPicker: some View {
    let name = FreeDays.regions.first { $0.code == freeDays.region }?.name ?? freeDays.region
    let label = Text(name)
      .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
    if snapshot {
      label
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(Theme.capsule))
    } else {
      Menu {
        ForEach(FreeDays.regions.indices, id: \.self) { i in
          let region = FreeDays.regions[i]
          Button(region.name) { freeDays.region = region.code }
        }
      } label: {
        label
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
    }
  }

  private func vacationRow(_ range: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Text(FreeDayLogic.vacationLabel(range)).font(.system(size: 13)).foregroundStyle(Theme.text)
        Spacer(minLength: 0)
        Button {
          freeDays.vacations.removeAll { $0 == range }
        } label: {
          Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiary)
            .frame(width: 22, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Urlaub entfernen")
      }
      .padding(.vertical, 6)
      Rectangle().fill(Color.white.opacity(0.05)).frame(height: 0.5)
    }
  }

  private var addVacationForm: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Zeitraum hinzufügen").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiary)
      HStack(spacing: 8) {
        Text("von").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        DatePicker("Von", selection: Binding(get: { vacationFrom ?? defaultDate }, set: { vacationFrom = $0 }),
                   displayedComponents: .date)
          .labelsHidden()
        Text("bis").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        DatePicker("Bis", selection: Binding(get: { vacationTo ?? defaultDate }, set: { vacationTo = $0 }),
                   displayedComponents: .date)
          .labelsHidden()
        Button("Hinzufügen") { addVacation() }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Spacer(minLength: 0)
      }
      if let vacationError {
        Text(vacationError).font(.system(size: 11)).foregroundStyle(Theme.red)
      }
    }
    .padding(.vertical, 8)
  }

  // MARK: Aktionen

  /// Speichert "yyyy-MM-dd..yyyy-MM-dd"; ein Ende vor dem Anfang wird abgelehnt.
  private func addVacation() {
    let from = LocalTime.formatDate(vacationFrom ?? defaultDate)
    let to = LocalTime.formatDate(vacationTo ?? defaultDate)
    guard from <= to else {
      vacationError = "Das Ende liegt vor dem Anfang."
      return
    }
    let entry = "\(from)..\(to)"
    if !freeDays.vacations.contains(entry) {
      freeDays.vacations.append(entry)
      freeDays.vacations.sort()
    }
    vacationError = nil
  }

  private func toggle(_ list: inout [String], _ id: String) {
    if list.contains(id) { list.removeAll { $0 == id } } else { list.append(id) }
  }
}
