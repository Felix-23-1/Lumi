// Prüfungen: Hermes-Chat (Plan S1). Grenzen: Modell und Hermes per HTTP-Attrappe, Schlüsselbund im Speicher, Uhr steuerbar,
// Karten wie in der Insel per confirmAction. Nichts davon ersetzt die eigene Logik.
import Foundation

@MainActor
enum HermesChatChecks {
  typealias C = ConnectionMessagingChecks
  typealias T = ChatThreadChecks

  static let hermesAnswer = #"{"choices":[{"message":{"role":"assistant","content":"nginx läuft seit 12 Tagen"}}]}"#

  struct Setup {
    let r: C.Rig
    let hermes: StubServer
    let model: StubServer
  }

  /// `model` antwortet nur, wenn Lumi gefragt wird; `hermes` ist der Hermes-Server. `ready: false` = kein Schlüssel.
  static func setup(model: [StubReply] = [StubServer.text("Lumi sagt etwas.")], confirm: HermesConfirmMode = .always,
                    ready: Bool = true, hermesScript: [StubReply]? = nil) async throws -> Setup {
    let hermes = StubServer(hermesScript ?? [.json(status: 200, body: hermesAnswer)])
    let r = try await C.rig(model: model, hook: hermes,
                            connections: ConnectionSettings(hermesApiURL: "https://\(hermes.host)", hermesConfirm: confirm))
    if ready { _ = try r.svc.connectionSecret(HermesAPI.keychainAccount).set("k") }
    return Setup(r: r, hermes: hermes, model: try expectNotNil(r.model, "Modell-Stub"))
  }

  static func kind(_ svc: CoreServices, _ id: String) -> ChatThreadKind? { svc.store.chatThreads.get(id)?.kind }

  /// Aufträge, die der Hermes-Server bekommen hat (Text der Nutzer-Nachricht je Anfrage).
  static func tasks(_ hermes: StubServer) -> [String] {
    hermes.requests.compactMap { $0.body?["messages"]?.arrayValue?.last?["content"]?.stringValue }
  }

  static let down = StubReply.transportError(.cannotConnectToHost)
  static let ok = StubReply.json(status: 200, body: hermesAnswer)

  static func userCount(_ svc: CoreServices, _ id: String) throws -> Int {
    try svc.store.messages.list(limit: 100, thread: id).filter { $0.role == .user }.count
  }

  static var cases: [CheckCase] { retryCases + baseCases }

  static var retryCases: [CheckCase] {
    [
      CheckCase("Hermes-Fehlerzeile: nur bekannte Fehlersätze zählen, auch nach einer bestätigten Karte („Nicht möglich: …“)") {
        for t in ["Hermes ist nicht erreichbar.", "Hermes lehnt den Schlüssel ab.", "Hermes antwortete mit Status 502.", "Nicht gesendet.",
                  "Nicht möglich: Hermes ist nicht erreichbar.", "Abgebrochen."] {
          try expect(HermesChatRules.failureLine(t) != nil, t)
        }
        try expectEqual(HermesChatRules.failureLine("Nicht möglich: Hermes ist nicht erreichbar."), "Hermes ist nicht erreichbar.")
        for t in ["Alles klar.", "Hermes:\nnginx läuft", "Hermes antwortete mit Status", "Nicht möglich: Der Termin liegt in der Vergangenheit.", ""] {
          try expect(HermesChatRules.failureLine(t) == nil, t)
        }
      },

      CheckCase("Hermes-Fehlerzeile: Hermes-Chat – Fehler, „Nochmal senden“ sendet genau einen neuen Auftrag, die Nutzernachricht steht nur einmal") {
        let s = try await setup(hermesScript: [down, ok])
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("/hermes Prüfe den Server")
        try expectEqual(T.texts(svc, id).last, "Hermes ist nicht erreichbar.")
        try expect(svc.canResendHermes(id).ok, "Fehler zuletzt: erneut senden möglich")
        let out = try await svc.hermesResend(onPartial: nil)
        try expectEqual(s.hermes.requests.count, 2, "genau ein neuer Auftrag")
        try expectEqual(tasks(s.hermes), ["Prüfe den Server", "Prüfe den Server"], "derselbe Auftrag")
        try expectEqual(try userCount(svc, id), 1, "Nutzernachricht nur einmal")
        try expect(!out.contains { $0.role == .user }, "Rückgabe ohne Nutzernachricht")
        try expect(T.texts(svc, id).last?.contains("nginx läuft seit 12 Tagen") == true || svc.store.messages.list(limit: 5, thread: id).contains { ($0.content ?? "").contains("nginx") }, "Antwort steht im Chat")
        try expectEqual(s.model.requests.count, 0, "Lumis Modell bleibt still")
        // Danach steht kein Fehler mehr zuletzt: ein zweiter Klick sendet nichts.
        _ = try await svc.hermesResend(onPartial: nil)
        try expectEqual(s.hermes.requests.count, 2, "kein Doppelsenden")
        try expectEqual(try svc.store.audit.list(limit: 50).filter { $0.tool == "ask_hermes" }.count, 2, "beide Aufträge im Protokoll")
      },

      CheckCase("Hermes-Fehlerzeile: „/hermes“ im normalen Chat – Fehler, erneut senden, kein zweiter Eintrag, Chat bleibt normal") {
        let s = try await setup(hermesScript: [.json(status: 401, body: "{}"), ok])
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("Hallo")
        _ = try await svc.chatSend("/hermes prüfe den Server")
        try expectEqual(T.texts(svc, id).last, "Hermes lehnt den Schlüssel ab.")
        let before = try userCount(svc, id)
        _ = try await svc.hermesResend(onPartial: nil)
        try expectEqual(try userCount(svc, id), before, "keine zweite Nutzernachricht")
        try expectEqual(tasks(s.hermes), ["prüfe den Server", "prüfe den Server"])
        try expectEqual(kind(svc, id), .normal)
        // Ein Fehler eines anderen Auftrags (kein „/hermes“ davor) bekommt keine Aktion.
        _ = try await svc.chatSend("Wie wird das Wetter?")
        try expect(!svc.canResendHermes(id).ok)
      },

      CheckCase("Hermes-Fehlerzeile: bei „Immer fragen“ kommt nach „Nochmal senden“ wieder die Rückfrage, vorher geht nichts raus") {
        let s = try await setup(confirm: .manual, hermesScript: [down, ok])
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("/hermes Prüfe den Server")
        let card = try expectNotNil(svc.pending.first?.confirmation, "Karte")
        _ = await svc.confirmAction(card.id)
        try expectEqual(s.hermes.requests.count, 1)
        try expect(HermesChatRules.failureLine(T.texts(svc, id).last ?? "") != nil, "Fehlerzeile: \(T.texts(svc, id))")
        _ = try await svc.hermesResend(onPartial: nil)
        try expectEqual(s.hermes.requests.count, 1, "vor der Bestätigung geht nichts raus")
        try expectEqual(svc.pending.count, 1, "wieder eine Karte")
        try expectEqual(try userCount(svc, id), 1, "Nutzernachricht nur einmal")
        // Solange die Karte wartet, sendet ein zweiter Klick nichts.
        _ = try await svc.hermesResend(onPartial: nil)
        try expectEqual(svc.pending.count, 1)
        let again = try expectNotNil(svc.pending.first?.confirmation)
        let done = await svc.confirmAction(again.id)
        try expect(done.isOk, done.errorMessage ?? "")
        try expectEqual(s.hermes.requests.count, 2)
        try expectEqual(try userCount(svc, id), 1)
      },

      CheckCase("Hermes-Fehlerzeile: Ablehnen („Nicht gesendet.“) lässt sich erneut senden; Notaus sperrt „Nochmal senden“ und „Verbindung prüfen“") {
        let s = try await setup(confirm: .manual)
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("/hermes Prüfe den Server")
        await svc.rejectAction(try expectNotNil(svc.pending.first?.confirmation).id)
        try expectEqual(T.texts(svc, id).last, "Nicht gesendet.")
        _ = try await svc.hermesResend(onPartial: nil)
        try expectEqual(svc.pending.count, 1, "wieder gefragt")
        await svc.rejectAction(try expectNotNil(svc.pending.first?.confirmation).id)
        _ = await svc.emergencyStop()
        do {
          _ = try await svc.hermesResend(onPartial: nil)
          throw CheckFailure(message: "Notaus: nichts darf rausgehen", location: "")
        } catch let e as LlmError { try expectEqual(e.message, ToolRegistry.lockedMessage) }
        try expectEqual(s.hermes.requests.count, 0)
        try expectEqual(svc.pending.count, 0)
        let r1 = await svc.checkHermes()
        try expectEqual(r1, .failed(ToolRegistry.lockedMessage))
        try expectEqual(s.hermes.requests.count, 0, "auch die Prüfung sendet nichts")
      },

      CheckCase("Hermes-Fehlerzeile: „Verbindung prüfen“ – erfolgreich, fehlgeschlagen, nicht eingerichtet; ändert den Chat nicht") {
        let good = try await setup()
        let r2 = await good.r.svc.checkHermes()
        try expectEqual(r2, .ok)
        try expectEqual(good.hermes.requests.count, 1)
        let bad = try await setup(hermesScript: [.json(status: 401, body: "{}")])
        let r3 = await bad.r.svc.checkHermes()
        try expectEqual(r3, .failed("Hermes lehnt den Schlüssel ab."))
        let down = try await setup(hermesScript: [down])
        let r4 = await down.r.svc.checkHermes()
        try expectEqual(r4, .failed("Hermes ist nicht erreichbar."))
        let none = try await setup(ready: false)
        let r5 = await none.r.svc.checkHermes()
        try expectEqual(r5, .notSetUp)
        try expectEqual(none.hermes.requests.count, 0, "ohne Einrichtung geht nichts raus")
        try expectEqual(try userCount(good.r.svc, good.r.svc.chatRuntime.activeThread), 0, "keine Nachricht im Chat")
      },
    ]
  }

  static var baseCases: [CheckCase] {
    [
      CheckCase("Hermes-Chat: erste Nachricht „/hermes“ im neuen Chat macht ihn zum Hermes-Chat, ohne Vorsatz gespeichert, Titel aus den Worten dahinter") {
        let s = try await setup()
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        let out = try await svc.chatSend("/hermes Prüfe den Server: läuft nginx noch?")
        try expectEqual(kind(svc, id), .hermes)
        try expectEqual(svc.store.chatThreads.get(id)?.title, "Prüfe den Server: läuft nginx noch?")
        try expectEqual(out.first?.content, "Prüfe den Server: läuft nginx noch?", "Nachricht ohne /hermes")
        try expectEqual(T.texts(svc, id).first, "Prüfe den Server: läuft nginx noch?")
        try expectEqual(tasks(s.hermes), ["Prüfe den Server: läuft nginx noch?"], "Hermes bekommt nur den Auftragstext")
        try expectEqual(s.model.requests.count, 0, "Lumis Modell antwortet nicht dazwischen")
        try expect(T.texts(svc, id).contains { $0.contains("nginx läuft seit 12 Tagen") }, "Antwort steht im Chat")
        try expect(svc.chatRuntime.pendingNew == nil, "Chat hat eine Zeile")
      },

      CheckCase("Hermes-Chat: Folgenachricht ohne Vorsatz geht an Hermes, das Modell wird nicht aufgerufen; Fremdtext bleibt entschärft") {
        let s = try await setup()
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("/hermes Prüfe den Server")
        _ = try await svc.chatSend("Und seit wann ist das so?")
        try expectEqual(tasks(s.hermes), ["Prüfe den Server", "Und seit wann ist das so?"])
        try expectEqual(s.model.requests.count, 0, "kein Modellaufruf")
        // Die Antwort liegt als fremder Inhalt im Verlauf (Werkzeug-Ergebnis, umhüllt), nie als Text von Lumi.
        let stored = try svc.store.messages.list(limit: 50, thread: id)
        let tool = stored.filter { $0.role == .tool && $0.name == "ask_hermes" }
        try expectEqual(tool.count, 2)
        try expect(tool.allSatisfy { ForeignContent.isWrapped($0.content ?? "") }, "Fremdtext bleibt umhüllt")
        try expect(!stored.contains { $0.role == .assistant && ($0.content ?? "").contains("nginx") }, "kein Assistent-Text mit Hermes-Inhalt")
        // „/hermes“ mitten im Hermes-Chat zählt wie jede Nachricht: der Auftrag ohne Vorsatz.
        _ = try await svc.chatSend("/hermes Starte nginx neu")
        try expectEqual(tasks(s.hermes).last, "Starte nginx neu")
      },

      CheckCase("Hermes-Chat: „/hermes“ nur im neuen Chat; nicht im normalen Chat, nicht im Hauptchat, nicht ohne Einrichtung") {
        // Normaler Chat mit Verlauf: bleibt ein Chat mit Lumi, der Auftrag ist ein einzelner.
        let s = try await setup(model: [StubServer.text("Hallo."), StubServer.text("Noch eine.")])
        let svc = s.r.svc
        await svc.chatNewThread()
        let n = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("Hallo Lumi")
        _ = try await svc.chatSend("/hermes Prüfe den Server")
        try expectEqual(kind(svc, n), .normal, "mitten im Chat: kein Hermes-Chat")
        try expect(T.texts(svc, n).contains("/hermes Prüfe den Server"), "wie getippt gespeichert")
        _ = try await svc.chatSend("Und danach?")
        try expectEqual(s.hermes.requests.count, 1, "danach geht es wieder an Lumi")
        try expect(T.requestText(s.model, s.model.requests.count - 1).contains("Und danach?"), "Lumi bekommt die Frage")
        // Hauptchat.
        _ = await svc.chatSwitch("main")
        _ = try await svc.chatSend("/hermes Prüfe den Server")
        try expectEqual(kind(svc, "main"), .main)
        try expectEqual(s.hermes.requests.count, 2, "im Hauptchat ein einzelner Auftrag")
        // Ohne Einrichtung: der Chat bleibt normal, die Antwort ist der Hinweis.
        let u = try await setup(ready: false)
        await u.r.svc.chatNewThread()
        let id = u.r.svc.chatRuntime.activeThread
        let out = try await u.r.svc.chatSend("/hermes Prüfe den Server")
        try expect(out.last?.content?.contains("nicht eingerichtet") == true, out.last?.content ?? "")
        try expectEqual(kind(u.r.svc, id), .normal)
        try expectEqual(u.hermes.requests.count, 0)
        // Ungültiger erster Auftrag (leer, zu lang): auch dann kein Hermes-Chat.
        await s.r.svc.chatNewThread()
        let e = s.r.svc.chatRuntime.activeThread
        _ = try await s.r.svc.chatSend("/hermes")
        try expectEqual(kind(s.r.svc, e), .normal)
        await s.r.svc.chatNewThread()
        let long = s.r.svc.chatRuntime.activeThread
        let big = try await s.r.svc.chatSend("/hermes " + String(repeating: "x", count: 4001))
        try expect(big.last?.content?.contains("zu lang") == true)
        try expectEqual(kind(s.r.svc, long), .normal)
        try expectEqual(s.hermes.requests.count, 2, "nichts Ungültiges geht raus")
      },

      CheckCase("Hermes-Chat: Grenze 4000 Zeichen gilt für jede Folgenachricht") {
        let s = try await setup()
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("/hermes Start")
        let ok = try await svc.chatSend(String(repeating: "y", count: 4000))
        try expect(ok.last?.role == .tool, "genau 4000 gehen")
        let tooLong = try await svc.chatSend(String(repeating: "y", count: 4001))
        try expect(tooLong.last?.content?.contains("zu lang") == true)
        try expectEqual(s.hermes.requests.count, 2, "die zu lange Nachricht geht nicht raus")
        try expectEqual(kind(svc, id), .hermes)
      },

      CheckCase("Hermes-Chat: „/lumi“ ruft das Modell einmal mit dem Hermes-Verlauf, der Chat bleibt ein Hermes-Chat") {
        let s = try await setup()
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("/hermes Prüfe den Server")
        let before = s.hermes.requests.count
        let out = try await svc.chatSend("/lumi Fass das für meine Notizen zusammen")
        try expectEqual(s.model.requests.count, 1)
        try expectEqual(s.hermes.requests.count, before, "nichts an Hermes")
        try expect(out.contains { $0.content == "Lumi sagt etwas." })
        let sent = T.requestText(s.model, 0)
        try expect(sent.contains("nginx läuft seit 12 Tagen"), "Lumi sieht die Antwort von Hermes")
        try expect(sent.contains("Prüfe den Server"), "und den Auftrag")
        try expectEqual(kind(svc, id), .hermes)
        // Danach geht es wieder an Hermes.
        _ = try await svc.chatSend("Und jetzt?")
        try expectEqual(s.model.requests.count, 1)
        try expectEqual(tasks(s.hermes).last, "Und jetzt?")
        // „/lumi“ ohne Text fragt zurück und ruft nichts auf.
        let bare = try await svc.chatSend("/lumi")
        try expect(bare.last?.content?.contains("hinter /lumi") == true)
        try expectEqual(s.model.requests.count, 1)
      },

      CheckCase("Hermes-Chat: Rückfrage bei „Immer fragen“ je Nachricht, nichts geht vor „An Hermes senden“, keine Zeile von Lumi dazwischen") {
        let s = try await setup(confirm: .manual)
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        let first = try await svc.chatSend("/hermes Prüfe den Server")
        try expectEqual(first.count, 1, "nur die Nachricht des Nutzers")
        try expectEqual(kind(svc, id), .hermes)
        try expectEqual(s.hermes.requests.count, 0, "vor der Bestätigung geht nichts raus")
        let card = try expectNotNil(svc.pending.first?.confirmation, "Karte")
        try expect(card.summary.contains("Prüfe den Server"))
        try expectEqual(svc.chatActivity(id), .waitingForYou)
        _ = try await svc.chatSend("Starte nginx neu")
        try expectEqual(svc.pending.count, 2, "jede Nachricht eine Karte")
        try expect(T.texts(svc, id).allSatisfy { !$0.contains("wartet auf deine Bestätigung") }, "keine Lumi-Zeile")
        let ok = await svc.confirmAction(card.id)
        try expect(ok.isOk, ok.errorMessage ?? "")
        try expectEqual(tasks(s.hermes), ["Prüfe den Server"])
        try expect(T.texts(svc, id).contains { $0.contains("nginx läuft seit 12 Tagen") })
        // Ablehnen sendet nichts und lässt die Nachricht stehen.
        let second = try expectNotNil(svc.pending.first?.confirmation)
        await svc.rejectAction(second.id)
        try expectEqual(s.hermes.requests.count, 1)
        try expect(T.texts(svc, id).contains("Starte nginx neu"))
        try expectEqual(T.texts(svc, id).last, "Nicht gesendet.")
        try expectEqual(s.model.requests.count, 0)
      },

      CheckCase("Hermes-Chat: Ablauf der Oberfläche (Neuer Chat, Streaming-Weg, Standard „Immer fragen“): Hermes-Chat, Karte, nach „An Hermes senden“ antwortet Hermes, nie Lumis Modell") {
        let s = try await setup(confirm: .manual)
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        let sent = try await svc.chatSendStreaming("/hermes prüfe den Server", onPartial: { _ in })
        try expectEqual(sent.count, 1, "nur die Nachricht des Nutzers, keine Zeile von Lumi")
        try expectEqual(kind(svc, id), .hermes)
        try expectEqual(s.model.requests.count, 0)
        let card = try expectNotNil(svc.pending.first?.confirmation, "Karte")
        let ok = await svc.confirmAction(card.id)
        try expect(ok.isOk, ok.errorMessage ?? "")
        try expectEqual(tasks(s.hermes), ["prüfe den Server"])
        try expectEqual(s.model.requests.count, 0, "Lumis Modell bleibt still")
      },

      CheckCase("Hermes-Bereitschaft: die Oberfläche fragt dieselbe Regel wie der Kern (Nur-lokal, öffentliche http-Adresse) – sonst stünde „Hermes“ im Menü, und Lumi antwortete „nicht eingerichtet“") {
        let s = try await setup(model: [StubServer.text("-")])
        let svc = s.r.svc
        let on = await svc.hermesIsReady()
        try expect(on, "Stub-Server, Schlüssel gesetzt: bereit")
        // Öffentliche http-Adresse: Schlüssel und Adresse sind da, der Kern lehnt sie ab.
        _ = await svc.updateSettings(SettingsPatch(connections: ConnectionSettings(hermesApiURL: "http://hermes.example.com:8642", hermesConfirm: .always)), apiKey: nil)
        let hasKey = await svc.hasHermesKey()
        try expect(hasKey)
        let off = await svc.hermesIsReady()
        try expect(!off, "Adresse nicht erlaubt: nicht bereit")
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("/hermes prüfe den Server")
        try expectEqual(kind(svc, id), .normal, "kein Hermes-Chat ohne Einrichtung")
        try expectEqual(s.hermes.requests.count, 0)
      },

      CheckCase("Hermes-Chat: „Wenn selbst geschrieben“ fragt im Hermes-Chat nicht; Notaus stoppt vor dem Senden") {
        let s = try await setup(confirm: .selfWritten)
        let svc = s.r.svc
        await svc.chatNewThread()
        _ = try await svc.chatSend("/hermes Prüfe den Server")
        try expect(svc.pending.isEmpty, "keine Karte")
        try expectEqual(s.hermes.requests.count, 1)
        _ = await svc.emergencyStop()
        do {
          _ = try await svc.chatSend("Und jetzt?")
          throw CheckFailure(message: "Notaus: nichts darf rausgehen", location: "")
        } catch let e as LlmError { try expectEqual(e.message, ToolRegistry.lockedMessage) }
        try expectEqual(s.hermes.requests.count, 1)
        try expect(svc.chatRuntime.hermesBusy.isEmpty)
      },

      CheckCase("Hermes-Chat: Hermes-Auftrag zeigt sich als Tätigkeit des Chats und belegt nie den Platz der Lumi-Chats") {
        let s = try await setup()
        let svc = s.r.svc
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("/hermes Start")
        try expect(svc.chatRuntime.hermesBusy.isEmpty, "nach dem Auftrag nicht mehr beschäftigt")
        try expectEqual(svc.chatActivity(id), .idle)
        svc.chatRuntime.hermesBusy.insert(id)
        try expectEqual(svc.chatActivity(id), .answering, "während des Auftrags: antwortet")
        try expect(svc.chatRuntime.runningThread == nil, "kein Platz in der Warteschlange belegt")
      },

      CheckCase("Hermes-Chat: chatSetHermes – an und aus, nie Hauptchat oder Meeting, nichts geht verloren") {
        let s = try await setup()
        let svc = s.r.svc
        if case .failure(let code, _) = await svc.chatSetHermes("main", on: true) { try expectEqual(code, "MAIN") } else { throw CheckFailure(message: "main", location: "") }
        let meet = svc.meetingThread(key: "ev-1", title: "Planung")
        if case .failure(let code, _) = await svc.chatSetHermes(meet, on: true) { try expectEqual(code, "KIND") } else { throw CheckFailure(message: "meeting", location: "") }
        if case .failure(let code, _) = await svc.chatSetHermes("gibtsnicht", on: false) { try expectEqual(code, "NOT_FOUND") } else { throw CheckFailure(message: "unbekannt", location: "") }
        await svc.chatNewThread()
        let id = svc.chatRuntime.activeThread
        _ = try await svc.chatSend("/hermes Prüfe den Server")
        let n = svc.store.messages.count(thread: id)
        let off = await svc.chatSetHermes(id, on: false)
        try expect(off.isOk)
        try expectEqual(kind(svc, id), .normal)
        try expectEqual(svc.store.messages.count(thread: id), n, "alle Nachrichten bleiben")
        // Ab jetzt antwortet Lumi wieder.
        _ = try await svc.chatSend("Und jetzt?")
        try expectEqual(s.model.requests.count, 1)
        try expectEqual(s.hermes.requests.count, 1)
        // Rückgängig: wieder Hermes-Chat.
        let on = await svc.chatSetHermes(id, on: true)
        try expect(on.isOk)
        try expectEqual(kind(svc, id), .hermes)
        // Ohne Einrichtung geht „an“ nicht.
        let u = try await setup(ready: false)
        await u.r.svc.chatNewThread()
        _ = try await u.r.svc.chatSend("Hallo")
        let other = u.r.svc.chatRuntime.activeThread
        if case .failure(let code, _) = await u.r.svc.chatSetHermes(other, on: true) { try expectEqual(code, "NOT_ALLOWED") } else { throw CheckFailure(message: "ohne Einrichtung", location: "") }
        // Ein Hermes-Chat ohne Einrichtung kann trotzdem zurück zu einem normalen Chat.
        u.r.svc.store.chatThreads.setKind(other, .hermes)
        let back = await u.r.svc.chatSetHermes(other, on: false)
        try expect(back.isOk)
      },

      CheckCase("Doppelte Antwort: nach einem bestätigten ask_hermes endet der Zug, das Modell wiederholt nichts und erfindet nichts") {
        let model = [StubServer.toolCall("ask_hermes", #"{"task":"Leg ein Repo an"}"#), StubServer.text("Hermes hat das Repo angelegt und die Doku gleich mit.")]
        let s = try await setup(model: model, confirm: .manual)
        let svc = s.r.svc
        let turn = T.send(svc, "Frag Hermes, ob er ein Repo anlegt")
        try await T.waitFor("Schleife wartet auf die Karte") { svc.confirmations.waiters.count == 1 }
        let card = try expectNotNil(svc.pending.first?.confirmation, "Karte")
        let ok = await svc.confirmAction(card.id)
        try expect(ok.isOk, ok.errorMessage ?? "")
        _ = try await turn.value
        try expectEqual(s.model.requests.count, 1, "kein zweiter Modellaufruf nach der Hermes-Antwort")
        try expectEqual(s.hermes.requests.count, 1)
        let texts = T.texts(svc, "main")
        try expect(!texts.contains { $0.contains("Doku gleich mit") }, "kein erfundener Nachsatz: \(texts)")
        try expect(texts.contains { $0.contains("nginx läuft seit 12 Tagen") }, "die Antwort von Hermes steht im Chat")
        let thread = try svc.store.messages.list(limit: 50, thread: "main")
        try expectEqual(thread.filter { $0.role == .assistant && ($0.content ?? "").isEmpty == false }.count, 0, "kein Assistent-Text")
        // Der Zug zählt nicht als „Schritte aufgebraucht“: kein fester Satz am Ende.
        try expect(!texts.contains { $0.contains("Schritte") })
      },

      CheckCase("Doppelte Antwort: bei Ablehnen und bei einem Fehler macht das Modell wie bisher weiter") {
        let model = [StubServer.toolCall("ask_hermes", #"{"task":"Leg ein Repo an"}"#), StubServer.text("Dann lassen wir es.")]
        let s = try await setup(model: model, confirm: .manual)
        let svc = s.r.svc
        let turn = T.send(svc, "Frag Hermes")
        try await T.waitFor("Karte") { svc.confirmations.waiters.count == 1 }
        await svc.rejectAction(try expectNotNil(svc.pending.first?.confirmation).id)
        _ = try await turn.value
        try expectEqual(s.model.requests.count, 2, "nach „Ablehnen“ antwortet das Modell")
        try expect(T.texts(svc, "main").contains("Dann lassen wir es."))
      },
    ]
  }
}
