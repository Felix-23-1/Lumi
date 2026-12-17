// Prüfungen: Suche über alle Chats (Bauplan O, Paket 4). Grenze: Datenbank (Zeilen mit festen Zeiten), Werkzeug-Antwort als JSON.
import Foundation

@MainActor
enum ChatSearchChecks {
  typealias C = ConnectionMessagingChecks

  /// Schreibt eine Zeile mit fester Zeit (die Uhr der Attrappe steht, die Reihenfolge der Zeiten ist Teil der Prüfung).
  static func put(_ svc: CoreServices, _ thread: String, _ at: String, _ m: ChatMessage) throws {
    try svc.store.db.run("INSERT INTO messages (id, json, created_at, thread_id) VALUES (?, ?, ?, ?)",
                         [.text(StoreIds.make()), .text(jsonString(m)), .text(at), .text(thread)])
  }

  static func jsonString(_ m: ChatMessage) -> String {
    String(decoding: (try? JSONEncoder().encode(m)) ?? Data(), as: UTF8.self)
  }

  static func hits(_ out: JSONValue?) -> [JSONValue] { out?["hits"]?.arrayValue ?? [] }

  static func texts(_ h: [JSONValue]) -> [String] { h.compactMap { $0["snippet"]?.stringValue } }

  static var cases: [CheckCase] {
    [
      CheckCase("Suche: search_conversations sucht in allen Chats, scope „this“ nur im laufenden; jeder Treffer trägt den Chat-Titel als Fremdtext") {
        let r = try await C.rig()
        let svc = r.svc
        svc.store.chatThreads.create(id: "a", title: "Urlaub Spanien")
        svc.store.chatThreads.create(id: "b", title: "Steuer 2026")
        try put(svc, "main", "2026-10-01T09:00", ChatMessage(role: .user, content: "Quokka im Hauptchat"))
        try put(svc, "main", "2026-10-01T09:01", ChatMessage(role: .assistant, content: "Quokka notiert"))
        try put(svc, "a", "2026-10-02T09:00", ChatMessage(role: .user, content: "Quokka in Spanien?"))
        try put(svc, "a", "2026-10-02T09:01", ChatMessage(role: .assistant, content: "Quokka gibt es dort nicht"))
        try put(svc, "b", "2026-10-03T09:00", ChatMessage(role: .user, content: "Quokka-Steuer"))
        try put(svc, "b", "2026-10-03T09:01", ChatMessage(role: .assistant, content: "Quokka-Steuer ist erfunden"))
        // laufender Turn im Hauptchat: die jüngste Frage dort ist der Turn selbst und zählt nicht
        try put(svc, "main", "2026-10-04T09:00", ChatMessage(role: .user, content: "Quokka jetzt gerade"))
        let all = hits(svc.conversationSearchTool("search_conversations", #"{"query":"quokka","limit":10}"#, cloud: false))
        let chats = all.compactMap { $0["chat"]?.stringValue }
        try expect(chats.allSatisfy { ForeignContent.isWrapped($0) }, "Chat-Titel ist Fremdtext: \(chats)")
        try expect(chats.contains { $0.contains("Urlaub Spanien") } && chats.contains { $0.contains("Steuer 2026") } && chats.contains { $0.contains("Hauptchat") },
                   "Treffer aus allen Chats")
        try expect(!texts(all).contains { $0.contains("jetzt gerade") }, "der laufende Turn zählt nicht")
        try expect(texts(all).contains { $0.contains("Quokka-Steuer ist erfunden") }, "jüngste Antwort eines anderen Chats bleibt auffindbar")
        try expect(all.first?["date"]?.stringValue == "2026-10-03T09:01", "neueste zuerst")
        try expect(all.allSatisfy { ForeignContent.isWrapped($0["snippet"]?.stringValue ?? "") }, "Ausschnitt weiter Fremdtext")
        let this = hits(svc.conversationSearchTool("search_conversations", #"{"query":"quokka","scope":"this","limit":10}"#, cloud: false))
        try expectEqual(this.count, 2, "scope this: nur der Hauptchat (ohne laufenden Turn)")
        try expect(this.allSatisfy { ($0["chat"]?.stringValue ?? "").contains("Hauptchat") }, "nur Hauptchat")
        let dflt = hits(svc.conversationSearchTool("search_conversations", #"{"query":"quokka","scope":"all","limit":10}"#, cloud: false))
        try expectEqual(dflt.count, all.count, "all = Standard")
      },

      CheckCase("Suche: Turns bilden sich je Chat – eine Antwort eines anderen Chats verschwindet nicht mit dem Datei-Turn (Cloud)") {
        let r = try await C.rig()
        let svc = r.svc
        svc.store.chatThreads.create(id: "a", title: "A")
        svc.store.chatThreads.create(id: "b", title: "B")
        // Zeitlich verschränkt: Fragt A nach Dateien, antwortet B dazwischen. Gemischt gälte B-Antwort als Teil von As Datei-Turn.
        try put(svc, "a", "2026-10-02T09:00", ChatMessage(role: .user, content: "Suche Dateien zu Zahnarzt"))
        try put(svc, "b", "2026-10-02T09:01", ChatMessage(role: .user, content: "Frage Zahnarzt B"))
        try put(svc, "a", "2026-10-02T09:02", ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: "1", name: "find_files", arguments: "{}")]))
        try put(svc, "a", "2026-10-02T09:03", ChatMessage(role: .tool, content: "/Users/x/Zahnarzt.pdf", name: "find_files", toolCallId: "1"))
        try put(svc, "a", "2026-10-02T09:04", ChatMessage(role: .assistant, content: "Zahnarzt.pdf liegt im Ordner"))
        try put(svc, "b", "2026-10-02T09:05", ChatMessage(role: .assistant, content: "Antwort B zu Zahnarzt"))
        try put(svc, "main", "2026-10-05T09:00", ChatMessage(role: .user, content: "laufende Frage"))
        let cloud = texts(hits(svc.conversationSearchTool("search_conversations", #"{"query":"Zahnarzt","limit":10}"#, cloud: true)))
        try expect(cloud.contains { $0.contains("Antwort B zu Zahnarzt") }, "B bleibt sichtbar: \(cloud)")
        try expect(!cloud.contains { $0.contains("Zahnarzt.pdf") }, "Dateinamen aus As Turn verlassen den Mac nicht")
        let local = texts(hits(svc.conversationSearchTool("search_conversations", #"{"query":"Zahnarzt","limit":10}"#, cloud: false)))
        try expect(local.contains { $0.contains("Zahnarzt.pdf") }, "lokal sichtbar")
      },

      CheckCase("Suche: gelöschte Chats tauchen nie auf, weder im Werkzeug noch in der Verlaufs-Suche") {
        let r = try await C.rig()
        let svc = r.svc
        svc.store.chatThreads.create(id: "weg", title: "Quokka-Titel")
        try put(svc, "weg", "2026-10-02T09:00", ChatMessage(role: .user, content: "Quokka alt"))
        try put(svc, "weg", "2026-10-02T09:01", ChatMessage(role: .assistant, content: "Quokka Antwort"))
        try put(svc, "main", "2026-10-05T09:00", ChatMessage(role: .user, content: "laufend"))
        try expect(!hits(svc.conversationSearchTool("search_conversations", #"{"query":"quokka"}"#, cloud: false)).isEmpty, "vorher gefunden")
        let before = await svc.chatSearchThreads("quokka", limit: 10)
        try expectEqual(before.map(\.threadId), ["weg"], "vorher in der Verlaufs-Suche")
        guard case .ok = await svc.chatDelete("weg") else { throw CheckFailure(message: "Löschen", location: "") }
        try expect(hits(svc.conversationSearchTool("search_conversations", #"{"query":"quokka"}"#, cloud: false)).isEmpty, "Werkzeug findet nichts")
        let after = await svc.chatSearchThreads("quokka", limit: 10)
        try expect(after.isEmpty, "Verlaufs-Suche findet nichts")
      },

      CheckCase("Suche: Verlaufs-Suche – Titel zuerst, dann Nachrichten, alle Wörter, ohne Akzente und Groß/Klein, ein Treffer je Chat, Grenzen") {
        let r = try await C.rig()
        let svc = r.svc
        svc.store.chatThreads.create(id: "t1", title: "Zahnärztin Termin")
        svc.store.chatThreads.create(id: "t2", title: "Etwas anderes")
        svc.store.chatThreads.create(id: "t3", title: "Noch eins")
        try put(svc, "t2", "2026-10-02T09:00", ChatMessage(role: .user, content: "Wann ist der ZAHNARZT-Termin morgen?"))
        try put(svc, "t3", "2026-10-03T09:00", ChatMessage(role: .assistant, content: "Der Zahnarzt hat Dienstag keinen Termin"))
        try put(svc, "t3", "2026-10-03T09:01", ChatMessage(role: .tool, content: "Zahnarzt Termin Werkzeugzeile", name: "x", toolCallId: "1"))
        let hits = await svc.chatSearchThreads("zahnarzt TERMIN", limit: 10)
        try expectEqual(hits.first?.threadId, "t1", "Titel zuerst (Akzent und Groß/Klein egal)")
        try expectEqual(hits.first?.inTitle, true)
        try expectEqual(Set(hits.dropFirst().map(\.threadId)), ["t2", "t3"], "dann Nachrichten, je Chat einer")
        try expectEqual(hits.dropFirst().map(\.threadId).first, "t3", "neueste Nachricht zuerst")
        try expect(hits.dropFirst().allSatisfy { !$0.inTitle && !$0.snippet.isEmpty }, "Ausschnitt")
        let none = await svc.chatSearchThreads("zahnarzt Kaktus", limit: 10)
        try expect(none.isEmpty, "alle Wörter müssen vorkommen")
        let blank = await svc.chatSearchThreads("   ", limit: 10)
        try expect(blank.isEmpty, "leere Suche")
        let one = await svc.chatSearchThreads("zahnarzt", limit: 1)
        try expectEqual(one.count, 1, "limit")
        let tool = await svc.chatSearchThreads("Werkzeugzeile", limit: 10)
        try expect(tool.isEmpty, "Werkzeugzeilen werden nicht durchsucht")
        // Höchstens 5000 Zeilen: eine ältere Nachricht jenseits davon wird nicht gefunden.
        svc.store.chatThreads.create(id: "alt", title: "Alt")
        try put(svc, "alt", "2025-01-01T09:00", ChatMessage(role: .user, content: "Uralt-Kaktusfund"))
        try svc.store.db.transaction {
          for i in 0..<ConversationSearch.maxScan {
            try svc.store.db.run("INSERT INTO messages (id, json, created_at, thread_id) VALUES (?, ?, ?, 'main')",
                                 [.text("f\(i)"), .text(jsonString(ChatMessage(role: .user, content: "Füllzeile \(i)"))), .text("2026-11-01T09:00")])
          }
        }
        let capped = await svc.chatSearchThreads("Uralt-Kaktusfund", limit: 10)
        try expect(capped.isEmpty, "jenseits von 5000 Zeilen nicht durchsucht")
      },
    ]
  }
}
