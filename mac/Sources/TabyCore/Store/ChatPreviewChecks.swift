// Prüfungen für die Vorschau je Chat und die Zeit je Nachricht (Plan X). Grenze: echte Datenbank mit festen Zeiten.
import Foundation

extension StoreChecks {
  static let chatPreviewChecks: [CheckCase] = [
    CheckCase("Vorschau: letzter Satz ohne Werkzeugzeilen, einzeilig, ohne Markdown, auf 80 Zeichen gekürzt") {
      let store = try Store.inMemory(clock: ControllableClock("2026-12-22T08:00"))
      store.chatThreads.create(id: "a", title: "A")
      func put(_ at: String, _ m: ChatMessage) throws {
        try store.db.run("INSERT INTO messages (id, json, created_at, thread_id) VALUES (?, ?, ?, 'a')",
                         [.text(StoreIds.make()), .text(String(decoding: try JSONEncoder().encode(m), as: UTF8.self)), .text(at)])
      }
      try put("2026-12-22T09:00", ChatMessage(role: .user, content: "Was steht an?"))
      try put("2026-12-22T09:01", ChatMessage(role: .assistant, content: "## Heute\n- **Zahnarzt** um [13 Uhr](https://x.de)\n- `Angebot` fertig"))
      try put("2026-12-22T09:02", ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: "c", name: "get_tasks", arguments: "{}")]))
      try put("2026-12-22T09:03", ChatMessage(role: .tool, content: "{\"ok\":true}", name: "get_tasks", toolCallId: "c"))
      let p = store.chatThreads.get("a")?.preview ?? "?"
      try expectEqual(p, "Heute Zahnarzt um 13 Uhr Angebot fertig", "Werkzeugzeilen zählen nicht, Markdown und Adresse fallen weg")
      try expectEqual(store.chatThreads.list().first { $0.id == "a" }?.preview, p, "Liste und Einzelabfrage gleich")
      let long = ChatPreview.clean(String(repeating: "wort ", count: 40))
      try expect(long.count <= 80 && long.hasSuffix("…"), "gekürzt: \(long.count)")
      let foreign = ChatPreview.clean(ForeignContent.wrap("Hallo\u{202E}\nWelt <b>x</b>"))
      try expectEqual(foreign, "Hallo Welt bx/b", "Marker, Umlenkzeichen und Zeilenumbruch weg")
      try expectEqual(store.chatThreads.get("main")?.preview, "", "ohne Nachrichten keine Vorschau")
    },
    CheckCase("Zeit je Nachricht: listTimed liefert gleiche Reihenfolge wie list, Zeiten als lokale ISO-Strings") {
      let clock = ControllableClock("2026-12-22T08:00")
      let store = try Store.inMemory(clock: clock)
      try store.messages.add(ChatMessage(role: .user, content: "eins"), thread: "main")
      clock.set(LocalTime.parse("2026-12-22T08:05")!)
      try store.messages.add(ChatMessage(role: .assistant, content: "zwei"), thread: "main")
      let timed = try store.messages.listTimed(limit: 10, thread: "main")
      try expectEqual(timed.map(\.at), ["2026-12-22T08:00", "2026-12-22T08:05"], "Zeiten")
      try expectEqual(timed.map(\.message), try store.messages.list(limit: 10, thread: "main"), "gleiche Nachrichten wie list")
    },
  ]
}
