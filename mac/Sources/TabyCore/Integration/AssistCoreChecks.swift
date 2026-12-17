// Prüfungen für Erinnern (remind_me, Systemprompt-Regeln) und das Obsidian-Gedächtnis
// (search_vault, Gesprächs-Zusammenfassungen, Abschnitt im Systemprompt).
import Foundation

@MainActor
enum AssistCoreChecks {
  static let clock = ControllableClock("2026-10-12T08:00")

  static func prompt(_ s: TabySettings, notes: String = "") -> String {
    SystemPrompt.build(clock: clock, personality: .direkt, customInstructions: "", overview: .empty,
                       settings: s, conversationNotes: notes)
  }

  static func vaultRig(_ files: [String: String] = [:], memory: Bool = true) async throws -> (CoreServices, String) {
    let (svc, _, _) = try TimersUndoSearchChecks.rig()
    let root = try AuditVaultChecks.tempVault(files)
    _ = await svc.updateSettings(SettingsPatch(vaultMemory: memory, markdownVaultPath: root), apiKey: nil)
    return (svc, root)
  }

  static func chat(_ svc: CoreServices, _ texts: [String]) throws {
    for t in texts {
      try svc.store.messages.add(ChatMessage(role: .user, content: t), thread: "main")
      try svc.store.messages.add(ChatMessage(role: .assistant, content: "Antwort"), thread: "main")
    }
  }

  static let day = "/Lumi/Gespräche/2026-10-12.md"

  static var cases: [CheckCase] {
    [
      CheckCase("remind_me: legt eine Aufgabe in Privat mit Uhrzeit an, Erinnerung zur richtigen Zeit") {
        let ctx = ToolContext(store: try Store.inMemory(clock: clock))
        let r = await ToolRegistry.execute(name: "remind_me", args: ["text": "Anna anrufen", "at": "2026-10-13T15:30"], ctx: ctx)
        try expectEqual(r["ok"]?.boolValue, true, r.jsonString())
        let task = try expectNotNil(try ctx.store.tasks.list().first, "Aufgabe")
        try expectEqual(task.title, "Anna anrufen")
        try expectEqual(task.category?.rawValue, "privat")
        let wanted = ReminderSync.taskReminders(try ctx.store.tasks.list())
        try expectEqual(wanted.map(\.dueAt), ["2026-10-13T15:30"], "Erinnerung zur gewünschten Zeit")
      },
      CheckCase("remind_me: ungültige, zeitlose oder vergangene Zeit ergibt eine Fehlermeldung") {
        let ctx = ToolContext(store: try Store.inMemory(clock: clock))
        for at in ["morgen früh", "2026-10-13", "2026-10-11T09:00"] {
          let r = await ToolRegistry.execute(name: "remind_me", args: ["text": "x", "at": .string(at)], ctx: ctx)
          try expectEqual(r["ok"]?.boolValue, false, at)
          try expect(r["error"]?.stringValue?.isEmpty == false, "Meldung für \(at)")
        }
        try expectEqual(try ctx.store.tasks.list().count, 0, "nichts angelegt")
      },
      CheckCase("Systemprompt: remind_me immer, Frage nach Erinnerung nur mit proactiveReminders") {
        var s = TabySettings()
        s.proactiveReminders = true
        try expect(prompt(s).contains("remind_me"), "remind_me")
        try expect(prompt(s).contains(SystemPrompt.proactiveRemindRule), "Regel an")
        s.proactiveReminders = false
        try expect(prompt(s).contains("remind_me"), "remind_me bleibt")
        try expect(!prompt(s).contains(SystemPrompt.proactiveRemindRule), "Regel aus")
      },
      CheckCase("search_vault: Werkzeug angeboten, Treffer als fremder Inhalt verpackt, Regel passt zum Werkzeug") {
        let (svc, _) = try await vaultRig(["Plan.md": "Zahnarzt am Freitag"])
        try expect(svc.vaultToolDefs.contains { $0.name == "search_vault" }, "angeboten")
        let r = try expectNotNil(svc.vaultTool("search_vault", "{\"query\":\"Zahnarzt\"}"), "Antwort")
        try expectEqual(r["results"]?.arrayValue?.count, 1, r.jsonString())
        let hit = r.jsonString()
        try expect(hit.contains(ForeignContent.open) && hit.contains("Plan.md"), "verpackt mit Pfad")
        try expectEqual(svc.vaultTool("search_vault", "{}")?["code"]?.stringValue, "INVALID_ARGS", "ohne Begriff")
        var s = TabySettings()
        s.markdownVaultPath = "/Wissen"
        try expect(prompt(s).contains("search_vault"), "Regel nennt das Werkzeug")
        try expect(prompt(s).contains(SystemPrompt.vaultMemoryRule), "Früheres-Regel mit vaultMemory")
        s.vaultMemory = false
        try expect(!prompt(s).contains(SystemPrompt.vaultMemoryRule), "ohne vaultMemory keine Früheres-Regel")
      },
      CheckCase("Gedächtnis: Chat leeren legt Zusammenfassung unter Lumi/Gespräche ab, zweites Mal wird angehängt") {
        let (svc, root) = try await vaultRig(["Notiz.md": "bleibt"])
        try chat(svc, ["Wann ist der Zahnarzt?", "Plan für Freitag"])
        await svc.chatClear()
        let text = try String(contentsOfFile: root + day, encoding: .utf8)
        try expect(text.contains("- Wann ist der Zahnarzt?") && text.contains("- Plan für Freitag"), "Fallback-Liste: \(text)")
        try chat(svc, ["Noch eine Frage"])
        await svc.chatClear()
        let again = try String(contentsOfFile: root + day, encoding: .utf8)
        try expect(again.hasPrefix(text) && again.contains("## Hauptchat <!-- lumi-thread:main -->") && again.contains("Noch eine Frage"), "angehängt")
        try expectEqual(try FileManager.default.contentsOfDirectory(atPath: root + "/Lumi/Gespräche").count, 1, "eine Datei")
        try expectEqual(try String(contentsOfFile: root + "/Notiz.md", encoding: .utf8), "bleibt", "außerhalb unberührt")
        try expectEqual(Set(try FileManager.default.contentsOfDirectory(atPath: root)), ["Notiz.md", "Lumi"], "nur der Lumi-Ordner neu")
      },
      CheckCase("Gedächtnis: Modell schreibt die Zusammenfassung; ohne Modell Rückfall; leeres Gespräch nichts") {
        let (svc, root) = try await vaultRig()
        let msgs = [ChatMessage(role: .user, content: "Urlaub planen"), ChatMessage(role: .assistant, content: "Gern")]
        await svc.archiveConversation(msgs, llm: ScriptedLlmClient([.message(ChatMessage(role: .assistant,
          content: "Themen: Urlaub\n- Urlaub im Sommer geplant"))]))
        try expect(try String(contentsOfFile: root + day, encoding: .utf8).contains("- Urlaub im Sommer geplant"), "Modelltext")
        let (empty, root2) = try await vaultRig()
        await empty.archiveConversation([ChatMessage(role: .assistant, content: "Hallo")])
        await empty.archiveConversation([])
        try expect(!FileManager.default.fileExists(atPath: root2 + "/Lumi"), "leeres Gespräch erzeugt nichts")
      },
      CheckCase("Gedächtnis: nichts bei ausgeschalteter Einstellung oder ohne Vault; Tagesabschluss legt ab") {
        let (off, rootOff) = try await vaultRig(memory: false)
        try chat(off, ["Frage"])
        await off.chatClear()
        try expect(!FileManager.default.fileExists(atPath: rootOff + "/Lumi"), "Einstellung aus")
        let (svc, _, _) = try TimersUndoSearchChecks.rig()
        try chat(svc, ["Frage"])
        await svc.chatClear()
        try expectEqual(try svc.store.messages.list(limit: 5).count, 0, "Chat trotzdem geleert")
        let (day, rootDay) = try await vaultRig()
        try chat(day, ["Heute viel zu tun"])
        await day.answerDayEnd(.done)
        try expect(try String(contentsOfFile: rootDay + Self.day, encoding: .utf8).contains("Heute viel zu tun"), "Tagesabschluss")
      },
      CheckCase("Gedächtnis: Systemprompt-Abschnitt aus den letzten drei Zusammenfassungen, gekürzt, als fremd markiert") {
        let long = (1...10).map { "- Punkt \($0) " + String(repeating: "x", count: 150) }.joined(separator: "\n")
        let root = try AuditVaultChecks.tempVault([
          "Lumi/Gespräche/2026-10-08.md": "---\ncreated: x\n---\nThemen: Alt",
          "Lumi/Gespräche/2026-10-09.md": "Themen: Neun\n- a", "Lumi/Gespräche/2026-10-10.md": "Themen: Zehn\n- b",
          "Lumi/Gespräche/2026-10-11.md": "Themen: Elf\n" + long])
        let notes = ConversationMemory.recentNotes(root: root, lumiFolder: "Lumi")
        try expect(notes.count <= ConversationMemory.maxPromptChars, "höchstens 1200 Zeichen: \(notes.count)")
        try expect(notes.hasPrefix("2026-10-11: Themen: Elf"), "neueste zuerst")
        try expect(!notes.contains("Alt") && !notes.contains("created"), "nur drei, ohne Front matter")
        var s = TabySettings()
        s.markdownVaultPath = root
        let p = prompt(s, notes: notes)
        try expect(p.contains(ForeignContent.open + "\n" + notes), "als fremder Inhalt")
        s.vaultMemory = false
        try expect(!prompt(s, notes: notes).contains("2026-10-11"), "aus = kein Abschnitt")
      },
    ]
  }
}
