// Prüfungen für den Tagesstatus der Seitenspalte (Sources/TabyUI/Shell/SidebarStatus.swift). Feste Zeit, keine Uhr.
import Foundation
import TabyCore

enum SidebarStatusChecks {
  @MainActor static var cases: [CheckCase] {
    let now = LocalTime.parse("2026-10-11T14:52")!
    let task = { (id: String) in TabyTask(id: id, title: id, createdAt: "2026-10-10") }
    let event = { (id: String, start: String, allDay: Bool) in
      CalendarEvent(id: id, sourceId: "s", title: id, start: start, allDay: allDay)
    }
    func make(_ s: AppState?, agent: Bool = false, thinking: Bool = false) -> SidebarStatus {
      SidebarStatus.make(state: s, agentPending: agent, isThinking: thinking, now: now)
    }

    return [
      CheckCase("Tagesstatus: Freigabe schlägt alles, Denken kommt danach") {
        var s = AppState()
        s.focus = FocusSession(id: "f", title: "Fokus", startedAt: "2026-10-11T14:00", endsAt: "2026-10-11T15:00", minutes: 60)
        s.timers = [TabyTimer(id: "t", label: "Tee", endsAt: "2026-10-11T14:55")]
        s.overview.overdueTasks = [task("x")]
        try expectEqual(make(s, agent: true, thinking: true), .attention, "Freigabe vor Denken")
        try expectEqual(make(s, thinking: true), .thinking, "Denken vor Fokus")
        try expectEqual(make(s), .focus(title: "Fokus", left: 480, minutesLeft: 8), "Fokus vor Timer und Aufgaben")
      },
      CheckCase("Tagesstatus: Fokus vor Timer, Timer vor Aufgaben") {
        var s = AppState()
        s.timers = [TabyTimer(id: "t", label: "  ", endsAt: "2026-10-11T14:55")]
        s.overview.todayTasks = [task("a")]
        try expectEqual(make(s), .timer(label: "Timer", left: 180), "Timer vor Aufgaben, leeres Label wird Timer")
        try expectEqual(make(s).line1, "Timer · 3:00")
        try expectEqual(make(s).target, .today, "Timer-Ziel")
      },
      CheckCase("Tagesstatus: Fokus-Restminuten aufgerundet, Pause hält die Zeit") {
        var s = AppState()
        var f = FocusSession(id: "f", title: "Schreiben", startedAt: "2026-10-11T14:00", endsAt: "2026-10-11T15:00", minutes: 60)
        s.focus = f
        try expectEqual(make(s).glyph, .text("08:00"), "Restzeit mm:ss")
        try expectEqual(make(s).line1, "Fokus · noch 8 Min")
        try expectEqual(make(s).line2, "Schreiben")
        try expectEqual(make(s).target, .tasks, "Fokus-Ziel")
        f.pausedAt = "2026-10-11T14:50"
        s.focus = f
        try expectEqual(make(s), .focus(title: "Schreiben", left: 600, minutesLeft: 10), "angehalten: Stand beim Anhalten")
      },
      CheckCase("Tagesstatus: überfällig schlägt Zählung, Warnfarbe nur bei überfällig") {
        var s = AppState()
        s.overview.overdueTasks = [task("u")]
        s.overview.todayTasks = [task("a"), task("b")]
        let o = make(s)
        try expectEqual(o, .overdue(overdue: 1, open: 3, nextTime: nil), "überfällig + heute")
        try expectEqual(o.glyph, .text("3"), "Zahl aller offenen")
        try expectEqual(o.line1, "1 überfällig")
        try expectEqual(o.line2, "3 offen")
        try expect(o.isWarning, "Warnfarbe")
        try expectEqual(o.target, .tasks)
        s.overview.overdueTasks = []
        let c = make(s)
        try expectEqual(c, .count(2, nextTime: nil), "nur heute")
        try expectEqual(c.line1, "2 Aufgaben heute")
        try expect(!c.isWarning, "heute ohne Warnfarbe")
      },
      CheckCase("Tagesstatus: Singular bei einer Aufgabe heute") {
        var s = AppState()
        s.overview.todayTasks = [task("a")]
        try expectEqual(make(s).line1, "1 Aufgabe heute")
        try expectEqual(make(s).line2, "Keine Termine mehr")
      },
      CheckCase("Tagesstatus: nächster Termin nach jetzt, ganztägige und vergangene zählen nicht") {
        var s = AppState()
        s.overview.todayTasks = [task("a")]
        s.overview.eventsToday = [event("alt", "2026-10-11T09:00", false),
                                  event("ganz", "2026-10-11T23:00", true),
                                  event("spaet", "2026-10-11T16:30", false),
                                  event("frueh", "2026-10-11T15:10", false)]
        try expectEqual(make(s).line2, "Nächster Termin 15:10", "frühester künftiger zeitgebundener Termin")
        s.overview.overdueTasks = [task("u")]
        try expectEqual(make(s).line2, "2 offen · Termin 15:10", "überfällig mit Termin")
        s.overview.eventsToday = [event("alt", "2026-10-11T09:00", false)]
        s.overview.overdueTasks = []
        try expectEqual(make(s).line2, "Keine Termine mehr", "nur vergangener Termin")
      },
      CheckCase("Tagesstatus: ruhig ohne und mit morgigem Termin") {
        let calm = make(AppState())
        try expectEqual(calm.glyph, .check, "Haken")
        try expectEqual(calm.line1, "Alles frei für heute")
        try expectEqual(calm.line2, "Genieß den Tag", "ohne Termin morgen")
        try expectEqual(calm.target, .today)
        try expectEqual(make(nil), calm, "ohne Zustand wie ruhig")

        var s = AppState()
        s.overview.eventsUpcoming = [event("uebermorgen", "2026-10-13T08:00", false),
                                     event("ganztags", "2026-10-12T00:00", true),
                                     event("Standup", "2026-10-12T09:30", false)]
        try expectEqual(make(s).line2, "Morgen 09:30 Standup", "frühester zeitgebundener Termin morgen")
        s.overview.eventsUpcoming = [event("ganztags", "2026-10-12", true)]
        try expectEqual(make(s).line2, "Genieß den Tag", "ganztägig morgen zählt nicht")
      },
      CheckCase("Tagesstatus: Klick-Ziele") {
        var s = AppState()
        try expectEqual(SidebarStatus.attention.target, .agents)
        try expectEqual(SidebarStatus.thinking.target, .chat)
        try expectEqual(make(s, thinking: false).target, .today)
        s.overview.todayTasks = [task("a")]
        try expectEqual(make(s).target, .tasks)
      },
      CheckCase("Tagesstatus: Zeile 2 bei Fokus und Denken") {
        try expectEqual(SidebarStatus.thinking.line1, "Lumi denkt …")
        try expectEqual(SidebarStatus.thinking.line2, "Antwort kommt im Chat")
        try expectEqual(SidebarStatus.attention.line2, "Befehl freigeben")
        try expectEqual(SidebarStatus.attention.glyph, .dot)
        try expectEqual(SidebarStatus.thinking.glyph, .dots)
      },
    ]
  }
}
