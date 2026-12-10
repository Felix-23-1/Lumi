// Was die Kalender-Übersicht zeigt (Mockup kalender-anzeige.html): Inhalte und einzelne Kalender.
// Gespeichert als ausgeblendete Schlüssel in `TabySettings.overviewHidden`; Menü „Anzeigen“ und Einstellungen teilen sich den Block.
import SwiftUI
import TabyCore

enum OverviewShow {
  static let items: [(key: String, title: String)] = [
    ("events", "Termine"), ("tasks", "Aufgaben mit Datum"), ("doneTasks", "Erledigte Aufgaben"), ("free", "Freie Zeit"),
  ]

  static func calendarKey(_ sourceId: String) -> String { "cal:" + sourceId }

  static func shows(_ key: String, hidden: [String]) -> Bool { !hidden.contains(key) }

  static func toggle(_ key: String, hidden: [String]) -> [String] {
    hidden.contains(key) ? hidden.filter { $0 != key } : hidden + [key]
  }

  /// Termine, die die Übersicht zeigt: Inhalt „Termine“ an und ihr Kalender nicht ausgeblendet.
  static func events(_ events: [CalendarEvent], hidden: [String]) -> [CalendarEvent] {
    guard shows("events", hidden: hidden) else { return [] }
    return events.filter { shows(calendarKey($0.sourceId), hidden: hidden) }
  }

  /// Aufgaben mit Fälligkeit; erledigte nur, wenn eingeschaltet.
  static func tasks(_ tasks: [TabyTask], hidden: [String]) -> [TabyTask] {
    guard shows("tasks", hidden: hidden) else { return [] }
    let done = shows("doneTasks", hidden: hidden)
    return tasks.filter { $0.due != nil && (done || !$0.done) }
  }
}

/// Schalter „Zeigen“ und „Kalender“; jeder Schalter speichert sofort über `onChange`.
struct OverviewShowToggles: View {
  let hidden: [String]
  let sources: [CalendarSourceConfig]
  let onChange: ([String]) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      RuhigCap(text: "Zeigen").padding(.bottom, 2)
      ForEach(OverviewShow.items, id: \.key) { item in
        toggle(item.title, key: item.key)
          .disabled(item.key == "doneTasks" && !OverviewShow.shows("tasks", hidden: hidden))
      }
      let enabled = sources.filter(\.enabled)
      if enabled.count > 1 {
        RuhigCap(text: "Kalender").padding(.top, 10).padding(.bottom, 2)
        ForEach(enabled) { s in
          toggle(SettingsLogic.sourceDetail(s).isEmpty ? s.kind.germanName : "\(s.kind.germanName) · \(SettingsLogic.sourceDetail(s))",
                 key: OverviewShow.calendarKey(s.id))
        }
      }
    }
  }

  private func toggle(_ title: String, key: String) -> some View {
    PillToggle(title: title, isOn: Binding(
      get: { OverviewShow.shows(key, hidden: hidden) },
      set: { _ in onChange(OverviewShow.toggle(key, hidden: hidden)) }))
  }
}
