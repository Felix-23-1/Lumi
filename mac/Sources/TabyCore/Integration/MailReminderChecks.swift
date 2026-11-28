// Mail-Erinnerung: Lumi meldet sich alle 2 Stunden, solange ungelesene Mails offen sind.
// Gegen den echten Kern mit einem Test-Postfach (FakeMailBackend) und einer steuerbaren Uhr.
import Foundation

enum MailReminderChecks {
  @MainActor private static func rig(_ messages: [MailMessage]) throws
    -> (svc: CoreServices, clock: ControllableClock, log: IntegrationEventLog, backend: FakeMailBackend) {
    let backend = FakeMailBackend(messages: messages)
    let clock = ControllableClock("2026-10-12T08:00")
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: clock,
                                    keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(),
                                    plannerInterval: nil)
    opts.mailBackend = backend
    opts.appleIntelligence = false
    let svc = try CoreServices(options: opts)
    let log = IntegrationEventLog()
    svc.subscribe { log.record($0) }
    return (svc, clock, log, backend)
  }

  private static func mail(_ id: String, read: Bool = false) -> MailMessage {
    MailMessage(id: id, senderName: "Lena Weber", senderAddress: "lena@example.com", subject: "Betreff \(id)",
                date: "2026-10-12T07:30", read: read)
  }

  private static func goTo(_ clock: ControllableClock, _ iso: String) throws {
    clock.set(try expectNotNil(LocalTime.parse(iso), "ungültige Zeit \(iso)"))
  }

  /// Lässt `Task { @MainActor }`-Zustellungen (z. B. `.flash`) durchlaufen.
  private static func settle() async {
    for _ in 0..<5 { await Task.yield() }
    try? await Task.sleep(nanoseconds: 50_000_000)
  }

  @MainActor private static func reminders(_ log: IntegrationEventLog) -> [TabyNotification] {
    log.flashes.filter(\.mailReminder)
  }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Mail-Erinnerung: erste Sichtung startet nur die Uhr, nach 2 Stunden kommt genau eine Karte") {
      let (svc, clock, log, _) = try rig([mail("m1"), mail("m2")])
      _ = await svc.updateSettings(SettingsPatch(mailEnabled: true), apiKey: nil)
      _ = await svc.refreshMail()
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 0, "beim ersten Mal keine Karte (das Briefing nennt die Mails)")
      try goTo(clock, "2026-10-12T09:59")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 0, "nach 1 h 59 min noch nicht")
      try goTo(clock, "2026-10-12T10:00")
      svc.mailReminderTick()
      await settle()
      let first = reminders(log)
      try expectEqual(first.count, 1, "nach 2 Stunden eine Karte")
      try expectEqual(first.first?.title, "Du hast 2 ungelesene Mails offen", "Titel nennt die Zahl")
      try expect((first.first?.body ?? "").contains("Sollen wir sie durchgehen?"), "Karte fragt nach")
      try expectEqual(first.first?.taskId, nil, "keine Aufgaben-Knöpfe")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 1, "direkt danach keine zweite")
      try goTo(clock, "2026-10-12T12:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 2, "weitere 2 Stunden später die nächste")
    },
    CheckCase("Mail-Erinnerung: eine einzelne Mail steht in der Einzahl") {
      let (svc, clock, log, _) = try rig([mail("m1")])
      _ = await svc.updateSettings(SettingsPatch(mailEnabled: true), apiKey: nil)
      _ = await svc.refreshMail()
      svc.mailReminderTick()
      try goTo(clock, "2026-10-12T10:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).first?.title, "Du hast 1 ungelesene Mail offen", "Einzahl")
    },
    CheckCase("Mail-Erinnerung: keine ungelesenen Mails, keine Karte; danach fängt die Uhr bei null an") {
      let (svc, clock, log, backend) = try rig([mail("m1", read: true)])
      _ = await svc.updateSettings(SettingsPatch(mailEnabled: true), apiKey: nil)
      _ = await svc.refreshMail()
      svc.mailReminderTick()
      try goTo(clock, "2026-10-12T11:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 0, "alles gelesen: keine Karte")
      _ = backend  // Postfach bleibt unverändert; neue ungelesene Mail kommt über refreshMail
      let (svc2, clock2, log2, _) = try rig([mail("n1")])
      _ = await svc2.updateSettings(SettingsPatch(mailEnabled: true), apiKey: nil)
      _ = await svc2.refreshMail()
      svc2.mailReminderTick()  // Uhr startet
      try goTo(clock2, "2026-10-12T09:00")
      svc2.mailReminderTick()
      await settle()
      try expectEqual(reminders(log2).count, 0, "nach 1 Stunde noch nicht")
    },
    CheckCase("Mail-Erinnerung: der Schalter „Alle 2 Stunden erinnern“ aus = keine Karte, wieder an = Uhr startet neu") {
      let (svc, clock, log, _) = try rig([mail("m1")])
      _ = await svc.updateSettings(SettingsPatch(mailEnabled: true, mailReminder: false), apiKey: nil)
      try expectEqual(svc.settings.mailReminder, false, "Schalter wird gespeichert")
      _ = await svc.refreshMail()
      svc.mailReminderTick()
      try goTo(clock, "2026-10-12T11:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 0, "aus: auch nach Stunden keine Karte")
      _ = await svc.updateSettings(SettingsPatch(mailReminder: true), apiKey: nil)
      try expectEqual(svc.settings.mailReminder, true, "wieder an")
      svc.mailReminderTick()  // startet die Uhr neu
      try goTo(clock, "2026-10-12T12:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 0, "nach dem Einschalten erst nach 2 Stunden")
      try goTo(clock, "2026-10-12T13:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 1, "dann kommt sie")
    },
    CheckCase("Mail-Erinnerung: neue Installation hat die Erinnerung an") {
      try expectEqual(TabySettings.defaults.mailReminder, true, "Standard an")
    },
    CheckCase("Mail-Erinnerung: bei ausgeschalteter Mail oder Abruffehler bleibt es still") {
      let (svc, clock, log, backend) = try rig([mail("m1")])
      svc.mailReminderTick()  // Mail aus, kein Cache
      try goTo(clock, "2026-10-12T11:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 0, "Mail aus: keine Karte")
      _ = await svc.updateSettings(SettingsPatch(mailEnabled: true), apiKey: nil)
      backend.fail(.accessDenied)
      _ = await svc.refreshMail()
      svc.mailReminderTick()
      try goTo(clock, "2026-10-12T14:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 0, "Abruffehler: keine Karte")
    },
    CheckCase("Mail-Erinnerung: die Karte trägt das Kennzeichen, der Chat-Auftrag ist nicht leer") {
      let n = TabyNotification(title: "t", body: "b", mailReminder: true)
      try expect(n.mailReminder, "mailReminder gesetzt")
      try expect(!TabyNotification(title: "t", body: "b").mailReminder, "Standard: aus")
      try expect(CoreServices.mailReviewPrompt.contains("ungelesene Mails"), "Prompt nennt die Mails")
    },
    CheckCase("Mail-Erinnerung: Abruffehler setzt die Uhr nicht zurück, die Karte kommt nach dem Fehler") {
      let (svc, clock, log, backend) = try rig([mail("m1")])
      _ = await svc.updateSettings(SettingsPatch(mailEnabled: true), apiKey: nil)
      _ = await svc.refreshMail()
      svc.mailReminderTick()  // Uhr startet um 08:00
      backend.fail(.accessDenied)
      _ = await svc.refreshMail()
      try goTo(clock, "2026-10-12T09:30")
      svc.mailReminderTick()  // Abruffehler: Uhr bleibt bei 08:00
      await settle()
      try expectEqual(reminders(log).count, 0, "Abruffehler: keine Karte")
      backend.fail(nil)
      _ = await svc.refreshMail()
      try goTo(clock, "2026-10-12T10:00")
      svc.mailReminderTick()  // zwei Stunden nach 08:00: Karte
      await settle()
      try expectEqual(reminders(log).count, 1, "nach dem Fehler kommt die Karte zur gewohnten Zeit")
    },
    CheckCase("Mail-Erinnerung: während Fokus keine Karte, die Uhr zählt nicht weiter") {
      let (svc, clock, log, _) = try rig([mail("m1")])
      _ = await svc.updateSettings(SettingsPatch(mailEnabled: true), apiKey: nil)
      _ = await svc.refreshMail()
      svc.mailReminderTick()  // Uhr startet um 08:00
      try goTo(clock, "2026-10-12T08:30")
      _ = await svc.startFocus(taskId: nil, minutes: 180)
      try goTo(clock, "2026-10-12T10:05")
      svc.mailReminderTick()  // Fokus läuft: keine Karte
      await settle()
      try expectEqual(reminders(log).count, 0, "während Fokus keine Karte")
      await svc.stopFocus()
      svc.mailReminderTick()  // Fokus vorbei, 2 Stunden seit 08:00 überschritten: die Karte kommt jetzt
      await settle()
      try expectEqual(reminders(log).count, 1, "im ersten freien Takt nach dem Fokus kommt die Karte")
    },
    CheckCase("Rückfrage: überfällige Aufgabe kommt als Karte, älteste zuerst, höchstens alle 3 Stunden, nie zweimal am Tag") {
      let (svc, clock, log, _) = try rig([])
      _ = try svc.store.tasks.add(title: "Steuer", due: "2026-10-09")
      _ = try svc.store.tasks.add(title: "Zahnarzt", due: "2026-10-11")
      _ = try svc.store.tasks.add(title: "Zukunft", due: "2026-10-20")
      try goTo(clock, "2026-10-12T10:00")
      svc.overdueAskTick()
      await settle()
      let asks = { log.flashes.filter { $0.taskId != nil && $0.title.contains("überfällig") } }
      try expectEqual(asks().count, 1)
      try expectEqual(asks().first?.title, "„Steuer“ ist seit 3 Tagen überfällig")
      svc.overdueAskTick()
      await settle()
      try expectEqual(asks().count, 1, "innerhalb von 3 Stunden keine zweite Frage")
      try goTo(clock, "2026-10-12T13:00")
      svc.overdueAskTick()
      await settle()
      try expectEqual(asks().map(\.title).last, "„Zahnarzt“ ist seit gestern überfällig")
      try goTo(clock, "2026-10-12T16:00")
      svc.overdueAskTick()
      await settle()
      try expectEqual(asks().count, 2, "beide schon gefragt, die künftige Aufgabe nie")
    },
    CheckCase("Rückfrage: außerhalb der Arbeitszeit und während Fokus bleibt es still") {
      let (svc, clock, log, _) = try rig([])
      _ = try svc.store.tasks.add(title: "Steuer", due: "2026-10-09")
      try goTo(clock, "2026-10-12T03:00")
      svc.overdueAskTick()
      await settle()
      try expectEqual(log.flashes.count, 0, "nachts keine Frage")
      try goTo(clock, "2026-10-12T10:00")
      _ = await svc.startFocus(taskId: nil, minutes: 60)
      svc.overdueAskTick()
      await settle()
      try expectEqual(log.flashes.filter { $0.title.contains("überfällig") }.count, 0, "im Fokus keine Frage")
    },
    CheckCase("Rückfrage: Schalter aus bleibt still, der eingestellte Abstand gilt (auch für Mails)") {
      let (svc, clock, log, _) = try rig([])
      _ = try svc.store.tasks.add(title: "Steuer", due: "2026-10-09")
      _ = try svc.store.tasks.add(title: "Zahnarzt", due: "2026-10-11")
      _ = await svc.updateSettings(SettingsPatch(overdueAsk: false), apiKey: nil)
      try goTo(clock, "2026-10-12T10:00")
      svc.overdueAskTick()
      await settle()
      try expectEqual(log.flashes.count, 0, "aus: keine Frage")
      _ = await svc.updateSettings(SettingsPatch(overdueAsk: true, overdueAskHours: 1), apiKey: nil)
      svc.overdueAskTick()
      try goTo(clock, "2026-10-12T11:00")
      svc.overdueAskTick()
      await settle()
      try expectEqual(log.flashes.count, 2, "Abstand 1 Stunde: zweite Frage nach 60 Minuten")
      _ = await svc.updateSettings(SettingsPatch(mailReminderHours: 0, overdueAskHours: 99), apiKey: nil)
      try expectEqual(svc.settings.overdueAskHours, 12, "höchstens 12 Stunden")
      try expectEqual(svc.settings.mailReminderHours, 1, "mindestens 1 Stunde")
    },
    CheckCase("Freie Tage: Überfällig-Frage an Feiertagen still, mit Schalter aus kommt sie") {
      let (svc, clock, log, _) = try rig([])
      _ = try svc.store.tasks.add(title: "Steuer", due: "2026-05-20")
      try goTo(clock, "2026-05-25T10:00")  // Pfingstmontag
      svc.overdueAskTick()
      await settle()
      try expectEqual(log.flashes.count, 0, "Feiertag: still")
      var free = svc.settings.freeDays
      free.noOverdueAsk = false
      _ = await svc.updateSettings(SettingsPatch(freeDays: free), apiKey: nil)
      svc.overdueAskTick()
      await settle()
      try expectEqual(log.flashes.count, 1, "Schalter aus: Frage kommt")
    },
    CheckCase("Freie Tage: Arbeitsmail still, markierte kommt bei letUrgentThrough durch") {
      let work = { (id: String, flagged: Bool) in
        MailMessage(id: id, senderName: "Chef", senderAddress: "c@firma.de", subject: id, date: "2026-10-10T07:30",
                    flagged: flagged, account: "Firma")
      }
      let (svc, clock, log, _) = try rig([work("m1", false), work("m2", true)])
      try goTo(clock, "2026-10-10T08:00")  // Samstag
      var free = FreeDays(workMailAccounts: ["Firma"])
      _ = await svc.updateSettings(SettingsPatch(mailEnabled: true, freeDays: free), apiKey: nil)
      _ = await svc.refreshMail()
      svc.mailReminderTick()
      try goTo(clock, "2026-10-10T10:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).map(\.title), ["Du hast 1 ungelesene Mail offen"], "nur die markierte")
      free.letUrgentThrough = false
      _ = await svc.updateSettings(SettingsPatch(freeDays: free), apiKey: nil)
      try goTo(clock, "2026-10-10T12:00")
      svc.mailReminderTick()
      await settle()
      try expectEqual(reminders(log).count, 1, "ohne letUrgentThrough ganz still")
    },
  ] }
}
