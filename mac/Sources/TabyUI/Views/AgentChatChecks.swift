// Prüfungen und Beispiel-Läufe für den Agenten-Chat (Auswahl, Verlauf, Eingabe-Modus, Laufzeit).
import Foundation
import TabyCore

/// Beispiel-Läufe für die Snapshots `view-agents-chat` und `view-agents-chat-running`.
enum AgentChatPreview {
  static let earlier = AgentRun(id: "1", prompt: "Räume den Downloads-Ordner des Projekts auf", directory: "/Users/ich/Projekte/web",
                                startedAt: "2026-10-11T08:10", status: .done, result: "Fertig: 12 Dateien verschoben, 3 gelöscht.")

  /// Ein fertiger Lauf mit Verlauf und Sitzung, oder ein laufender ohne Ende.
  static func run(running: Bool) -> AgentRun {
    let user = AgentMessage(id: 1, kind: .user, text: "Lass die Tests laufen und behebe, was fehlschlägt.")
    let intro = AgentMessage(id: 2, kind: .text, text: "Ich lese zuerst die Testausgabe.")
    let bash = AgentMessage(id: 3, kind: .tool, text: "Bash", detail: "swift test")
    let read = AgentMessage(id: 4, kind: .tool, text: "Read", detail: "AgentChatViews.swift")
    if running {
      return AgentRun(id: "2", prompt: "Lass die Tests laufen und behebe, was fehlschlägt.", directory: "/Users/ich/Projekte/lumi",
                      startedAt: "2026-10-11T08:56", status: .running, steps: ["Bash: swift test"],
                      messages: [user, intro, read, bash], changedFiles: ["AgentRunViews.swift"])
    }
    let approval = AgentMessage(id: 5, kind: .approval, text: "Erlaubt: Edit AgentRunViews.swift")
    let answer = AgentMessage(id: 6, kind: .text, text: "Ein Test prüfte eine Zeitangabe falsch. Ich habe die Rechnung korrigiert.")
    let result = AgentMessage(id: 7, kind: .result, text: "Fertig: alle 42 Tests laufen grün.")
    return AgentRun(id: "2", prompt: "Lass die Tests laufen und behebe, was fehlschlägt.", directory: "/Users/ich/Projekte/lumi",
                    startedAt: "2026-10-11T08:20", status: .done, steps: ["Bash: swift test"], result: "Fertig: alle 42 Tests laufen grün.",
                    messages: [user, intro, bash, read, approval, answer, result], sessionId: "sitzung-42",
                    changedFiles: ["AgentRunViews.swift", "AgentChatViews.swift"])
  }
}

enum AgentChatChecks {
  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Agenten-Chat: gewählter Lauf ist der neueste, im Neu-Modus keiner, sonst die Auswahl") {
        let runs = [AgentChatPreview.earlier, AgentChatPreview.run(running: false)]
        let chat = AgentChatState()
        try expectEqual(AgentChatLogic.selected(runs, chat: chat)?.id, "2")
        chat.select("1")
        try expectEqual(AgentChatLogic.selected(runs, chat: chat)?.id, "1")
        chat.startNew()
        try expect(AgentChatLogic.selected(runs, chat: chat) == nil, "Neu zeigt keinen Lauf")
        try expect(chat.newMode && chat.selectedRunId == nil)
      },
      CheckCase("Agenten-Chat: ältere Läufe ohne Nachrichten zeigen Auftrag, Schritte und Ergebnis") {
        let lines = AgentChatLogic.lines(AgentChatPreview.earlier)
        try expectEqual(lines.map(\.kind), [.user, .result])
        try expectEqual(lines.first?.text, AgentChatPreview.earlier.prompt)
        let full = AgentChatLogic.lines(AgentChatPreview.run(running: false))
        try expectEqual(full.count, 7)
      },
      CheckCase("Agenten-Chat: Antwort nur an fertigen Lauf mit Sitzung") {
        try expect(!AgentChatLogic.canReply(nil))
        try expect(!AgentChatLogic.canReply(AgentChatPreview.run(running: true)), "laufend: keine Antwort")
        try expect(!AgentChatLogic.canReply(AgentChatPreview.earlier), "ohne Sitzung: neue Aufgabe")
        try expect(AgentChatLogic.canReply(AgentChatPreview.run(running: false)))
      },
      CheckCase("Agenten-Chat: neue Aufgabe startet im Ordner des gewählten Laufs, sonst im globalen") {
        try expectEqual(AgentChatLogic.newTaskFolder(AgentChatPreview.earlier, global: "/global"), "/Users/ich/Projekte/web")
        try expectEqual(AgentChatLogic.newTaskFolder(nil, global: "/global"), "/global")
      },
      CheckCase("Agenten-Chat: Laufzeit in Minuten und Stunden, Dateien und Freigaben") {
        try expectEqual(AgentChatLogic.elapsed(startedAt: "2026-10-11T08:56", now: "2026-10-11T09:00"), "4 Min")
        try expectEqual(AgentChatLogic.elapsed(startedAt: "2026-10-11T07:00", now: "2026-10-11T09:05"), "2 Std 5 Min")
        try expectEqual(AgentChatLogic.elapsed(startedAt: "kaputt", now: "2026-10-11T09:00"), nil)
        try expectEqual(AgentChatLogic.changedLabel([]), "keine")
        try expectEqual(AgentChatLogic.changedLabel(["a.swift"]), "1 Datei")
        try expectEqual(AgentChatLogic.changedLabel(["a.swift", "b.swift", "c.swift"]), "3 Dateien")
        let denied = AgentMessage(id: 1, kind: .approval, text: "Abgelehnt: rm -rf")
        try expect(AgentChatLogic.isDenied(denied))
        try expect(!AgentChatLogic.isDenied(AgentMessage(id: 2, kind: .approval, text: "Erlaubt: Edit")))
      },
    ]
  }
}
