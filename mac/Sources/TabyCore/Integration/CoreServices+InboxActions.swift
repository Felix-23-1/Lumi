// „Eingang wird Handlung“: neue wichtige Mails mit Terminvorschlag und wartende Chats werden im Takt
// erkannt und als Karte über den gemeinsamen Vorschlags-Kanal gezeigt (Rangfolge, Drosselung, Ruhe im Fokus).
// Mail-Inhalt wird nur für als wichtig eingestufte Mails gelesen und nur lokal ausgewertet (EventDetector).
// Gehandelt wird nie von selbst: die Karte bietet Anlegen / Antwort entwerfen / Später an.
import Foundation

extension CoreServices {
  /// Neue Mails: nur die der letzten 24 Stunden.
  static let inboxActionMailHours = 24
  /// Höchstens so viele Mail-Inhalte je Takt (Apple Mail ist langsam).
  static let inboxActionBodyReads = 3
  /// Nachfassen: ab 24 h Wartezeit (InboxRules.waitAfter), nur bis 3 Tage, damit alte Chats nicht auf einmal kommen.
  static let followUpMaxHours = 72

  func inboxActionTick(flush: Bool = false) async {
    guard !p4.inboxActionRunning else { return }
    p4.inboxActionRunning = true
    defer { p4.inboxActionRunning = false }
    await mailEventTick(flush: flush)
    followUpTick(await inboxItems(), flush: flush)
  }

  func mailEventTick(flush: Bool) async {
    let s = settings
    guard s.mailEnabled, let overview = mailCache, overview.error == nil else { return }
    let now = clock.now()
    let nowS = LocalTime.format(now)
    let since = LocalTime.format(now.addingTimeInterval(-TimeInterval(Self.inboxActionMailHours) * 3600))
    var reads = 0
    for m in overview.messages where !m.read && m.category != .newsletter && m.date >= since
      && !p4.scannedMails.contains(m.id) {
      var text = m.subject
      if m.category == .important {
        guard reads < Self.inboxActionBodyReads else { continue }
        reads += 1
        if let body = try? await mailBackend.body(id: m.id) { text += "\n" + String(body.prefix(2000)) }
      }
      p4.scannedMails.insert(m.id)
      guard let detected = EventDetector.detect(text, now: now), let begin = LocalTime.parse(detected.start) else { continue }
      let day = LocalTime.datePart(detected.start)
      let events = await calendarAccess.listAllEvents(from: day, to: StoreDates.shiftDateOnly(day, InboxActionRules.searchDays)).events
      let p = InboxActionRules.eventProposal(mail: m, detected: detected, events: events, bufferMinutes: s.bufferMinutes, now: nowS)
      let note = InboxActionRules.note(p)
      suggest(Suggestion(kind: .importantMail, key: "inboxact:event:\(m.id)", rememberAsked: true, createdAt: now,
                         validUntil: begin) { [weak self] in self?.emit(.flash(note)) }, flush: flush)
    }
  }

  /// Chats, die seit 24 h auf Antwort warten: „Nachfassen?“. Je Chat und letzter Nachricht nur einmal.
  func followUpTick(_ items: [InboxItem], flush: Bool) {
    let now = clock.now()
    for i in items where i.kind == .waiting {
      guard let at = LocalTime.parse(i.at) else { continue }
      let hours = Int(now.timeIntervalSince(at) / 3600)
      guard hours >= Int(InboxRules.waitAfter / 3600), hours <= Self.followUpMaxHours else { continue }
      let note = InboxActionRules.note(InboxActionRules.followUp(i), waitingHours: hours)
      suggest(Suggestion(kind: .other, key: "inboxact:follow:\(i.id):\(i.at)", rememberAsked: true, createdAt: now,
                         validUntil: now.addingTimeInterval(24 * 3600)) { [weak self] in self?.emit(.flash(note)) }, flush: flush)
    }
  }
}
