// Prüfungen für „Heute nach Bereich“ (Plan Y) im Kern: Termin-Bereich, Speichern und Laden der neuen Felder
// (auch alte Daten ohne die Schlüssel), Farbplatz der Kategorien, Kalender-Kennung der Apple-Abbildung.
import Foundation

private func areaStore() throws -> Store { try Store.inMemory(clock: ControllableClock("2026-12-22T08:00")) }

private func event(_ id: String, source: String = "apple", cal: String? = nil) -> CalendarEvent {
  CalendarEvent(id: id, sourceId: source, title: "T", start: "2026-12-22T10:00", end: "2026-12-22T11:00", calendarId: cal)
}

extension StoreChecks {
  static let todayAreaChecks: [CheckCase] = [
    CheckCase("Bereich eines Termins: Ausnahme vor Kalender vor Quelle vor „ohne“") {
      let defs = TaskCategoryDef.builtIn + [TaskCategoryDef(id: "homelab", name: "Homelab", symbol: "tag.fill", colorSlot: 2)]
      let cals = ["apple": "privat", "apple/work": "arbeit", "ms": "arbeit"]
      func eff(_ e: CalendarEvent, _ o: [String: String] = [:]) -> String? {
        EventCategoryLogic.effective(e, overrides: o, calendars: cals, defs: defs)
      }
      try expectEqual(eff(event("A|2026-12-22T10:00", cal: "work")), "arbeit", "einzelner Kalender vor Quelle")
      try expectEqual(eff(event("A|2026-12-22T10:00", cal: "home")), "privat", "Quelle, wenn der Kalender nicht zugeordnet ist")
      try expectEqual(eff(event("A|2026-12-22T10:00", cal: nil)), "privat", "Quelle ohne Kalender-Kennung")
      try expectEqual(eff(event("M1", source: "ms")), "arbeit", "Microsoft je Quelle")
      try expectEqual(eff(event("X", source: "ics")), nil, "nichts zugeordnet = ohne")
      let o = ["A": "homelab"]
      try expectEqual(eff(event("A|2026-12-22T10:00", cal: "work"), o), "homelab", "Ausnahme schlägt den Kalender")
      try expectEqual(eff(event("A|2026-12-29T10:00", cal: "work"), o), "homelab", "Ausnahme gilt für die ganze Serie")
      try expectEqual(eff(event("A|2026-12-22T10:00", cal: "work"), ["A": ""]), nil, "\"\" = bewusst ohne")
      try expectEqual(eff(event("A|2026-12-22T10:00", cal: "work"), ["A": "gone"]), nil, "gelöschte Kategorie = ohne")
      try expectEqual(eff(event("A|x", cal: "work"), ["A": "homelab"]), "arbeit", "nur ein Datumsteil zählt als Serie")
      try expectEqual(EventCategoryLogic.seriesKey("EK1|2026-12-22"), "EK1", "ganztägig")
      try expectEqual(EventCategoryLogic.seriesKey("plain"), "plain")
      try expectEqual(EventCategoryLogic.suggestedCategory(for: .microsoft), "arbeit", "Vorschlag Microsoft")
      try expectEqual(EventCategoryLogic.suggestedCategory(for: .notion), "arbeit", "Vorschlag Notion")
      try expectEqual(EventCategoryLogic.suggestedCategory(for: .apple), nil, "Apple: nie geraten")
    },
    CheckCase("Heute-Bereiche: Standardwerte, Speichern und Laden (Roundtrip)") {
      let store = try areaStore()
      let d = try store.settings.get()
      try expect(d.showAreasInToday && d.todayAreaFollowsFocus, "Schalter standardmäßig an")
      try expectEqual(d.todayAreaMode, .byWorkHours, "Vorauswahl nach Arbeitszeit")
      try expect(d.calendarCategories.isEmpty && d.eventCategoryOverrides.isEmpty, "keine Zuordnungen")
      _ = try store.settings.update(SettingsPatch(
        calendarCategories: ["apple/AB-1": "privat", "microsoft": "arbeit"], eventCategoryOverrides: ["EK1": "", "EK2": "privat"],
        showAreasInToday: false, todayAreaMode: .lastChosen, todayAreaFollowsFocus: false))
      let l = try store.settings.get()
      try expectEqual(l.calendarCategories, ["apple/AB-1": "privat", "microsoft": "arbeit"], "Kalender-Zuordnung")
      try expectEqual(l.eventCategoryOverrides, ["EK1": "", "EK2": "privat"], "Ausnahmen inkl. \"\"")
      try expect(!l.showAreasInToday && !l.todayAreaFollowsFocus, "Schalter aus")
      try expectEqual(l.todayAreaMode, .lastChosen)
      // Teil-Patch ändert nur sein Feld.
      _ = try store.settings.update(SettingsPatch(todayAreaMode: .alwaysAll))
      let m = try store.settings.get()
      try expectEqual(m.todayAreaMode, .alwaysAll)
      try expectEqual(m.calendarCategories.count, 2, "Zuordnung bleibt")
    },
    CheckCase("Heute-Bereiche: ungültige Zuordnungen werden abgewiesen, ungültig Gespeichertes fällt weg") {
      let store = try areaStore()
      _ = try store.settings.update(SettingsPatch(calendarCategories: ["apple": "privat"]))
      // Ungültiger Wert (Großbuchstaben, leer) wird beim Speichern verworfen, der Rest bleibt.
      let s = try store.settings.update(SettingsPatch(calendarCategories: ["a": "privat", "b": "Gross", "c": ""]))
      try expectEqual(s.calendarCategories, ["a": "privat"], "nur gültige Einträge")
      let tooMany = Dictionary(uniqueKeysWithValues: (0..<201).map { ("k\($0)", "arbeit") })
      let kept = try store.settings.update(SettingsPatch(calendarCategories: tooMany))
      try expectEqual(kept.calendarCategories, ["a": "privat"], "zu viele: der bisherige Wert bleibt")
      try store.db.run("INSERT INTO app_settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                       [.text("todayAreaMode"), .text("\"irgendwas\"")])
      try expectEqual(try store.settings.get().todayAreaMode, .byWorkHours, "unbekannter Rohwert = nach Arbeitszeit")
    },
    CheckCase("Heute-Bereiche: alte Daten ohne die neuen Schlüssel laden unverändert; colorSlot bleibt erhalten") {
      let store = try areaStore()
      // Alte Kategorien ohne colorSlot (vor Plan Y gespeichert).
      try store.db.run("INSERT INTO app_settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                       [.text("taskCategories"),
                        .text(#"[{"id":"arbeit","name":"Arbeit","symbol":"briefcase.fill"},{"id":"privat","name":"Privat","symbol":"house.fill"},{"id":"sport","name":"Sport","symbol":"figure.run"}]"#)])
      let old = try store.settings.get()
      try expectEqual(old.taskCategories.map(\.id), ["arbeit", "privat", "sport"], "alte Liste lädt")
      try expectEqual(old.taskCategories.map(\.colorSlot), [0, 0, 0], "fehlender Wert = 0")
      try expect(old.showAreasInToday && old.calendarCategories.isEmpty, "neue Felder auf Standard")
      let saved = try store.settings.update(SettingsPatch(taskCategories: [
        TaskCategoryDef(id: "arbeit", name: "Arbeit", symbol: "briefcase.fill", colorSlot: 3),
        TaskCategoryDef(id: "homelab", name: "Homelab", symbol: "server.rack", colorSlot: 2),
        TaskCategoryDef(id: "weit", name: "Weit", symbol: "tag.fill", colorSlot: 99),
      ]))
      try expectEqual(saved.taskCategories.map(\.colorSlot), [3, 1, 2, 5], "Farbplatz bleibt (eingebaut Privat = 1), Rest auf 0…5 begrenzt")
      try expectEqual(try store.settings.get().taskCategories, saved.taskCategories, "neu geladen wie gespeichert")
    },
    CheckCase("Apple: Abbildung trägt die Kalender-Kennung für den Bereich") {
      let e = AppleCalendarProvider.makeEvent(identifier: "EK1", sourceId: "apple", title: "x",
                                              start: LocalTime.parse("2026-12-22T09:00")!, end: nil, allDay: false,
                                              notes: nil, writable: true, calendarId: "CAL-7")
      try expectEqual(e.calendarId, "CAL-7")
      let none = AppleCalendarProvider.makeEvent(identifier: "EK2", sourceId: "apple", title: "x",
                                                 start: LocalTime.parse("2026-12-22T09:00")!, end: nil, allDay: false,
                                                 notes: nil, writable: true)
      try expectEqual(none.calendarId, nil, "ohne Angabe nil")
      let key = EventCategoryLogic.calendarKey(sourceId: e.sourceId, calendarId: e.calendarId ?? "")
      try expectEqual(key, "apple/CAL-7")
    },
  ]
}
