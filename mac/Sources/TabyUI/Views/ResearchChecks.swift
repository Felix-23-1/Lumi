// Prüfungen der Recherche-Karte: Ablauf der Phasen, Warnung bei Personendaten, Abbruch, Chat-Befehl, Notch-Zustand.
import Foundation
import TabyCore

/// Merkt sich, was die gespielte Recherche vom Nutzer bekommen hat.
private final class Seen: @unchecked Sendable {
  private let lock = NSLock()
  private var _query = ""
  private var _answer: String?
  var query: String { lock.withLock { _query } }
  var answer: String? { lock.withLock { _answer } }
  func set(query: String) { lock.withLock { _query = query } }
  func set(answer: String?) { lock.withLock { _answer = answer } }
}

private func outcome(_ status: ResearchStatus, message: String = "Fertig.", noteId: String? = nil) -> ResearchOutcome {
  ResearchOutcome(status: status, rounds: 3, costUsd: 0.05, unknownCostResponses: 0, noteId: noteId, noteTitle: noteId.map { _ in "Notiz" },
                  runId: "r", message: message)
}

/// Wartet kurz, bis `condition` stimmt (die Recherche läuft in einem eigenen Task).
@MainActor private func waitUntil(_ what: String, _ condition: () -> Bool) async throws {
  for _ in 0..<200 {
    if condition() { return }
    try? await Task.sleep(nanoseconds: 10_000_000)
  }
  try expect(false, "Zeit abgelaufen: \(what)")
  return
}

enum ResearchUIChecks {
  @MainActor static var cases: [CheckCase] { [
    CheckCase("Recherche-Karte: Eingabe → läuft → Rückfragen → Antwort → fertig, mit Fortschritt und Kosten") {
      let fake = FakeServices(sample: true)
      let seen = Seen()
      fake.researchScript = { query, ask, onEvent in
        seen.set(query: query)
        onEvent(.started(runId: "r"))
        onEvent(.round(1, of: 15)); onEvent(.step("Suche: weclapp")); onEvent(.cost(usd: 0.02))
        seen.set(answer: await ask(["Wie viele Nutzer?"]))
        onEvent(.round(2, of: 15)); onEvent(.step("Lese: weclapp.com")); onEvent(.cost(usd: 0.07))
        return outcome(.done, message: "Fertig. Die Notiz „Notiz“ ist gespeichert.", noteId: "n1")
      }
      let session = ResearchSession(services: fake)
      var finished: ResearchOutcome?
      session.onFinished = { finished = $0 }
      try expectEqual(session.phase, .input)
      try expect(!session.canSubmitQuery, "leere Eingabe: nicht sendbar")
      session.queryDraft = "Können wir weclapp per Handy steuern?"
      session.submitQuery()
      try expectEqual(session.phase, .running)
      try await waitUntil("Rückfrage") { session.phase == .asking }
      try expectEqual(session.questions, ["Wie viele Nutzer?"])
      try expectEqual(seen.query, "Können wir weclapp per Handy steuern?")
      try expect(!session.canSubmitAnswer, "leere Antwort: nicht sendbar")
      session.answerDraft = "- 25 Nutzer"
      session.submitAnswer()
      try await waitUntil("Ende") { session.phase == .finished }
      try expectEqual(seen.answer, "- 25 Nutzer")
      try expectEqual(session.steps, ["Suche: weclapp", "Antwort gesendet", "Lese: weclapp.com"])
      try expectEqual(session.roundLine, "Runde 2 von 15")
      try expect(abs(session.costUsd - 0.05) < 1e-9, "Endkosten aus dem Ergebnis: \(session.costUsd)")
      try expect(session.costLine.contains("ca.") && session.costLine.hasSuffix("von 0,33 $"), session.costLine)
      try expectEqual(finished?.noteId, "n1", "Abschluss gemeldet")
      session.reset()
      try expectEqual(session.phase, .input, "Neue Recherche")
      try expectEqual(session.queryDraft, "")
    },
    CheckCase("Recherche-Karte: Personendaten in der Anfrage warnen, schwärzen oder zurück") {
      let fake = FakeServices(sample: true)
      let seen = Seen()
      fake.researchScript = { query, _, _ in seen.set(query: query); return outcome(.done) }
      let session = ResearchSession(services: fake)
      session.queryDraft = "Frag Herrn Meier unter m.meier@kunde.de, wie das bei weclapp geht"
      session.submitQuery()
      try expectEqual(session.phase, .warning, "nichts ging raus")
      try expect(session.warning?.summary == "1 E-Mail-Adresse", session.warning?.summary ?? "")
      try expect(session.warning?.redacted.contains("[E-MAIL]") == true, "Vorschau geschwärzt")
      try expectEqual(seen.query, "", "vor der Entscheidung wurde nichts gesendet")
      session.resolveWarning(.back)
      try expectEqual(session.phase, .input, "zurück zur Eingabe")
      try expect(session.queryDraft.contains("m.meier@kunde.de"), "Text bleibt zum Bearbeiten stehen")
      session.submitQuery()
      session.resolveWarning(.redact)
      try await waitUntil("Ende") { session.phase == .finished }
      try expect(seen.query.contains("[E-MAIL]") && !seen.query.contains("kunde.de"), "geschwärzt gesendet: \(seen.query)")
    },
    CheckCase("Recherche-Karte: „Trotzdem senden“ schickt die Anfrage unverändert") {
      let fake = FakeServices(sample: true)
      let seen = Seen()
      fake.researchScript = { query, _, _ in seen.set(query: query); return outcome(.done) }
      let session = ResearchSession(services: fake)
      session.queryDraft = "Support-Nummer 0800 1234567 prüfen"
      session.submitQuery()
      try expectEqual(session.phase, .warning)
      session.resolveWarning(.sendAnyway)
      try await waitUntil("Ende") { session.phase == .finished }
      try expectEqual(seen.query, "Support-Nummer 0800 1234567 prüfen")
    },
    CheckCase("Recherche-Karte: Personendaten in einer Antwort gehen nur geschwärzt weiter") {
      let fake = FakeServices(sample: true)
      let seen = Seen()
      fake.researchScript = { _, ask, _ in seen.set(answer: await ask(["Wer ist Ansprechpartner?"])); return outcome(.done) }
      let session = ResearchSession(services: fake)
      session.queryDraft = "Frage"
      session.submitQuery()
      try await waitUntil("Rückfrage") { session.phase == .asking }
      session.answerDraft = "Herr Lang, lang@firma.de"
      session.submitAnswer()
      try expectEqual(session.phase, .warning)
      try expectEqual(session.warning?.source, .answer)
      session.resolveWarning(.back)
      try expectEqual(session.phase, .asking, "zurück zur Antwort")
      session.submitAnswer()
      session.resolveWarning(.redact)
      try await waitUntil("Ende") { session.phase == .finished }
      try expectEqual(seen.answer, "Herr Lang, [E-MAIL]")
    },
    CheckCase("Recherche-Karte: Abbruch während der Rückfrage beendet sauber, in der Eingabe passiert nichts") {
      let fake = FakeServices(sample: true)
      fake.researchScript = { _, ask, _ in
        let a = await ask(["Wie?"])
        return a == nil ? outcome(.cancelled, message: "Recherche abgebrochen.") : outcome(.done)
      }
      let session = ResearchSession(services: fake)
      session.cancel()
      try expectEqual(session.phase, .input, "nichts läuft: nichts passiert")
      session.queryDraft = "Frage"
      session.submitQuery()
      try await waitUntil("Rückfrage") { session.phase == .asking }
      session.cancel()
      try await waitUntil("Ende") { session.phase == .finished }
      try expectEqual(session.outcome?.status, .cancelled)
      session.reset()
      try expectEqual(session.phase, .input)
    },
    CheckCase("Recherche-Karte: Zurücksetzen mitten in der Recherche ist nicht möglich") {
      let fake = FakeServices(sample: true)
      fake.researchScript = { _, ask, _ in _ = await ask(["Wie?"]); return outcome(.done) }
      let session = ResearchSession(services: fake)
      session.queryDraft = "Frage"
      session.submitQuery()
      try await waitUntil("Rückfrage") { session.phase == .asking }
      session.reset()
      try expectEqual(session.phase, .asking, "läuft weiter")
      session.cancel()
      try await waitUntil("Ende") { session.phase == .finished }
    },
    CheckCase("Chat: /recherche öffnet die Karte, auch mit Frage; andere Texte bleiben Chat") {
      try expectEqual(ChatController.researchCommand("/recherche"), "")
      try expectEqual(ChatController.researchCommand("/Recherche  Können wir das?"), "Können wir das?")
      try expectEqual(ChatController.researchCommand("/rechercheXYZ"), nil)
      try expectEqual(ChatController.researchCommand("Mach eine Recherche"), nil)
      let fake = FakeServices(sample: true)
      let model = AppModel(services: fake)
      var opened: String??
      model.onOpenResearch = { opened = .some($0) }
      let chat = ChatController()
      chat.input = "/recherche KI im Lager"
      chat.send(model)
      try expectEqual(opened, .some("KI im Lager"))
      try expectEqual(chat.input, "", "Eingabe geleert")
      try expect(!chat.thinking, "kein Chat-Aufruf")
    },
    CheckCase("Notch: Recherche-Karte öffnet die Erfassungsgröße, Schließen und andere Karten setzen sie zurück") {
      let s = ShellSnapshots.store { _, _ in }
      s.openResearch()
      try expectEqual(s.mode, .capture, "wächst wie die Erfassung")
      try expect(s.researchOpen, "Recherche-Karte aktiv")
      s.close()
      try expect(!s.researchOpen, "Schließen setzt zurück")
      s.openResearch()
      s.openCapture()
      try expect(!s.researchOpen, "Erfassung ersetzt die Recherche-Karte")
    },
  ] }
}
