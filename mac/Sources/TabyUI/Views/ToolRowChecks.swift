// Prüfungen und Snapshots der Werkzeugzeilen, der Karte „Für dieses Gespräch erlauben“ und des Einreihens (Stufe 1, Paket B).
import SwiftUI
import TabyCore

enum ToolRowChecks {
  static func call(_ id: String, _ name: String, _ args: String = "{}") -> ToolCall { ToolCall(id: id, name: name, arguments: args) }
  static func answer(_ id: String, _ name: String, _ json: String) -> ChatMessage {
    ChatMessage(role: .tool, content: json, name: name, toolCallId: id)
  }
  static func asks(_ calls: ToolCall...) -> ChatMessage { ChatMessage(role: .assistant, content: nil, toolCalls: calls) }

  static func rows(_ messages: [ChatMessage], running: Bool = false, pending: [PendingConfirmation] = [],
                              undoLabel: String? = nil, undone: Set<String> = []) -> [ToolRow] {
    ChatLogic.display(messages, rows: true, running: running, pending: pending, undoLabel: undoLabel, undone: undone).compactMap(\.row)
  }

  /// Verlauf für die Snapshots: gelesen, angelegt, gesendet, fehlgeschlagen, erledigt (mit Rückgängig), läuft.
  static var mixed: [ChatMessage] {
    [
      ChatMessage(role: .user, content: "Trag Zahnarzt Donnerstag 10 Uhr ein, schick Mara kurz, dass Freitag klappt, und hak Belege ab."),
      asks(call("c1", "list_events", #"{"date":"2026-12-17"}"#),
           call("c2", "add_event", #"{"title":"Zahnarzt","start":"2026-12-17T10:00","calendar":"Privat"}"#),
           call("c3", "send_mail", #"{"to":"Mara","subject":"Freitag klappt","body":"Streng vertraulicher Text"}"#),
           call("c4", "update_task", #"{"id":"x","title":"Belege sammeln"}"#),
           call("c5", "complete_task", #"{"id":"y"}"#),
           call("c6", "add_task", #"{"title":"Steuerberater anrufen"}"#)),
      answer("c1", "list_events", #"{"ok":true,"events":[]}"#),
      answer("c2", "add_event", #"{"ok":true,"event":{"title":"Zahnarzt"}}"#),
      answer("c3", "send_mail", #"{"ok":true}"#),
      answer("c4", "update_task", #"{"ok":false,"code":"NOT_FOUND","error":"Aufgabe nicht gefunden."}"#),
      answer("c5", "complete_task", #"{"ok":true,"task":{"title":"Belege abhaken"}}"#),
    ]
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Werkzeugzeilen: läuft, fertig, fehlgeschlagen, abgebrochen und wartend aus den Aufrufen abgeleitet") {
        let r = rows(mixed, running: true)
        try expectEqual(r.map(\.id), ["c1", "c2", "c3", "c4", "c5", "c6"], "eine Zeile je Aufruf, in Reihenfolge")
        try expectEqual(r.map(\.phase), [.done, .done, .done, .failed, .done, .running])
        try expectEqual(r[0].text, "Kalender gelesen")
        try expectEqual(r[1].text, "Termin eingetragen: Zahnarzt")
        try expectEqual(r[3].isError, true)
        try expect(r[3].retry, "fehlgeschlagen hat „Nochmal“")
        try expect(r[3].text.contains("Aufgabe ändern") && r[3].text.contains("Aufgabe nicht gefunden"), r[3].text)
        // Zug vorbei, Aufruf ohne Antwort: abgebrochen, nicht „läuft“.
        try expectEqual(rows(mixed, running: false).last?.phase, .failed)
        try expectEqual(rows(mixed, running: false).last?.title, "Abgebrochen")
        // Offene Karte zum Werkzeug: wartet.
        let card = PendingConfirmation(id: "k", tool: "add_task", summary: "Aufgabe „Steuerberater anrufen“ anlegen", createdAt: "2026-10-11T08:00")
        let w = rows(mixed, running: true, pending: [card]).last
        try expectEqual(w?.phase, .waiting)
        try expect(w?.text.contains("Wartet auf dich") == true && w?.text.contains("Steuerberater") == true, w?.text ?? "")
        // Ohne Zeilen-Modus bleibt die alte Anzeige unverändert.
        try expect(ChatLogic.display(mixed).allSatisfy { $0.row == nil })
      },

      CheckCase("Werkzeugzeilen: Gesendetes sagt „gesendet“ und hat nie einen Rückgängig-Knopf; kein Mail-Inhalt in der Zeile") {
        let r = rows(mixed, undoLabel: "E-Mail gesendet")[2]
        try expect(r.sent && !r.undoAvailable && r.undoPrefix == nil, "kein Rückgängig")
        try expect(r.text.contains("gesendet") && r.text.contains("Mara") && r.text.contains("Freitag klappt"), r.text)
        let everything = (r.detail + [r.text]).joined(separator: "\n")
        try expect(!everything.contains("vertraulich"), "Text der Mail nicht in der Zeile")
        // Auch wenn ein anderer Schritt oben liegt: Nachricht senden bleibt ohne Knopf.
        let msg = [asks(call("m", "send_message", #"{"chat":"x","text":"geheim"}"#)), answer("m", "send_message", #"{"ok":true}"#)]
        let m = rows(msg, undoLabel: "Nachricht gesendet")[0]
        try expect(m.sent && !m.undoAvailable && m.text.contains("gesendet") && !m.text.contains("geheim"), m.text)
        // Lesen von Nachrichten zeigt nur das Wort, nie den Inhalt.
        let read = [asks(call("r", "list_messages")), answer("r", "list_messages", #"{"ok":true,"messages":[{"text":"Passwort ist 1234"}]}"#)]
        let rr = rows(read)[0]
        try expect(!(rr.detail + [rr.text]).joined().contains("Passwort"), "kein Nachrichteninhalt")
      },

      CheckCase("Werkzeugzeilen: Rückgängig nur an der obersten, technisch rücknehmbaren Zeile") {
        let del = [asks(call("d", "delete_task", #"{"id":"t1"}"#), call("n", "add_task", #"{"title":"Neu"}"#)),
                   answer("d", "delete_task", #"{"ok":true,"confirmed":true}"#),
                   answer("n", "add_task", #"{"ok":true,"task":{"title":"Neu"}}"#)]
        // Stapel oben = Löschen: Knopf an der Löschzeile; Anlegen hat nie einen.
        let a = rows(del, undoLabel: "Aufgabe gelöscht")
        try expect(a[0].undoAvailable, "delete_task mit passendem Stapel")
        try expect(!a[1].undoAvailable, "add_task ist nicht rücknehmbar")
        try expect(a[0].text.contains("von dir erlaubt"), a[0].text)
        // Anderer Schritt oben (z. B. in einem Reiter geändert): kein Knopf, sonst würde das Falsche zurückgenommen.
        try expect(!rows(del, undoLabel: "Notiz gelöscht")[0].undoAvailable, "Stapel passt nicht")
        try expect(!rows(del, undoLabel: nil)[0].undoAvailable, "Fenster abgelaufen")
        // Nur die neueste rücknehmbare Zeile.
        let two = [asks(call("a", "complete_task"), call("b", "complete_task")),
                   answer("a", "complete_task", #"{"ok":true,"task":{"title":"A"}}"#),
                   answer("b", "complete_task", #"{"ok":true,"task":{"title":"B"}}"#)]
        try expectEqual(rows(two, undoLabel: "Aufgabe erledigt").map(\.undoAvailable), [false, true])
        // Zurückgenommen: durchgestrichen, ohne Knopf.
        let u = rows(two, undoLabel: "Aufgabe erledigt", undone: ["b"])
        try expect(u[1].undone && !u[1].undoAvailable, "zurückgenommen")
        // Mehrere verschobene Aufgaben.
        let p = [asks(call("p", "postpone_tasks")), answer("p", "postpone_tasks", #"{"ok":true}"#)]
        try expect(rows(p, undoLabel: "3 Aufgaben verschoben")[0].undoAvailable)
        try expect(!rows(p, undoLabel: "Termin verschoben")[0].undoAvailable)
      },

      CheckCase("Werkzeugzeilen: „Gemerkt“ und „Skill gemerkt“ im selben Stil, Rückgängig über den Stapel") {
        let msgs = [asks(call("g", "memory_save", #"{"title":"Zahnarzt nur vormittags","content":"x"}"#),
                         call("s", "save_skill", #"{"title":"Wochenrückblick"}"#)),
                    answer("g", "memory_save", #"{"ok":true,"message":"Gemerkt: Zahnarzt nur vormittags","path":"Lumi/Erinnerungen/a.md"}"#),
                    answer("s", "save_skill", #"{"ok":true,"message":"Skill gemerkt: Wochenrückblick","path":"Lumi/Skills/a.md"}"#)]
        let r = rows(msgs, undoLabel: "Skill gemerkt: Wochenrückblick")
        try expectEqual(r.map(\.text), ["Gemerkt: Zahnarzt nur vormittags", "Skill gemerkt: Wochenrückblick"])
        try expectEqual(r.map(\.undoAvailable), [false, true])
        let fact = rows([asks(call("f", "remember_fact", #"{"text":"Ich trinke Tee"}"#)), answer("f", "remember_fact", #"{"ok":true,"memory":{"text":"Ich trinke Tee"}}"#)])
        try expectEqual(fact.first?.text, "Gemerkt: Ich trinke Tee")
      },

      CheckCase("Werkzeugzeilen: Ablehnen, Ablauf und Abbruch sind keine Fehler; Fremdtext-Fehler zeigen keinen Text") {
        func one(_ json: String) -> ToolRow { rows([asks(call("z", "delete_task", #"{"id":"1"}"#)), answer("z", "delete_task", json)])[0] }
        let rej = one(#"{"ok":false,"code":"REJECTED","error":"Der Nutzer hat abgelehnt."}"#)
        try expect(!rej.isError && !rej.retry && rej.text.contains("Abgelehnt"), rej.text)
        let exp = one(#"{"ok":false,"code":"EXPIRED","error":"abgelaufen"}"#)
        try expect(!exp.isError && exp.retry && exp.text.contains("Nicht mehr gültig") && exp.text.contains("nichts ausgeführt"), exp.text)
        try expect(one(#"{"ok":false,"code":"CANCELLED"}"#).text.contains("Abgebrochen"))
        let foreign = one(#"{"ok":false,"code":"MCP","error":"Antwort enthält: Passwort 1234"}"#)
        try expect(foreign.isError && !foreign.text.contains("Passwort"), "fremde Fehlermeldung bleibt draußen: \(foreign.text)")
        let own = one(#"{"ok":false,"code":"NOT_FOUND","error":"Aufgabe nicht gefunden."}"#)
        try expect(own.text.contains("Aufgabe nicht gefunden"), own.text)
      },

      CheckCase("Chat: show_item bleibt die Öffnen-Zeile, create_skill die Karte, auch im Zeilen-Modus") {
        let show = ShowItemViewChecks.shown("task", "t1", "Zahnarzt")
        let d = ChatLogic.display([show], rows: true)
        try expectEqual(d.first?.show?.title, "Zahnarzt")
        try expect(d.first?.row == nil)
        let skill = ChatMessage(role: .tool, content: #"{"ok":true,"skill":"m","command":"wetter"}"#, name: "create_skill")
        try expect(ChatLogic.display([skill], rows: true).first?.skill != nil)
      },

      CheckCase("Einreihen: zweite Nachricht wird eingereiht, geht danach ab; beide erscheinen in Reihenfolge") {
        let svc = StubServices()
        svc.chatDelayNs = 120_000_000
        let model = AppModel(services: svc)
        let chat = ChatController()
        chat.input = "Erste"
        chat.send(model)
        try expect(chat.thinking)
        chat.input = "Zweite"
        try expect(chat.canSend, "Senden ist auch während des Zuges möglich")
        chat.send(model)
        try expectEqual(chat.queued, "Zweite")
        try expectEqual(chat.input, "")
        try expectEqual(chat.error, nil, "nicht abgelehnt")
        chat.input = "Dritte"
        chat.send(model)
        try expectEqual(chat.queued, "Zweite\nDritte", "weitere werden angehängt")
        for _ in 0..<400 where chat.thinking || chat.queued != nil { try await Task.sleep(nanoseconds: 10_000_000) }
        await chat.wait()
        let users = svc.inner.current.messages.filter { $0.role == .user }.compactMap(\.content)
        try expectEqual(users, ["Erste", "Zweite\nDritte"], "nach dem Zug automatisch gesendet")
        try expect(chat.queued == nil && !chat.thinking)
      },

      CheckCase("Einreihen: Zurückziehen setzt den Text in die Eingabe, nichts wird gesendet") {
        let svc = StubServices()
        svc.chatDelayNs = 100_000_000
        let model = AppModel(services: svc)
        let chat = ChatController()
        chat.input = "Erste"
        chat.send(model)
        chat.input = "Zahnarzt später"
        chat.send(model)
        try expectEqual(chat.queued, "Zahnarzt später")
        chat.withdrawQueued()
        try expectEqual(chat.queued, nil)
        try expectEqual(chat.input, "Zahnarzt später")
        await chat.wait()
        try expectEqual(svc.inner.current.messages.filter { $0.role == .user }.compactMap(\.content), ["Erste"])
        // Mit schon getipptem Text: eingereihter steht davor.
        chat.input = "A"
        chat.send(model)
        chat.input = "B"
        chat.send(model)
        chat.input = "C"
        chat.withdrawQueued()
        try expectEqual(chat.input, "B\nC")
        await chat.wait()
      },

      CheckCase("Einreihen: Abbrechen oder Fehler schickt die eingereihte Nachricht nicht ab, sie steht wieder in der Eingabe") {
        let svc = StubServices()
        svc.chatDelayNs = 5_000_000_000
        let model = AppModel(services: svc)
        let chat = ChatController()
        chat.input = "Lang"
        chat.send(model)
        chat.input = "Danach"
        chat.send(model)
        chat.cancel(model)
        try expectEqual(chat.queued, nil)
        try expectEqual(chat.input, "Danach")
        try expect(!chat.thinking)
        let bad = StubServices()
        bad.chatError = LlmError(.network, "x")
        let m2 = AppModel(services: bad)
        let c2 = ChatController()
        c2.input = "Eins"
        c2.send(m2)
        c2.input = "Zwei"
        c2.send(m2)
        await c2.wait()
        try expectEqual(c2.queued, nil)
        try expectEqual(c2.input, "Zwei")
        try expect(bad.inner.current.messages.filter { $0.role == .user }.isEmpty, "nach dem Fehler wird nichts nachgeschoben")
      },

      CheckCase("Karte: „Für dieses Gespräch erlauben“ nur bei canRemember, Wortlaut der Karte unverändert") {
        let harmless = PendingConfirmation(id: "a", tool: "add_task", summary: "Aufgabe anlegen", createdAt: "2026-10-11T08:00", canRemember: true)
        let delete = PendingConfirmation(id: "b", tool: "delete_task", summary: "Aufgabe löschen", createdAt: "2026-10-11T08:00")
        try expect(harmless.canRemember && !delete.canRemember)
        try expectEqual(ConfirmationCards.confirmLabel(harmless), "Anlegen")
        try expectEqual(ConfirmationCards.confirmLabel(delete), "Löschen")
      },
    ]
  }

  @MainActor static func snapshotChat(_ fake: FakeServices, controller: ChatController, size: CGSize) -> AnyView {
    let model = AppModel(services: fake)
    let page = ChatView(state: fake.current, controller: controller).tabyPage()
    return AnyView(page.environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: TabLayout.contentWidth, height: 520)
    return [
      SnapshotSpec("view-chat-toolrows", size: size) {
        let fake = FakeServices(sample: false)
        fake.current.messages = mixed + [ChatMessage(role: .assistant, content: "Zahnarzt steht, Mara weiß Bescheid. Die Belege-Aufgabe habe ich nicht gefunden, ich lege sie neu an.")]
        fake.current.undoLabel = "Aufgabe erledigt"
        return snapshotChat(fake, controller: ChatController(), size: size)
      },
      SnapshotSpec("view-chat-toolrows-running", size: size) {
        let fake = FakeServices(sample: false)
        fake.current.messages = mixed
        fake.current.undoLabel = "Aufgabe erledigt"
        return snapshotChat(fake, controller: ChatController(thinking: true), size: size)
      },
      SnapshotSpec("view-chat-toolrows-waiting", size: size) {
        let fake = FakeServices(sample: false)
        let ask = "Lösch den Termin „Team-Lunch“ am Freitag und trag „Steuer-Termin“ 13:00 ein."
        fake.current.messages = [
          ChatMessage(role: .user, content: ask),
          asks(call("w1", "list_events"), call("w2", "delete_event", #"{"id":"e1","source_id":"apple"}"#)),
          answer("w1", "list_events", #"{"ok":true,"events":[]}"#),
        ]
        fake.current.pendingConfirmations = [PendingConfirmation(id: "k1", tool: "delete_event", summary: "Termin „Team-Lunch“ löschen",
                                                                 createdAt: "2026-10-11T08:00", expiresAt: "2026-10-11T08:10")]
        return snapshotChat(fake, controller: ChatController(thinking: true), size: size)
      },
      SnapshotSpec("view-chat-queued", size: size) {
        let fake = FakeServices(sample: false)
        fake.current.messages = [
          ChatMessage(role: .user, content: "Räum mir den Donnerstag auf: alles nach 16 Uhr auf Freitag."),
          asks(call("q1", "list_events"), call("q2", "move_event", #"{"id":"e","source_id":"apple","start":"2026-12-18T16:00"}"#), call("q3", "move_event", #"{"id":"f"}"#)),
          answer("q1", "list_events", #"{"ok":true,"events":[]}"#),
          answer("q2", "move_event", #"{"ok":true,"event":{"title":"1:1 mit Jonas"}}"#),
        ]
        fake.current.undoLabel = "Termin verschoben"
        return snapshotChat(fake, controller: ChatController(thinking: true, queued: "Und den Zahnarzt bitte auch eine Stunde später."), size: size)
      },
      SnapshotSpec("view-confirmation-remember", size: CGSize(width: TabLayout.contentWidth, height: 220)) {
        let model = AppModel(services: FakeServices(sample: false))
        let cards = ConfirmationCards(pending: [
          PendingConfirmation(id: "a", tool: "add_task", summary: "„Belege scannen“ · morgen", createdAt: "2026-10-11T08:00",
                              expiresAt: "2026-10-11T08:10", canRemember: true),
          PendingConfirmation(id: "b", tool: "delete_task", summary: "Aufgabe „Altes Angebot“ löschen", createdAt: "2026-10-11T08:00",
                              expiresAt: "2026-10-11T08:10"),
        ]).padding(.horizontal, 16).frame(maxHeight: .infinity, alignment: .top)
        return AnyView(cards.environmentObject(model).environment(\.tabySnapshot, true))
      },
    ]
  }
}
