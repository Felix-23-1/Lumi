// Tagesstatus oben in der Seitenspalte der offenen Insel. Die Logik ist rein (bekommt `now`); die Reihenfolge
// folgt `StatusRules.indicator`: Freigabe > Denken > Fokus > Timer > Aufgaben > ruhig.
import SwiftUI
import TabyCore

/// Was der Tagesstatus zeigt. Die Texte entstehen in `line1`/`line2`, das Symbol in `glyph`.
enum SidebarStatus: Equatable {
  struct Upcoming: Equatable {
    let time: String
    let title: String
  }

  case attention
  case thinking
  /// Laufender Fokus: Restsekunden und aufgerundete Restminuten.
  case focus(title: String, left: Int, minutesLeft: Int)
  /// Nächster laufender Timer: Restsekunden und Bezeichnung.
  case timer(label: String, left: Int)
  /// Überfällige, Anzahl aller offenen (überfällig + heute), nächster Termin "HH:mm".
  case overdue(overdue: Int, open: Int, nextTime: String?)
  /// Nur heutige Aufgaben; nächster Termin "HH:mm".
  case count(Int, nextTime: String?)
  /// Nichts offen; Termin morgen, falls vorhanden.
  case calm(tomorrow: Upcoming?)

  enum Glyph: Equatable {
    case dot
    case dots
    case check
    case text(String)
  }

  static func make(state: AppState?, agentPending: Bool, isThinking: Bool, now: Date) -> SidebarStatus {
    if agentPending { return .attention }
    if isThinking { return .thinking }
    if let f = state?.focus {
      let left = FocusClock.remaining(f, now: now)
      return .focus(title: f.title, left: left, minutesLeft: (left + 59) / 60)
    }
    if let hit = StatusRules.nearestTimerEntry(state?.timers ?? [], now: now) {
      let label = hit.timer.label.trimmingCharacters(in: .whitespaces)
      return .timer(label: label.isEmpty ? "Timer" : label, left: hit.left)
    }
    guard let st = state else { return .calm(tomorrow: nil) }
    let o = st.overview.forDisplay(settings: st.settings, now: LocalTime.format(now))
    let open = o.overdueTasks.count + o.todayTasks.count
    let nextTime = nextEventTime(o.eventsToday, now: now)
    if !o.overdueTasks.isEmpty { return .overdue(overdue: o.overdueTasks.count, open: open, nextTime: nextTime) }
    if !o.todayTasks.isEmpty { return .count(o.todayTasks.count, nextTime: nextTime) }
    return .calm(tomorrow: tomorrowEvent(o.eventsUpcoming, now: now))
  }

  /// "HH:mm" des frühesten zeitgebundenen Termins heute, der nach `now` beginnt.
  static func nextEventTime(_ events: [CalendarEvent], now: Date) -> String? {
    events.filter { !$0.allDay }
      .compactMap { e in LocalTime.parse(e.start).map { (event: e, at: $0) } }
      .filter { $0.at > now }
      .min { $0.at < $1.at }
      .map { clock($0.event.start) }
  }

  /// Frühester zeitgebundener Termin morgen (ganztägige ignorieren).
  static func tomorrowEvent(_ events: [CalendarEvent], now: Date) -> Upcoming? {
    let cal = LocalTime.calendar
    guard let day = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) else { return nil }
    let key = LocalTime.formatDate(day)
    guard let e = events.filter({ !$0.allDay && $0.start.hasPrefix(key) }).min(by: { $0.start < $1.start })
    else { return nil }
    return Upcoming(time: clock(e.start), title: e.title)
  }

  /// "HH:mm" aus "YYYY-MM-DDTHH:mm".
  static func clock(_ start: String) -> String { String(start.dropFirst(11).prefix(5)) }

  /// "m:ss" für Timer.
  static func minSec(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return String(format: "%d:%02d", s / 60, s % 60)
  }

  var glyph: Glyph {
    switch self {
    case .attention: .dot
    case .thinking: .dots
    case let .focus(_, left, _): .text(FocusClock.format(left))
    case let .timer(_, left): .text(SidebarStatus.minSec(left))
    case let .overdue(_, open, _): .text("\(open)")
    case let .count(n, _): .text("\(n)")
    case .calm: .check
    }
  }

  /// Warnfarbe: nur überfällige Aufgaben.
  var isWarning: Bool {
    if case .overdue = self { return true }
    return false
  }

  var line1: String {
    switch self {
    case .attention: "Agent wartet"
    case .thinking: "Lumi denkt …"
    case let .focus(_, _, minutesLeft): "Fokus · noch \(minutesLeft) Min"
    case let .timer(_, left): "Timer · \(SidebarStatus.minSec(left))"
    case let .overdue(overdue, _, _): "\(overdue) überfällig"
    case let .count(n, _): n == 1 ? "1 Aufgabe heute" : "\(n) Aufgaben heute"
    case .calm: "Alles frei für heute"
    }
  }

  var line2: String {
    switch self {
    case .attention: "Befehl freigeben"
    case .thinking: "Antwort kommt im Chat"
    case let .focus(title, _, _): title
    case let .timer(label, _): label
    case let .overdue(_, open, nextTime): "\(open) offen" + (nextTime.map { " · Termin \($0)" } ?? "")
    case let .count(_, nextTime): nextTime.map { "Nächster Termin \($0)" } ?? "Keine Termine mehr"
    case let .calm(tomorrow): tomorrow.map { "Morgen \($0.time) \($0.title)" } ?? "Genieß den Tag"
    }
  }

  /// Ziel-Reiter beim Klick.
  var target: TabyTab {
    switch self {
    case .attention: .agents
    case .thinking: .chat
    case .focus, .overdue, .count: .tasks
    case .timer, .calm: .today
    }
  }
}

/// Kopfzeile der Seitenspalte: schmal nur das Symbol, aufgeklappt zwei Zeilen. Höhe 34 pt.
struct SidebarStatusView: View {
  let status: SidebarStatus
  let expanded: Bool
  let action: (TabyTab) -> Void

  var body: some View {
    Button {
      action(status.target)
    } label: {
      HStack(spacing: 12) {
        // Wie `navItem` in IslandView: Symbol 28 pt breit, 12 pt Abstand.
        glyphView
          .frame(width: 28, height: 28)
        VStack(alignment: .leading, spacing: 0) {
          Text(status.line1)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
          Text(status.line2)
            .font(.system(size: 11))
            .foregroundStyle(Theme.tertiary)
            .lineLimit(1)
        }
        .opacity(expanded ? 1 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
      }
      .padding(.horizontal, 12)
      .frame(height: 34)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Tagesstatus: \(status.line1), \(status.line2)")
    .help(status.line1 + ", " + status.line2)
  }

  @ViewBuilder private var glyphView: some View {
    switch status.glyph {
    case .dot:
      Circle().fill(Theme.accent).frame(width: 7, height: 7)
    case .dots:
      ThinkingDots()
    case .check:
      Image(systemName: "checkmark")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.accent)
    case let .text(s):
      Text(s)
        .font(.system(size: 12, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(glyphColor)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
  }

  private var glyphColor: Color {
    if status.isWarning { return Theme.warn }
    switch status {
    case .focus: return Theme.accent
    default: return Theme.secondary
    }
  }
}

/// Drei Punkte für "Lumi denkt". Ohne Bewegung bei Reduce Motion.
private struct ThinkingDots: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var on = false

  var body: some View {
    HStack(spacing: 3) {
      ForEach(0..<3, id: \.self) { i in
        Circle()
          .fill(Theme.tertiary)
          .frame(width: 4, height: 4)
          .opacity(reduceMotion ? 0.7 : (on ? 1 : 0.3))
          .animation(reduceMotion ? nil : .easeInOut(duration: 0.5).repeatForever(autoreverses: true).delay(Double(i) * 0.15),
                     value: on)
      }
    }
    .onAppear { if !reduceMotion { on = true } }
  }
}
