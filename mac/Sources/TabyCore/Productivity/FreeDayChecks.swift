// Prüfungen für freie Tage (Feiertage, Urlaub, Feierabend).
import Foundation

enum FreeDayChecks {
  static var cases: [CheckCase] { [
    CheckCase("Freie Tage: Ostern 2024/2025/2026 und davon abhängige Feiertage") {
      for (y, d) in [(2024, "2024-03-31"), (2025, "2025-04-20"), (2026, "2026-04-05")] {
        try expectEqual(GermanHolidays.easterSunday(y), d)
      }
      try expectEqual(GermanHolidays.dates(year: 2026, region: "NW")["2026-04-03"], "Karfreitag")
      try expectEqual(GermanHolidays.dates(year: 2026, region: "NW")["2026-05-25"], "Pfingstmontag")
      try expectEqual(GermanHolidays.dates(year: 2026, region: "NW")["2026-04-05"], nil, "Ostersonntag nur in BB")
      try expectEqual(GermanHolidays.dates(year: 2026, region: "BB")["2026-04-05"], "Ostersonntag")
    },
    CheckCase("Freie Tage: Länder-Feiertage (Fronleichnam NW, Buß- und Bettag SN, Reformationstag)") {
      try expectEqual(GermanHolidays.dates(year: 2026, region: "NW")["2026-06-04"], "Fronleichnam")
      try expectEqual(GermanHolidays.dates(year: 2026, region: "NI")["2026-06-04"], nil)
      try expectEqual(GermanHolidays.dates(year: 2026, region: "SN")["2026-11-18"], "Buß- und Bettag")
      try expectEqual(GermanHolidays.dates(year: 2026, region: "NW")["2026-11-18"], nil)
      for r in ["BB", "HB", "HH", "MV", "NI", "SN", "ST", "SH", "TH"] {
        try expectEqual(GermanHolidays.dates(year: 2026, region: r)["2026-10-31"], "Reformationstag", r)
      }
      for r in ["NW", "BY", "BE", "BW"] {
        try expectEqual(GermanHolidays.dates(year: 2026, region: r)["2026-10-31"], nil, r)
      }
    },
    CheckCase("Freie Tage: Samstag, Urlaub inklusive Randtage, Feiertag, Feierabend, nächster Arbeitsbeginn") {
      var s = TabySettings.defaults
      s.freeDays = FreeDays(region: "NW", vacations: ["2026-07-06..2026-07-08", "kaputt"], afterHours: true)
      try expect(FreeDayRules.isFreeDay(settings: s, date: "2026-10-10"), "Samstag frei")
      try expect(!FreeDayRules.isFreeDay(settings: s, date: "2026-10-12"), "Montag Arbeitstag")
      for d in ["2026-07-06", "2026-07-07", "2026-07-08"] { try expect(FreeDayRules.isFreeDay(settings: s, date: d), d) }
      try expect(!FreeDayRules.isFreeDay(settings: s, date: "2026-07-09"), "Tag nach dem Urlaub")
      try expect(!FreeDayRules.isFreeDay(settings: s, date: "2026-07-03"), "Tag vor dem Urlaub")
      try expectEqual(FreeDayRules.reason(settings: s, now: "2026-05-25T10:00"), "Feiertag: Pfingstmontag")
      try expectEqual(FreeDayRules.reason(settings: s, now: "2026-07-07T10:00"), "Urlaub")
      try expectEqual(FreeDayRules.reason(settings: s, now: "2026-10-10T10:00"), "Wochenende")
      try expect(!FreeDayRules.isOffWork(settings: s, now: "2026-10-12T16:59"))
      try expect(FreeDayRules.isOffWork(settings: s, now: "2026-10-12T17:00"), "Feierabend")
      try expectEqual(FreeDayRules.reason(settings: s, now: "2026-10-12T18:00"), "Feierabend")
      s.freeDays.afterHours = false
      try expect(!FreeDayRules.isOffWork(settings: s, now: "2026-10-12T18:00"), "ohne afterHours kein Feierabend")
      try expectEqual(FreeDayRules.nextWorkStart(settings: s, after: "2026-10-10T10:00"), "2026-10-12T08:00")
      try expectEqual(FreeDayRules.nextWorkStart(settings: s, after: "2026-10-12T07:00"), "2026-10-12T08:00")
      try expectEqual(FreeDayRules.nextWorkStart(settings: s, after: "2026-10-12T09:00"), "2026-10-13T08:00")
    },
    CheckCase("Freie Tage: displayTasks blendet vor Arbeitsbeginn nichts aus, nach Feierabend mit afterHours schon, am Samstag immer") {
      let work = TabyTask(id: "a", title: "w", createdAt: "", category: .arbeit)
      let own = TabyTask(id: "b", title: "p", createdAt: "")
      var s = TabySettings.defaults
      s.freeDays = FreeDays(afterHours: true, hideWorkTasks: true)
      let show = { (now: String) in FreeDayRules.displayTasks([work, own], settings: s, now: now).map(\.id) }
      try expectEqual(show("2026-10-12T07:30"), ["a", "b"], "vor Arbeitsbeginn nichts ausblenden")
      try expectEqual(show("2026-10-12T12:00"), ["a", "b"], "mitten am Arbeitstag")
      try expectEqual(show("2026-10-12T18:00"), ["b"], "nach Feierabend mit afterHours")
      try expectEqual(show("2026-10-10T10:00"), ["b"], "Samstag")
      s.freeDays.afterHours = false
      try expectEqual(show("2026-10-12T18:00"), ["a", "b"], "ohne afterHours bleibt es am Arbeitstag sichtbar")
      s.freeDays = FreeDays(afterHours: true, hideWorkTasks: false)
      try expectEqual(show("2026-10-10T10:00"), ["a", "b"], "hideWorkTasks aus")
    },
    CheckCase("Freie Tage: Arbeitsaufgabe und Arbeitsmail erkannt") {
      let free = FreeDays(workMailAccounts: ["Firma"], workCategories: ["arbeit"])
      try expect(FreeDayRules.isWorkTask(TabyTask(id: "a", title: "x", createdAt: "", category: .arbeit), free: free))
      try expect(!FreeDayRules.isWorkTask(TabyTask(id: "b", title: "x", createdAt: ""), free: free))
      let m = MailMessage(id: "m", senderName: "a", senderAddress: "a@b.de", subject: "s", date: "", account: "Firma")
      try expect(FreeDayRules.isWorkMail(m, free: free))
    },
  ] }
}
