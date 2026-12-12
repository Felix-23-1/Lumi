// „Eingang wird Handlung“: aus einer Mail mit Terminvorschlag oder einem Chat, der seit 24 h wartet,
// wird eine Karte mit fertigem Ergebnis (Termin frei / Konflikt mit Ausweichzeit / Nachfassen).
// Reine Regeln, ohne Modell: Uhr und Termine kommen von außen, die Konfliktprüfung ist `findConflicts`.
// Angelegt oder geantwortet wird erst nach einem Knopfdruck des Nutzers.
import Foundation

public struct InboxProposal: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable { case event, followUp }
  public var kind: Kind
  /// Mail- oder Chat-Kennung (für „Antwort entwerfen“).
  public var itemId: String
  /// "Mail", "Slack", "Element" ...
  public var channel: String
  /// Terminname bzw. Chat-Titel.
  public var title: String
  public var start: String?
  public var end: String?
  /// Titel des Termins, mit dem der Wunschtermin kollidiert.
  public var conflictWith: String?
  /// Ausweichzeit (frei laut Kalender, mit Puffer).
  public var altStart: String?
  public var altEnd: String?
  /// Kurzer Hinweis für die Notizen des Termins („Mail von …“).
  public var note: String?

  public init(kind: Kind, itemId: String, channel: String, title: String, start: String? = nil, end: String? = nil,
              conflictWith: String? = nil, altStart: String? = nil, altEnd: String? = nil, note: String? = nil) {
    self.kind = kind; self.itemId = itemId; self.channel = channel; self.title = title; self.start = start; self.end = end
    self.conflictWith = conflictWith; self.altStart = altStart; self.altEnd = altEnd; self.note = note
  }

  public var hasConflict: Bool { conflictWith != nil }
}

public enum InboxActionRules {
  static let marker = "inbox:"
  /// Eine Ausweichzeit wird höchstens so viele Tage voraus gesucht.
  static let searchDays = 4

  /// Karte erkennt man an `taskId` (Verträge bleiben unverändert); alle Task-Knöpfe fallen dafür weg.
  public static func isProposal(_ taskId: String?) -> Bool { taskId?.hasPrefix(marker) == true || PostponeNudge.isCard(taskId) }

  public static func proposal(in n: TabyNotification?) -> InboxProposal? {
    guard let id = n?.taskId, isProposal(id), let data = id.dropFirst(marker.count).data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(InboxProposal.self, from: data)
  }

  /// Kurzform "Do 14:00".
  public static func label(_ iso: String) -> String {
    EventDetector.chipLabel(.init(title: "", start: iso, end: iso, durationMinutes: 0))
  }

  /// Name des Termins: ein brauchbarer Rest aus dem Text, sonst „Termin mit <Absender>“.
  static func eventTitle(_ detected: EventDetector.DetectedEvent, sender: String) -> String {
    let words = detected.title.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) }
    if words.count >= 2, !detected.title.contains("?") { return detected.title }
    return sender.isEmpty ? "Termin" : "Termin mit \(sender)"
  }

  /// Prüft den erkannten Termin gegen den Kalender und sucht bei Konflikt die nächste freie Zeit.
  public static func eventProposal(mail: MailMessage, detected: EventDetector.DetectedEvent, events: [CalendarEvent],
                                   bufferMinutes: Int, now: String, dayStart: String = "08:00",
                                   dayEnd: String = "20:00") -> InboxProposal {
    let sender = mail.senderName.isEmpty ? mail.senderAddress : mail.senderName
    var p = InboxProposal(kind: .event, itemId: mail.id, channel: "Mail", title: eventTitle(detected, sender: sender),
                          start: detected.start, end: detected.end, note: "Mail von \(sender)")
    let wish = NewEvent(title: p.title, start: detected.start, end: detected.end)
    guard let hit = findConflicts(wish, events, bufferMinutes: bufferMinutes).first else { return p }
    p.conflictWith = hit.with.title
    let day = LocalTime.datePart(detected.start)
    let slots = FreeTime.slots(events: events, from: day, to: StoreDates.shiftDateOnly(day, searchDays),
                               durationMinutes: detected.durationMinutes, dayStart: dayStart, dayEnd: dayEnd,
                               bufferMinutes: bufferMinutes, now: now)
    if let s = slots.first(where: { $0.start >= detected.start }) {
      p.altStart = s.start
      p.altEnd = LocalTime.parse(s.start).map { LocalTime.format($0.addingTimeInterval(TimeInterval(detected.durationMinutes * 60))) }
    }
    return p
  }

  public static func followUp(_ item: InboxItem) -> InboxProposal {
    InboxProposal(kind: .followUp, itemId: item.id, channel: item.channel, title: item.title)
  }

  /// Karte der Insel; die Daten für die Knöpfe hängen in `taskId`.
  public static func note(_ p: InboxProposal, waitingHours: Int = 0) -> TabyNotification {
    let json = (try? JSONEncoder().encode(p)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    let id = marker + json
    switch p.kind {
    case .followUp:
      let days = waitingHours / 24
      let since = days >= 2 ? "seit \(days) Tagen" : "seit gestern"
      return TabyNotification(title: "Nachfassen bei \(p.title)?", body: "\(p.channel) · keine Antwort \(since)", taskId: id)
    case .event:
      let when = label(p.start ?? "")
      guard let other = p.conflictWith else {
        return TabyNotification(title: "Termin \(when) anlegen?", body: "Frei. · \(p.note ?? p.title)", taskId: id)
      }
      let tail: String
      if let alt = p.altStart {
        let sameDay = LocalTime.datePart(alt) == LocalTime.datePart(p.start ?? "")
        tail = "frei wäre \(sameDay ? String(alt.suffix(5)) : label(alt))"
      } else {
        tail = "in den nächsten Tagen ist nichts frei"
      }
      return TabyNotification(title: "Termin \(when) kollidiert", body: "Kollidiert mit \(other) – \(tail)", taskId: id)
    }
  }
}
