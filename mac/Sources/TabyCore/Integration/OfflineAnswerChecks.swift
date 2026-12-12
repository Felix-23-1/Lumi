// Prüfungen „Antworten ohne Modell“: Erkennung, Antworttexte mit fester Uhr, Modellfehler → Rückfall.
import Foundation

@MainActor
enum OfflineAnswerChecks {
  static func ask(_ svc: CoreServices, _ text: String) async throws -> String? {
    try await svc.chatSend(text).last?.content
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Offline-Antworten: Erkennung der fünf Standardfragen, Tippfehler, Unbekanntes und Befehle") {
        let table: [(String, OfflineAnswers.Kind?)] = [
          ("Was steht heute an?", .today), ("was steht heut an", .today), ("Überblick bitte", .today),
          ("Was steht diese Woche an?", .week), ("Termine diese Woche", .week), ("was steht diese woce an", .week),
          ("Gibt es Konflikte?", .conflicts), ("habe ich Konfilkte heute", .conflicts), ("Überschneidungen?", .conflicts),
          ("Was jetzt?", .whatNow), ("Was soll ich als Nächstes tun?", .whatNow), ("nächste Aufgabe", .whatNow),
          ("Wann habe ich Zeit?", .freeTime), ("freie Zeit heute", .freeTime), ("Wo ist eine Lücke?", .freeTime),
          ("Wie ist das Wetter?", nil), ("Schreib eine Mail an Anna", nil), ("Leg eine Aufgabe für heute an", nil),
          ("Was ist am Freitag?", nil),
        ]
        for (text, kind) in table { try expectEqual(OfflineAnswers.kind(of: text), kind, text) }
      },

      CheckCase("Offline-Antworten: ohne Modell kommen Termine, Konflikte, Was jetzt und freie Zeit aus dem Code") {
        let (svc, _, _) = try modRig()
        // Uhr: Montag 2026-10-12 08:00.
        _ = await svc.addEvent(AddEventRequest(event: NewEvent(title: "Standup", start: "2026-10-12T09:00", end: "2026-10-12T10:00")))
        _ = await svc.addEvent(AddEventRequest(event: NewEvent(title: "Zahnarzt", start: "2026-10-12T09:30", end: "2026-10-12T10:30"),
                                               allowConflict: true))
        _ = await svc.addEvent(AddEventRequest(event: NewEvent(title: "Review", start: "2026-10-14T14:00", end: "2026-10-14T15:00")))
        _ = await svc.addTask(title: "Steuer", notes: nil, due: "2026-10-10")
        let todayRaw = try await ask(svc, "Was steht heute an?")
        let today = try expectNotNil(todayRaw)
        try expect(today.contains("Standup") && today.contains("Steuer") && today.hasSuffix("Ohne KI beantwortet."), today)
        let weekRaw = try await ask(svc, "Was steht diese Woche an?")
        let week = try expectNotNil(weekRaw)
        try expect(week.contains("Mi 14.10. 14:00 Review"), week)
        let conflictsRaw = try await ask(svc, "Gibt es Konflikte?")
        let conflicts = try expectNotNil(conflictsRaw)
        try expect(conflicts.contains("Standup") && conflicts.contains("Zahnarzt"), conflicts)
        let nowRaw = try await ask(svc, "Was jetzt?")
        let now = try expectNotNil(nowRaw)
        try expect(now.contains("Als Nächstes: Steuer"), now)
        let freeRaw = try await ask(svc, "Wann habe ich Zeit?")
        let free = try expectNotNil(freeRaw)
        try expect(free.contains("08:00–09:00") && free.contains("10:30–20:00"), free)
        let unknownRaw = try await ask(svc, "Erzähl einen Witz")
        let unknown = try expectNotNil(unknownRaw)
        try expect(unknown.contains("Kein Modell konfiguriert") && unknown.contains("Was jetzt?"), unknown)
      },

      CheckCase("Offline-Antworten: scheitert der Modellaufruf, antwortet der Code; Unbekanntes wirft weiter") {
        let (svc, _, stub) = try modRig(modelReplies: [.json(status: 500, body: #"{"error":{"message":"mock"}}"#),
                                                         .json(status: 500, body: #"{"error":{"message":"mock"}}"#)])
        _ = await svc.updateSettings(SettingsPatch(llmBaseUrl: stub!.baseUrl, llmModel: "m",
                                                   cloudConsentAt: PrivacyChecks.consent(for: stub!.baseUrl)), apiKey: "k")
        let out = try await svc.chatSend("Was steht heute an?")
        try expect(out.last?.content?.hasSuffix("Ohne KI beantwortet.") == true, "kein Rückfall")
        let stored = await svc.state().messages
        try expectEqual(stored.filter { $0.role == .user }.count, 1)
        do {
          _ = try await svc.chatSend("Erzähl einen Witz")
          throw fail("sollte den Modellfehler werfen")
        } catch is LlmError {}
      },
    ]
  }
}
