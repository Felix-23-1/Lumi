// Prüfungen für den Vorschlags-Kanal (feste Uhr, Speicher im Arbeitsspeicher).
import Foundation

enum SuggestionChannelChecks {
  private static let t0 = LocalTime.parse("2026-10-12T09:00")!
  private static func at(_ min: Int) -> Date { t0.addingTimeInterval(TimeInterval(min * 60)) }

  @MainActor private static func sug(_ kind: SuggestionKind, _ key: String, urgent: Bool = false, mute: String? = nil,
                                     remember: Bool = false, created: Int = 0, valid: Int = 600,
                                     log: LogBox) -> Suggestion {
    Suggestion(kind: kind, key: key, muteKey: mute, rememberAsked: remember, urgent: urgent, createdAt: at(created),
               validUntil: at(valid)) { log.shown.append(key) }
  }

  @MainActor final class LogBox { var shown: [String] = [] }

  @MainActor private static func run(_ c: inout SuggestionChannel, _ new: [Suggestion], _ min: Int, silenced: Bool = false) -> [String] {
    let out = c.tick(new: new, now: at(min), silenced: silenced, day: "2026-10-12")
    out.forEach { $0.deliver() }
    return out.map(\.key)
  }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Vorschlags-Kanal: Rangfolge Termin > Agent > Überfällig > Mail > Woche > Rest, eine je 30 Min") {
      let log = LogBox()
      var c = SuggestionChannel()
      let all = [sug(.other, "rest", log: log), sug(.weeklyReview, "woche", log: log), sug(.importantMail, "mail", log: log),
                 sug(.overdue, "ueberfaellig", log: log), sug(.agentWaiting, "agent", log: log), sug(.meetingSoon, "termin", log: log)]
      try expectEqual(run(&c, all, 0), ["termin"], "zuerst der Termin")
      try expectEqual(run(&c, [], 10), [], "10 Min später: gedrosselt")
      try expectEqual(run(&c, [], 29), [], "29 Min: gedrosselt")
      var order = ["termin"]
      for m in [30, 60, 90, 120] { order += run(&c, [], m) }
      try expectEqual(order, ["termin", "agent", "ueberfaellig", "mail", "woche"], "danach je 30 Min die nächste")
      try expectEqual(run(&c, [], 150), ["rest"], "zuletzt der Rest (gilt noch)")
    },
    CheckCase("Vorschlags-Kanal: dringend geht durch Drosselung und Ruhe") {
      let log = LogBox()
      var c = SuggestionChannel()
      _ = run(&c, [sug(.overdue, "a", log: log)], 0)
      let out = run(&c, [sug(.overdue, "b", log: log), sug(.meetingSoon, "gleich", urgent: true, log: log)], 5, silenced: true)
      try expectEqual(out, ["gleich"], "dringend im Fokus und innerhalb der 30 Min; b bleibt zurück")
      try expectEqual(c.heldCount, 1)
    },
    CheckCase("Vorschlags-Kanal: Fokus hält zurück, danach kommt die wichtigste, Veraltetes fällt weg") {
      let log = LogBox()
      var c = SuggestionChannel()
      let mail = sug(.importantMail, "mail", valid: 20, log: log)
      let over = sug(.overdue, "ueber", valid: 600, log: log)
      let week = sug(.weeklyReview, "woche", valid: 600, log: log)
      try expectEqual(run(&c, [mail, week, over], 0, silenced: true), [], "im Fokus nichts")
      try expectEqual(run(&c, [], 10, silenced: true), [], "weiter nichts")
      try expectEqual(run(&c, [], 25), ["ueber"], "danach nur die wichtigste; Mail ist veraltet")
      try expectEqual(run(&c, [], 60), ["woche"], "die Wochenfrage kommt nach der Drosselung")
      try expectEqual(run(&c, [], 120), [], "sonst nichts")
      try expectEqual(log.shown, ["ueber", "woche"])
    },
    CheckCase("Vorschlags-Kanal: gleicher Anlass nur einmal; schon gefragt und nicht mehr fragen überleben den Neustart") {
      let store = try Store.inMemory(clock: ControllableClock("2026-10-12T09:00"))
      let log = LogBox()
      var c = SuggestionChannel(memory: store.loadSuggestionMemory())
      let first = run(&c, [sug(.overdue, "overdue:t1:2026-10-12", mute: "overdue:t1", remember: true, log: log),
                           sug(.overdue, "overdue:t1:2026-10-12", mute: "overdue:t1", remember: true, log: log)], 0)
      try expectEqual(first, ["overdue:t1:2026-10-12"], "Duplikat fällt weg")
      c.mute("overdue:t2")
      store.saveSuggestionMemory(c.memory)
      // „Neustart“: neue Instanz auf demselben Store
      var d = SuggestionChannel(memory: store.loadSuggestionMemory())
      let again = run(&d, [sug(.overdue, "overdue:t1:2026-10-12", mute: "overdue:t1", remember: true, log: log),
                           sug(.overdue, "overdue:t2:2026-10-12", mute: "overdue:t2", remember: true, log: log),
                           sug(.overdue, "overdue:t3:2026-10-12", mute: "overdue:t3", remember: true, log: log)], 60)
      try expectEqual(again, ["overdue:t3:2026-10-12"], "t1 schon gefragt, t2 nicht mehr fragen")
      var e = SuggestionChannel(memory: store.loadSuggestionMemory())
      let nextDay = e.tick(new: [sug(.overdue, "overdue:t1:2026-10-13", mute: "overdue:t1", remember: true, valid: 2000, log: log)],
                           now: at(60 * 24), silenced: false, day: "2026-10-13")
      try expectEqual(nextDay.map(\.key), ["overdue:t1:2026-10-13"], "am nächsten Tag darf t1 wieder kommen")
    },
  ] }
}
