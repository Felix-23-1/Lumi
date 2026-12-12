// „Eingang wird Handlung“: gegen den echten Kern mit Test-Postfach, Test-Kalender und fester Uhr.
// Montag 2026-10-12 08:00; „Donnerstag 14 Uhr“ ist 2026-10-15T14:00.
import Foundation

enum InboxActionChecks {
  @MainActor private static func rig(_ messages: [MailMessage], bodies: [String: String] = [:]) async throws
    -> (svc: CoreServices, clock: ControllableClock, log: IntegrationEventLog, backend: FakeMailBackend) {
    let backend = FakeMailBackend(messages: messages, bodies: bodies)
    let clock = ControllableClock("2026-10-12T08:00")
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: clock, keyStore: InMemoryApiKeyStore(),
                                    systemNotifier: SinkNotifier(), plannerInterval: nil)
    opts.mailBackend = backend
    opts.appleIntelligence = false
    let svc = try CoreServices(options: opts)
    let log = IntegrationEventLog()
    svc.subscribe { log.record($0) }
    _ = await svc.updateSettings(SettingsPatch(mailEnabled: true), apiKey: nil)
    _ = await svc.refreshMail()
    return (svc, clock, log, backend)
  }

  private static func mail(_ id: String = "m1", subject: String = "Passt Donnerstag 14 Uhr?") -> MailMessage {
    MailMessage(id: id, senderName: "Lena Weber", senderAddress: "lena@example.com", subject: subject, date: "2026-10-12T07:30")
  }

  private static func settle() async {
    for _ in 0..<5 { await Task.yield() }
    try? await Task.sleep(nanoseconds: 50_000_000)
  }

  @MainActor private static func cards(_ log: IntegrationEventLog) -> [InboxProposal] {
    log.flashes.compactMap { InboxActionRules.proposal(in: $0) }
  }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Eingang → Handlung: Terminvorschlag, Kalender frei – Karte „Termin anlegen?“, Mail wird nicht gesendet") {
      let (svc, _, log, backend) = try await rig([mail()])
      await svc.inboxActionTick(flush: true)
      await settle()
      let p = try expectNotNil(cards(log).first, "keine Karte")
      try expectEqual(cards(log).count, 1)
      try expectEqual(p.start, "2026-10-15T14:00")
      try expect(!p.hasConflict, "Konflikt trotz freiem Kalender")
      let n = try expectNotNil(log.flashes.first, "kein Flash")
      try expectEqual(n.title, "Termin Do 14:00 anlegen?")
      try expect(n.body.hasPrefix("Frei."), "Karte nennt das Ergebnis: \(n.body)")
      try expect(backend.sent.isEmpty && backend.opened.isEmpty, "ohne Knopfdruck wird nichts gesendet oder geöffnet")
    },
    CheckCase("Eingang → Handlung: Konflikt – Karte nennt den Termin und die Ausweichzeit") {
      let (svc, _, log, _) = try await rig([mail()])
      let dentist = await svc.addEvent(AddEventRequest(event: NewEvent(title: "Zahnarzt", start: "2026-10-15T14:00", end: "2026-10-15T15:00")))
      if case .ok = dentist {} else { try expect(false, "Zahnarzt nicht angelegt: \(dentist)") }
      await svc.inboxActionTick(flush: true)
      await settle()
      let p = try expectNotNil(cards(log).first, "keine Karte")
      try expectEqual(p.conflictWith, "Zahnarzt")
      let buffer = svc.settings.bufferMinutes
      let expected = LocalTime.format(LocalTime.parse("2026-10-15T15:00")!.addingTimeInterval(TimeInterval(buffer * 60)))
      try expectEqual(p.altStart, expected, "erste freie Zeit nach Termin und Puffer")
      let n = try expectNotNil(log.flashes.first, "kein Flash")
      try expect(n.body.hasPrefix("Kollidiert mit Zahnarzt – frei wäre \(expected.suffix(5))"), "Karte: \(n.body)")
      try expectEqual(n.title, "Termin Do 14:00 kollidiert")
    },
    CheckCase("Eingang → Handlung: kein Doppel nach erneutem Takt, auch nach 31 Minuten nicht") {
      let (svc, clock, log, _) = try await rig([mail()])
      await svc.inboxActionTick(flush: true)
      await svc.inboxActionTick(flush: true)
      clock.set(LocalTime.parse("2026-10-12T08:31")!)
      await svc.inboxActionTick(flush: true)
      await settle()
      try expectEqual(cards(log).count, 1, "genau eine Karte")
    },
    CheckCase("Eingang → Handlung: im Fokus nichts, danach kommt die Karte einmal") {
      let (svc, clock, log, _) = try await rig([mail()])
      _ = await svc.startFocus(taskId: nil, minutes: 120)
      await svc.inboxActionTick(flush: true)
      await settle()
      try expectEqual(cards(log).count, 0, "im Fokus keine Karte")
      await svc.stopFocus()
      clock.set(LocalTime.parse("2026-10-12T09:00")!)
      svc.flushSuggestions()
      await svc.inboxActionTick(flush: true)
      await settle()
      try expectEqual(cards(log).count, 1, "nach dem Fokus genau eine Karte")
    },
    CheckCase("Eingang → Handlung: Mail ohne Termin, gelesene und alte Mails bleiben still") {
      let old = MailMessage(id: "old", senderName: "Lena Weber", senderAddress: "l@example.com", subject: "Passt Donnerstag 14 Uhr?",
                            date: "2026-10-09T07:30")
      let read = MailMessage(id: "read", senderName: "Lena Weber", senderAddress: "l@example.com", subject: "Passt Donnerstag 14 Uhr?",
                             date: "2026-10-12T07:30", read: true)
      let (svc, _, log, _) = try await rig([mail("plain", subject: "Danke für gestern"), old, read])
      await svc.inboxActionTick(flush: true)
      await settle()
      try expectEqual(cards(log).count, 0)
    },
    CheckCase("Eingang → Handlung: Termin steht nur im Text einer wichtigen Mail – Inhalt wird lokal gelesen") {
      let (svc, _, log, backend) = try await rig([mail("m1", subject: "Re: Treffen")], bodies: ["m1": "Passt Donnerstag 14 Uhr?"])
      await svc.inboxActionTick(flush: true)
      await settle()
      try expect(backend.calls.contains("body:m1"), "Inhalt einer wichtigen Mail nicht gelesen: \(backend.calls)")
      try expectEqual(cards(log).first?.start, "2026-10-15T14:00")
    },
    CheckCase("Eingang → Handlung: Nachfassen ab 24 Stunden, nicht früher, nur einmal je Nachricht") {
      let (svc, clock, log, _) = try await rig([])
      let early = InboxItem(id: "c1", kind: .waiting, channel: "Slack", title: "Anna", from: "Du", at: "2026-10-11T09:00")
      svc.followUpTick([early], flush: true)  // 23 Stunden
      await settle()
      try expectEqual(cards(log).count, 0, "vor 24 Stunden keine Karte")
      clock.set(LocalTime.parse("2026-10-12T09:00")!)
      svc.followUpTick([early], flush: true)
      svc.followUpTick([early], flush: true)
      await settle()
      let p = try expectNotNil(cards(log).first, "keine Karte nach 24 Stunden")
      try expectEqual(cards(log).count, 1)
      try expectEqual(p.kind, .followUp)
      try expectEqual(log.flashes.first?.title, "Nachfassen bei Anna?")
      clock.set(LocalTime.parse("2026-10-12T10:00")!)
      svc.followUpTick([early], flush: true)
      await settle()
      try expectEqual(cards(log).count, 1, "kein Doppel")
    },
    CheckCase("Eingang → Handlung: Karte überlebt die Kodierung in der Benachrichtigung") {
      var p = InboxActionRules.followUp(InboxItem(id: "c\"1", kind: .waiting, channel: "Slack", title: "Anna \"A\"", from: "Du", at: "x"))
      try expectEqual(InboxActionRules.proposal(in: InboxActionRules.note(p, waitingHours: 30)), p)
      p.kind = .event; p.start = "2026-10-15T14:00"; p.conflictWith = "Z"
      try expectEqual(InboxActionRules.proposal(in: InboxActionRules.note(p)), p)
      try expect(InboxActionRules.proposal(in: TabyNotification(title: "t", body: "b", taskId: "t1")) == nil, "Aufgaben-Karte ist keine Eingangs-Karte")
    },
  ] }
}
