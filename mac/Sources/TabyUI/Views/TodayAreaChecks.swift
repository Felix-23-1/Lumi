// Prüfungen und Vorschauen von „Heute nach Bereich“ (Plan Y): Segmente, Zähler, Filter, Konflikt-Einteilung,
// Vorauswahl und Merken, Fokus-Verknüpfung, Überlauf, Farbkontrast, Zuordnung Kalender → Bereich, Tastenkürzel.
import SwiftUI
import TabyCore

enum TodayAreaChecks {
  static let monday = TodayTimelineChecks.monday
  static let noon = TodayTimelineChecks.noon

  static var defs: [TaskCategoryDef] {
    TaskCategoryDef.builtIn + [TaskCategoryDef(id: "homelab", name: "Homelab", symbol: "server.rack", colorSlot: 2)]
  }

  static var settings: TabySettings {
    var s = TodayTimelineChecks.settings
    s.taskCategories = defs
    s.calendarCategories = ["ms": "arbeit", "apple/home": "privat", "caldav": "homelab"]
    return s
  }

  private static func ev(_ id: String, _ title: String, _ from: String, _ to: String, src: String, cal: String? = nil) -> CalendarEvent {
    CalendarEvent(id: id, sourceId: src, title: title, start: "\(monday)T\(from)", end: "\(monday)T\(to)", calendarId: cal)
  }

  private static func task(_ id: String, _ title: String, due: String, _ cat: String?) -> TabyTask {
    TabyTask(id: id, title: title, due: due, createdAt: "2026-11-20T08:00", category: cat.map { TaskCategory(rawValue: $0) })
  }

  /// Arbeit 7, Privat 7, Homelab 2, ohne 1 offen; Konflikte Arbeit×Privat (15:00) und Homelab×Privat (19:00).
  static var overview: Overview {
    Overview(
      overdueTasks: [task("t1", "Steuererklärung abschicken", due: "2026-11-27", "privat"),
                     task("t2", "Rechnung Nr. 4711 bezahlen", due: "2026-11-26", "arbeit")],
      todayTasks: [task("t4", "Agenda an Müller schicken", due: "\(monday)T11:40", "arbeit"),
                   task("t6", "Sprint-Folien fertig machen", due: "\(monday)T14:15", "arbeit"),
                   task("t7", "Bericht Q4 schreiben", due: monday, "arbeit"),
                   task("t8", "Pflanzen gießen", due: monday, "privat"),
                   task("t9", "Pi-hole updaten", due: monday, "homelab"),
                   task("t10", "Einkaufen", due: monday, "privat"),
                   task("t11", "Backup prüfen", due: monday, nil)],
      eventsToday: [
        ev("e1", "Daily Standup", "09:00", "09:15", src: "ms"),
        ev("e2", "1:1 mit Jonas", "11:00", "11:45", src: "ms"),
        ev("e3", "Kundentermin Müller", "11:45", "12:30", src: "ms"),
        ev("e4", "Mittagessen mit Sara", "12:30", "13:15", src: "apple", cal: "home"),
        ev("e5", "Design-Review", "14:30", "15:30", src: "ms"),
        ev("e6", "Zahnarzt Dr. Weber", "15:00", "15:30", src: "apple", cal: "home"),
        ev("e7", "Verein Vorstand", "19:00", "19:30", src: "apple", cal: "home"),
        ev("e8", "Homelab-Wartung", "19:00", "20:00", src: "caldav"),
        CalendarEvent(id: "a1", sourceId: "apple", title: "Geburtstag Lena", start: monday, allDay: true, calendarId: "home"),
      ])
  }

  static func ctx(_ sel: String, _ s: TabySettings = settings, _ o: Overview = overview, now: String = noon) -> TodayAreaLogic.Context {
    TodayAreaLogic.context(o, settings: s, now: now, selection: sel)
  }

  @MainActor static var cases: [CheckCase] { logicCases + settingsCases }

  @MainActor private static var logicCases: [CheckCase] {
    [
      CheckCase("Bereiche: Segmente in Reihenfolge, Zähler (vorbei zählt nicht, überfällig zählt), „Ohne“ nur mit Inhalt") {
        let c = ctx(TodayAreaLogic.all)
        try expectEqual(c.segments.map(\.id), ["_all", "arbeit", "privat", "homelab", "_none"])
        try expectEqual(c.segments.map(\.count), [17, 7, 7, 2, 1])
        try expect(c.barVisible && c.marks, "Leiste und Streifen in Alle")
        var s = settings
        s.taskCategories += [TaskCategoryDef(id: "garten", name: "Garten", symbol: "leaf.fill", colorSlot: 4)]
        var o = overview
        o.todayTasks.removeAll { $0.id == "t11" }
        let c2 = ctx(TodayAreaLogic.all, s, o)
        try expectEqual(c2.segments.map(\.id), ["_all", "arbeit", "privat", "homelab", "garten"], "eigener leerer Bereich bleibt, Ohne weg")
        try expectEqual(c2.segments.last?.count, 0)
        try expectEqual(c.segments[1].shortcut, 1)
      },
      CheckCase("Bereiche: kein Bereich zugeordnet oder Schalter aus ⇒ keine Leiste, Seite wie bisher") {
        var s = TodayTimelineChecks.settings
        var o = TodayTimelineChecks.fullDay
        try expect(!ctx("arbeit", s, o).barVisible, "alles ohne Bereich")
        s = settings
        s.showAreasInToday = false
        let off = ctx("arbeit", s)
        try expect(!off.barVisible && off.selected == TodayAreaLogic.all && off.lines.isEmpty, "Schalter aus")
        o.todayTasks = []
      },
      CheckCase("Bereiche: Filter zeigt nur den Bereich, Erinnerungen und Konflikte bleiben unberührt") {
        let o = overview
        let f = TodayAreaLogic.filter(o, settings: settings, selection: "homelab")
        try expectEqual(f.eventsToday.map(\.id), ["e8"])
        try expectEqual(f.todayTasks.map(\.id), ["t9"])
        try expect(f.overdueTasks.isEmpty)
        try expectEqual(f.conflicts, o.conflicts)
        try expectEqual(f.remindersToday, o.remindersToday)
        try expectEqual(f.eventsUpcoming, o.eventsUpcoming)
        try expectEqual(TodayAreaLogic.filter(o, settings: settings, selection: TodayAreaLogic.all), o, "Alle = unverändert")
        let all = TodayTimelineChecks.build(o, settings: settings)
        let same = TodayTimeline.build(overview: TodayAreaLogic.filter(o, settings: settings, selection: "_all"), settings: settings,
                                       now: noon, briefingDoneOn: "")
        try expectEqual(all, same, "Reihenfolge bei Alle unverändert")
        let arbeit = TodayTimeline.build(overview: TodayAreaLogic.filter(o, settings: settings, selection: "arbeit"), settings: settings,
                                         now: noon, briefingDoneOn: "", areaName: "Arbeit")
        try expect(arbeit.summary.hasPrefix("Bei Arbeit: noch "), "Zählzeile spricht nur vom Bereich: \(arbeit.summary)")
        let titles = arbeit.entries.compactMap { e -> String? in
          if case .event(let ev, _) = e { return ev.title }
          if case .task(let t, _) = e { return t.title }
          return nil
        }
        try expect(!titles.contains("Zahnarzt Dr. Weber") && titles.contains("Design-Review"), "nur Arbeit")
      },
      CheckCase("Bereiche: iCloud-Termin ohne Zuordnung ist „ohne Bereich“, beim Einrichten wird gefragt, nichts vorbelegt") {
        let icloud = ev("i1", "Familienessen", "18:00", "19:00", src: "apple", cal: "family")
        var s = settings
        s.calendarCategories = [:]
        try expectEqual(TodayAreaLogic.areaId(icloud, settings: s), "_none", "kein Raten, auch nicht „Arbeit“")
        // Beim Einrichten wird gefragt (Y3); ohne Antwort bleibt der Kalender ohne Bereich.
        try expectEqual(CalendarAreaLogic.answered(nil, sourceId: "microsoft", in: [:], defs: TaskCategoryDef.builtIn), [:])
        try expectEqual(CalendarAreaLogic.answered("arbeit", sourceId: "notion:1", in: ["x": "privat"], defs: TaskCategoryDef.builtIn),
                        ["x": "privat", "notion:1": "arbeit"], "Antwort setzt den richtigen Kalender")
        try expectEqual(CalendarAreaLogic.answered("gibtsnicht", sourceId: "apple", in: [:], defs: TaskCategoryDef.builtIn), [:])
      },
      CheckCase("Bereiche: Konflikt-Einteilung – jeder Fall ergibt eine Zeile, nichts verschwindet") {
        func kinds(_ sel: String) -> [TodayAreaLogic.ConflictLine.Kind] { ctx(sel).lines.map(\.kind) }
        try expectEqual(kinds("_all"), [.full, .full])
        try expectEqual(kinds("arbeit"), [.touching(otherArea: "privat", otherTitle: "Zahnarzt Dr. Weber"), .quiet])
        try expectEqual(kinds("privat"), [.touching(otherArea: "arbeit", otherTitle: "Design-Review"),
                                          .touching(otherArea: "homelab", otherTitle: "Homelab-Wartung")])
        try expectEqual(kinds("homelab"), [.quiet, .touching(otherArea: "privat", otherTitle: "Verein Vorstand")])
        try expectEqual(kinds("_none"), [.quiet, .quiet])
        for sel in ["_all", "arbeit", "privat", "homelab", "_none"] { try expectEqual(ctx(sel).lines.count, 2, "Zeilen bei \(sel)") }
        let l = ctx("_all").lines
        try expectEqual([l[0].from, l[0].to, l[1].from, l[1].to], ["15:00", "15:30", "19:00", "19:30"])
        try expect(ctx("_all").segments.dropFirst().prefix(3).allSatisfy(\.conflict), "Warnpunkt an Arbeit, Privat, Homelab")
        try expectEqual(ctx("arbeit").partners["e5"], "Zahnarzt Dr. Weber (Privat)", "eigene Zeile nennt den Partner")
        var o = overview
        o.eventsToday.append(ev("e9", "Doppelt", "11:10", "11:30", src: "ms"))
        try expect(ctx("arbeit", settings, o).lines.contains { $0.kind == .within }, "beide im Bereich")
        var d = overview
        d.eventsToday = d.eventsToday.map { var e = $0; if e.id == "e6" { e.declined = true }; return e }
        try expectEqual(ctx("_all", settings, d).lines.count, 1, "abgelehnte Termine zählen nicht")
      },
      CheckCase("Bereiche: Vorauswahl nach Arbeitszeit, Modi, freie Tage, gelöschter Bereich") {
        let s = settings
        let inside = TodayAreaLogic.resolve(choice: nil, settings: s, now: "\(monday)T11:20")
        try expectEqual(inside, .init(selection: "arbeit", origin: .automatic, hint: "Automatisch · Arbeitszeit bis 17:30"))
        for t in ["08:59", "17:30", "21:00"] {
          try expectEqual(TodayAreaLogic.resolve(choice: nil, settings: s, now: "\(monday)T\(t)").selection, "_all", "außerhalb \(t)")
        }
        try expectEqual(TodayAreaLogic.resolve(choice: nil, settings: s, now: "2026-11-28T11:00").selection, "_all", "Samstag")
        var h = s
        h.freeDays.holidays = true
        h.freeDays.region = "BE"
        try expectEqual(TodayAreaLogic.resolve(choice: nil, settings: h, now: "2026-12-25T11:00").selection, "_all", "Feiertag")
        var m = s
        m.todayAreaMode = .alwaysAll
        try expectEqual(TodayAreaLogic.resolve(choice: nil, settings: m, now: "\(monday)T11:20").selection, "_all")
        m.todayAreaMode = .lastChosen
        try expectEqual(TodayAreaLogic.resolve(choice: nil, settings: m, now: "\(monday)T11:20").selection, "_all")
        var noWork = s
        noWork.taskCategories = [TaskCategoryDef(id: "privat", name: "Privat", symbol: "x")]
        try expectEqual(TodayAreaLogic.resolve(choice: nil, settings: noWork, now: "\(monday)T11:20").selection, "_all", "Arbeit nicht da")
        let gone = TodayAreaLogic.Choice(selection: "garten", manual: true, at: "\(monday)T11:00")
        try expectEqual(TodayAreaLogic.resolve(choice: gone, settings: s, now: "\(monday)T11:20").selection, "_all", "gelöschter Bereich → Alle")
      },
      CheckCase("Bereiche: Wahl hält bis zur nächsten Grenze (Mitternacht, Arbeitszeit-Ende), „Zuletzt“ nur bis Mitternacht") {
        let s = settings
        let c = TodayAreaLogic.Choice(selection: "homelab", manual: true, at: "\(monday)T10:00")
        try expectEqual(TodayAreaLogic.resolve(choice: c, settings: s, now: "\(monday)T16:00").selection, "homelab", "hält")
        try expectEqual(TodayAreaLogic.resolve(choice: c, settings: s, now: "\(monday)T16:00").origin, .manual)
        try expectEqual(TodayAreaLogic.resolve(choice: c, settings: s, now: "\(monday)T17:31").selection, "_all", "Arbeitszeit-Ende")
        try expectEqual(TodayAreaLogic.resolve(choice: c, settings: s, now: "2026-12-01T10:00").selection, "arbeit", "nächster Tag: Vorauswahl")
        let early = TodayAreaLogic.Choice(selection: "privat", manual: true, at: "\(monday)T07:00")
        try expectEqual(TodayAreaLogic.resolve(choice: early, settings: s, now: "\(monday)T09:30").selection, "arbeit", "Arbeitsbeginn")
        var l = s
        l.todayAreaMode = .lastChosen
        try expectEqual(TodayAreaLogic.resolve(choice: c, settings: l, now: "\(monday)T17:31").selection, "homelab", "bis Mitternacht")
        try expectEqual(TodayAreaLogic.resolve(choice: c, settings: l, now: "2026-12-01T00:01").selection, "_all", "danach Alle")
      },
      CheckCase("Bereiche: Fokus-Verknüpfung – Bereich der Aufgabe, nicht bei Pause, ohne Bereich, einmal je Fokus") {
        let s = settings
        let f = FocusSession(id: "f1", taskId: "t9", title: "Pi-hole updaten", startedAt: "\(monday)T11:20:00",
                             endsAt: "\(monday)T11:45:00", minutes: 25)
        let c = TodayAreaLogic.choiceForFocus(f, area: "homelab", seenId: nil, settings: s, now: noon)
        try expectEqual(c?.selection, "homelab")
        try expectEqual(c?.manual, false)
        let r = TodayAreaLogic.resolve(choice: c, settings: s, now: noon, focusTitle: f.title)
        try expectEqual(r.origin, .focus)
        try expectEqual(r.hint, "Fokus-Timer läuft · Pi-hole updaten")
        try expectEqual(TodayAreaLogic.resolve(choice: c, settings: s, now: noon).hint, nil, "nach dem Ende keine Herkunft, Wahl bleibt")
        try expect(TodayAreaLogic.choiceForFocus(f, area: nil, seenId: nil, settings: s, now: noon) == nil, "ohne Bereich")
        try expect(TodayAreaLogic.choiceForFocus(f, area: "homelab", seenId: "f1", settings: s, now: noon) == nil, "schon verarbeitet")
        var rest = f
        rest.phase = .rest
        try expect(TodayAreaLogic.choiceForFocus(rest, area: "homelab", seenId: nil, settings: s, now: noon) == nil, "Pause")
        var off = s
        off.todayAreaFollowsFocus = false
        try expect(TodayAreaLogic.choiceForFocus(f, area: "homelab", seenId: nil, settings: off, now: noon) == nil, "Schalter aus")
      },
      CheckCase("Bereiche: Überlauf – Alle und gewählter Bereich bleiben, die hintersten wandern in „…“") {
        let ids = ["_all", "a", "b", "c", "d", "e"]
        let w = Dictionary(uniqueKeysWithValues: ids.map { ($0, CGFloat(100)) })
        let fits = TodayAreaLogic.overflow(ids: ids, widths: w, available: 600, selected: "_all", moreWidth: 50)
        try expectEqual(fits.hidden, [])
        let narrow = TodayAreaLogic.overflow(ids: ids, widths: w, available: 320, selected: "_all", moreWidth: 50)
        try expectEqual(narrow.visible, ["_all", "a"])
        try expectEqual(narrow.hidden, ["b", "c", "d", "e"])
        let picked = TodayAreaLogic.overflow(ids: ids, widths: w, available: 320, selected: "e", moreWidth: 50)
        try expectEqual(picked.visible, ["_all", "e"], "gewählter nie in „…“, Reihenfolge bleibt")
        let tight = TodayAreaLogic.overflow(ids: ids, widths: w, available: 150, selected: "e", moreWidth: 50)
        try expect(tight.visible.contains("_all") && tight.visible.contains("e"), "selbst bei Enge")
        // Echte Maße: 8 Bereiche in 420 pt (schmal) und 800 pt (breit).
        var segs = ctx("_all").segments
        for i in 0..<5 { segs.append(.init(id: "x\(i)", name: "Bereich \(i)", slot: i, count: 1, conflict: false, shortcut: nil)) }
        for (width, compact) in [(CGFloat(380), true), (CGFloat(740), false)] {
          let sw = TodayAreaSwitcher(segments: segs, selected: "x4", compact: compact, width: width, hint: nil, onSelect: { _ in })
          let used = Dictionary(uniqueKeysWithValues: segs.map { ($0.id, sw.segmentWidth($0)) })
          let r = TodayAreaLogic.overflow(ids: segs.map(\.id), widths: used, available: width - 4, selected: "x4", moreWidth: 46)
          try expect(r.visible.contains("x4") && r.visible.contains("_all"), "Breite \(width)")
          try expect(r.visible.reduce(0) { $0 + used[$1]! } + 46 <= width - 4 || r.hidden.isEmpty, "passt in \(width)")
        }
      },
      CheckCase("Bereiche: Tastenkürzel ⌥← ⌥→ ⌥1…9 ⌥0 und Wechsel zyklisch") {
        let segs = ctx("_all").segments
        try expectEqual(TodayAreaLogic.target(forDigit: 0, in: segs), "_all")
        try expectEqual(TodayAreaLogic.target(forDigit: 1, in: segs), "arbeit")
        try expectEqual(TodayAreaLogic.target(forDigit: 3, in: segs), "homelab")
        try expectEqual(TodayAreaLogic.target(forDigit: 9, in: segs), nil)
        try expectEqual(TodayAreaLogic.step(from: "_none", by: 1, in: segs), "_all", "vorwärts zyklisch")
        try expectEqual(TodayAreaLogic.step(from: "_all", by: -1, in: segs), "_none", "rückwärts zyklisch")
        let keys = TodayAreaKeys()
        keys.segments = segs
        keys.selected = "arbeit"
        try expectEqual(keys.target(keyCode: 124, digit: nil), "privat")
        try expectEqual(keys.target(keyCode: 123, digit: nil), "_all")
        try expectEqual(keys.target(keyCode: 18, digit: 3), "homelab")
        keys.segments = [segs[0]]
        try expectEqual(keys.target(keyCode: 124, digit: nil), nil, "ohne Leiste keine Wirkung")
      },
      CheckCase("Bereiche: Palette bietet „Bereich: Arbeit“ usw. und wählt per Aktion") {
        let items = PaletteLogic.items(query: "bereich", hits: [], files: [], areas: defs)
        let titles = items.filter { $0.group == "Befehle" }.map(\.title)
        try expectEqual(titles, ["Bereich: Alle", "Bereich: Arbeit", "Bereich: Privat", "Bereich: Homelab"])
        try expect(PaletteLogic.items(query: "bereich", hits: [], files: []).allSatisfy { $0.group != "Befehle" }, "ohne Bereiche keine Befehle")
      },
      CheckCase("Bereiche: Erinnerungs-Klick auf ausgeblendeten Eintrag schaltet auf „Alle“, sonst nicht") {
        let suite = UserDefaults(suiteName: "taby.test.todayarea.\(UUID().uuidString)")!
        var st = AppState()
        st.settings = settings
        st.tasks = overview.todayTasks
        TodayAreaStore.choose("arbeit", now: noon, defaults: suite)
        try expect(!TodayAreaStore.revealIfHidden(taskId: "t4", state: st, now: noon, defaults: suite), "im gewählten Bereich")
        try expect(TodayAreaStore.revealIfHidden(taskId: "t9", state: st, now: noon, defaults: suite), "ausgeblendet")
        let c = TodayAreaStore.decode(suite.string(forKey: TodayAreaStore.key) ?? "")
        try expectEqual(c?.selection, "_all")
        let enc = TodayAreaStore.encode(.init(selection: "privat", manual: true, at: noon))
        try expectEqual(TodayAreaStore.decode(enc)?.selection, "privat", "Roundtrip")
      },
      CheckCase("Bereichsfarben: alle sechs ≥ 3:1 auf Insel und s2, dunkel und hell (Bernstein für Privat bleibt)") {
        for (i, slot) in AreaPalette.slots.enumerated() {
          for dark in [true, false] {
            let c = AreaPalette.minContrast(slot, dark: dark)
            print("    Kontrast \(slot.name) \(dark ? "dunkel" : "hell"): \(String(format: "%.2f", c)):1")
            try expect(c >= 3, "\(slot.name) \(dark ? "dunkel" : "hell") nur \(c):1")
          }
          _ = i
        }
        try expectEqual(AreaPalette.slot(6).name, "Blau", "ab dem siebten Bereich wiederholen sich Farben")
        try expectEqual(AreaPalette.nextFreeSlot(used: [0, 1]), 2)
        try expectEqual(AreaPalette.nextFreeSlot(used: [0, 1, 2, 3, 4, 5]), 0)
        try expectEqual(AreaPalette.nextFreeSlot(used: [0, 1, 2, 3, 4, 5, 0]), 1)
      },
    ]
  }

  @MainActor private static var settingsCases: [CheckCase] {
    [
      CheckCase("Einstellungen: Zuordnung Kalender → Bereich (je Apple-Kalender, je Quelle, Verteilen, verwaiste Einträge)") {
        let sources = [CalendarSourceConfig(id: "apple", kind: .apple), CalendarSourceConfig(id: "ms", kind: .microsoft)]
        let cals = [AppleCalendarInfo(id: "work", title: "Büro", account: "iCloud"), AppleCalendarInfo(id: "home", title: "Familie", account: "iCloud")]
        let rows = CalendarAreaLogic.rows(sources: sources, apple: cals)
        try expectEqual(rows.map(\.key), ["apple/work", "apple/home", "ms"])
        var m = ["apple": "privat", "gone/xyz": "arbeit"]
        try expectEqual(CalendarAreaLogic.area(of: "apple/home", in: m), "privat", "erbt von der Quelle")
        m = CalendarAreaLogic.set("arbeit", for: "apple/work", rows: rows, in: m)
        try expectEqual(m["apple/work"], "arbeit")
        try expectEqual(m["apple/home"], "privat", "Quelle auf die Kalender verteilt")
        try expectEqual(m["apple"], nil)
        m = CalendarAreaLogic.set(nil, for: "apple/home", rows: rows, in: m)
        try expectEqual(CalendarAreaLogic.area(of: "apple/home", in: m), nil, "einzelner Kalender ohne Bereich")
        try expectEqual(CalendarAreaLogic.orphans(m, rows: rows, sources: sources), ["gone/xyz"])
        let chosen = CalendarSourceConfig(id: "apple", kind: .apple, config: ["calendarIds": .array([.string("work")])])
        try expectEqual(CalendarAreaLogic.rows(sources: [chosen], apple: cals).map(\.key), ["apple/work"], "nur gelesene Kalender")
      },
      CheckCase("Einstellungen: neue Kategorie bekommt den nächsten freien Farbplatz, Farbe lässt sich ändern") {
        var list = TaskCategoryDef.builtIn
        try expectEqual(TaskCategoryLogic.add(name: "Homelab", symbol: "server.rack", to: &list), nil)
        try expectEqual(list.last?.colorSlot, 2, "Violett")
        try expectEqual(TaskCategoryLogic.add(name: "Garten", symbol: "leaf.fill", to: &list), nil)
        try expectEqual(list.last?.colorSlot, 3)
        TaskCategoryLogic.setColor("garten", slot: 9, in: &list)
        try expectEqual(list.last?.colorSlot, 5, "auf 0…5 begrenzt")
      },
    ]
  }

  // MARK: Vorschauen

  /// Heute mit gewähltem Bereich; `width` schmal (420) oder breit (800 → Seitenfläche), `palette` für hell/dunkel.
  @MainActor private static func shot(_ name: String, selection: String, palette: ThemePalette, width: CGFloat = 470,
                                      hint: String? = nil, height: CGFloat = 1500, s: TabySettings? = nil,
                                      o: Overview? = nil) -> SnapshotSpec {
    SnapshotSpec(name, size: CGSize(width: width, height: height)) {
      Theme.palette = palette
      let fake = FakeServices(sample: false, today: monday)
      fake.current.settings = s ?? settings
      fake.current.overview = o ?? overview
      fake.current.tasks = (o ?? overview).overdueTasks + (o ?? overview).todayTasks
      let model = AppModel(services: fake)
      let view = TodayView(state: fake.current, briefingDoneOn: monday, snapshotArea: (selection, hint, width - 24))
        .tabyPage().environment(\.tabyPageWidth, width)
      return AnyView(view.frame(maxHeight: .infinity, alignment: .top).environmentObject(model).tabyNow(noon)
        .tabyContentCap(4000).environment(\.tabySnapshot, true).background(Theme.palette.island))
    }
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    var many = settings
    for (i, n) in ["Garten", "Verein", "Auto", "Schule", "Reise"].enumerated() {
      many.taskCategories.append(TaskCategoryDef(id: n.lowercased(), name: n, symbol: "tag.fill", colorSlot: 3 + i))
    }
    var specs: [SnapshotSpec] = []
    for (tag, palette) in [("dunkel", ThemePalette.ruhig), ("hell", ThemePalette.pfirsich)] {
      let hint = "Automatisch · Arbeitszeit bis 17:30"
      specs += [
        shot("heute-bereiche-alle-\(tag)", selection: "_all", palette: palette, width: 800),
        shot("heute-bereiche-arbeit-\(tag)", selection: "arbeit", palette: palette, width: 800, hint: hint),
        shot("heute-bereiche-privat-\(tag)", selection: "privat", palette: palette, width: 800),
        shot("heute-bereiche-homelab-\(tag)", selection: "homelab", palette: palette, width: 800),
        shot("heute-bereiche-arbeit-schmal-\(tag)", selection: "arbeit", palette: palette, width: 420),
        shot("heute-bereiche-alle-schmal-\(tag)", selection: "_all", palette: palette, width: 420),
        shot("heute-bereiche-viele-breit-\(tag)", selection: "reise", palette: palette, width: 800, height: 360, s: many),
        shot("heute-bereiche-viele-schmal-\(tag)", selection: "reise", palette: palette, width: 420, height: 360, s: many),
        shot("heute-bereiche-leer-\(tag)", selection: "garten", palette: palette, width: 800, height: 420, s: many),
        shot("heute-bereiche-konflikt-\(tag)", selection: "homelab", palette: palette, width: 470, height: 420),
      ]
    }
    specs.append(SnapshotSpec("heute-bereiche-einstellungen-dunkel", size: CGSize(width: 520, height: 1100)) {
      Theme.palette = .ruhig
      let fake = FakeServices(sample: false, today: monday)
      let model = AppModel(services: fake)
      let sources = [CalendarSourceConfig(id: "ms", kind: .microsoft), CalendarSourceConfig(id: "caldav", kind: .caldav)]
      return AnyView(VStack(alignment: .leading, spacing: 14) {
        TaskCategoriesCard(categories: .constant(defs), paletteOpen: "homelab")
        TodayAreasCard(show: .constant(true), mode: .constant(.byWorkHours), follows: .constant(true))
        CalendarAreaCard(mapping: .constant(settings.calendarCategories), sources: sources, categories: defs).tabyCard()
      }.tabyPage().environmentObject(model).tabyNow(noon).environment(\.tabySnapshot, true).background(Theme.palette.island))
    })
    return specs
  }
}
