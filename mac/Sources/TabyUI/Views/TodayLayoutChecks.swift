// Prüfungen für die Aufteilung der Heute-Seite.
import Foundation
import TabyCore

enum TodayLayoutChecks {
  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Heute: Menü hat Timer, Briefing, Pause, Meeting, Aufgabe, Wochenrückblick, Einstellungen; Musik nur im Leerlauf, Statistik nur mit Fokuszeit") {
        let base: [TodayLayoutLogic.MenuEntry] = [.timer, .readAloud, .pause, .meeting, .newTask, .weeklyReview, .settings]
        try expectEqual(TodayLayoutLogic.menuEntries(focusMinutesToday: 0), base)
        try expectEqual(TodayLayoutLogic.menuEntries(focusMinutesToday: 50), base + [.focusStats])
        try expectEqual(TodayLayoutLogic.menuEntries(focusMinutesToday: 0, musicIdle: true), base + [.music])
      },
      CheckCase("Heute: Vorlesen-Eintrag wird beim Sprechen zum Stopp") {
        try expectEqual(TodayLayoutLogic.readAloudTitle(speaking: false), "Vorlesen")
        try expectEqual(TodayLayoutLogic.readAloudTitle(speaking: true), "Vorlesen beenden")
      },
      CheckCase("Heute: Meeting-Abschnitt nur bei Termin oder offener Karte") {
        try expect(!TodayLayoutLogic.showsMeetingSection(hasTarget: false, hasOpenCard: false), "leer")
        try expect(TodayLayoutLogic.showsMeetingSection(hasTarget: true, hasOpenCard: false), "Termin")
        try expect(TodayLayoutLogic.showsMeetingSection(hasTarget: false, hasOpenCard: true), "Karte")
      },
    ]
  }
}
