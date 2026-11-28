// Ruhige Seitenspalte: Das eine Feld der Insel wird breiter, wenn der Reiter Platz braucht
// (Kalender, Mail). Offene Zeilen direkt auf Schwarz, ohne Rahmen und ohne Kachel.
import SwiftUI
import TabyCore

/// Reine Regeln der Seitenspalte (ohne Fenster prüfbar).
enum SidePane {
  /// Braucht dieser Reiter gerade die Seitenspalte?
  static func wants(_ tab: TabyTab, state: AppState?) -> Bool {
    switch tab {
    case .calendar, .agents: true
    case .mail: state?.settings.mailEnabled == true && state?.mail?.messages.isEmpty == false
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

  /// Bis zu 4 ungelesene Nachrichten: markierte zuerst, dann neueste.
  static func mailHighlights(_ messages: [MailMessage]) -> [MailMessage] {
    Array(messages.filter { !$0.read }.sorted { $0.flagged != $1.flagged ? $0.flagged : $0.date > $1.date }.prefix(4))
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
      case .mail: mailColumn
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

  // MARK: Mail

  private var mailColumn: some View {
    let mail = state?.mail
    let items = SidePane.mailHighlights(mail?.messages ?? [])
    return VStack(alignment: .leading, spacing: 10) {
      heading("Wichtig")
      if items.isEmpty {
        Text("Alles gelesen").font(.system(size: 12)).foregroundStyle(Theme.secondary)
      } else {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(items) { m in
            HStack(alignment: .top, spacing: 8) {
              Circle().fill(m.flagged ? Theme.amber : Color.clear).frame(width: 6, height: 6).padding(.top, 5)
              VStack(alignment: .leading, spacing: 2) {
                Text(m.senderName).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.text).lineLimit(1)
                Text(m.subject).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
              }
            }
            .accessibilityElement(children: .combine)
          }
        }
        Text("\(mail?.unread ?? 0) ungelesen").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
    }
  }

  private func heading(_ title: String) -> some View {
    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
  }
}
