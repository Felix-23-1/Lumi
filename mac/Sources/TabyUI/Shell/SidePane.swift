// Ruhige Seitenspalte: Das eine Feld der Insel wird breiter, wenn der Reiter Platz braucht
// (Kalender, Agenten). Offene Zeilen direkt auf Schwarz, ohne Rahmen und ohne Kachel.
import SwiftUI
import TabyCore

/// Reine Regeln der Seitenspalte (ohne Fenster prüfbar).
enum SidePane {
  /// Braucht dieser Reiter gerade die Seitenspalte?
  static func wants(_ tab: TabyTab, state: AppState?) -> Bool {
    switch tab {
    case .calendar, .agents: true
    default: false
    }
  }

  /// Frühester Termin ab `now` (lokal "YYYY-MM-DDTHH:mm"; Textvergleich genügt für dieses Format).
  static func nextEvent(_ events: [CalendarEvent], now: String) -> CalendarEvent? {
    events.filter { $0.start >= now }.min { $0.start < $1.start }
  }

  /// Uhrzeit "HH:mm" eines Termins, ganztägig als Wort.
  static func eventTime(_ e: CalendarEvent) -> String {
    e.allDay ? "ganztägig" : String(e.start.suffix(5))
  }
}

/// Inhalt der Seitenspalte; Breite und Höhe setzt die Insel (`IslandMetrics.sidePaneWidth`).
struct SidePaneView: View {
  let tab: TabyTab
  let state: AppState?
  @Environment(\.tabyNow) private var nowEnv

  var body: some View {
    Group {
      switch tab {
      case .agents: AgentControlPanel(chat: AgentChatState.shared,
                                      run: AgentChatLogic.selected(state?.agentRuns ?? [], chat: AgentChatState.shared))
      default: calendarColumn
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .padding(.top, Theme.pad + 4)
  }

  // MARK: Kalender

  private var calendarColumn: some View {
    let o = state?.overview ?? .empty
    let now = NowResolver.now(nowEnv)
    return VStack(alignment: .leading, spacing: 10) {
      heading("Im Blick")
      VStack(alignment: .leading, spacing: 6) {
        if o.eventsToday.isEmpty {
          Text("Heute keine Termine").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        } else {
          if let next = SidePane.nextEvent(o.eventsToday, now: now) {
            HStack(spacing: 8) {
              Text(SidePane.eventTime(next)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.tertiary)
              Text(next.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
          }
          Text(o.eventsToday.count == 1 ? "1 Termin heute" : "\(o.eventsToday.count) Termine heute")
            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        conflictLine(count: o.conflicts.count)
      }
      if !o.eventsUpcoming.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          Text("Demnächst").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          ForEach(o.eventsUpcoming.prefix(3)) { e in
            HStack(spacing: 8) {
              Text(SidePane.eventTime(e)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.tertiary)
              Text(e.title).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
          }
        }
      }
    }
  }

  private func conflictLine(count: Int) -> some View {
    HStack(spacing: 8) {
      Circle().fill(count > 0 ? Theme.amber : Theme.green).frame(width: 7, height: 7)
      Text(count == 1 ? "1 Konflikt" : count > 1 ? "\(count) Konflikte" : "Keine Konflikte")
        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
    }
    .accessibilityElement(children: .combine)
  }

  private func heading(_ title: String) -> some View {
    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
  }
}
