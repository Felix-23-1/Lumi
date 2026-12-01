// Prüfungen und Beispiel-Läufe für den Agenten-Chat (Auswahl, Verlauf, Eingabe-Modus, Laufzeit).
import Foundation
import SwiftUI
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

extension AgentChatPreview {
  /// Lauf im Lumi-Ordner mit Schritten wie in Claude Code: Lesen, Befehl mit Ausgabe, Diff, neue Datei, Markdown,
  /// ein laufender Befehl und Text, der gerade hereinströmt.
  static var live: AgentRun {
    let dir = AgentWorkspace.live.root + "/website"
    func tool(_ id: Int, _ d: AgentToolDetail) -> AgentMessage { AgentMessage(id: id, kind: .tool, text: d.label, detail: d.encoded) }
    let diff = AgentLineDiff.diff("body {\n  margin: 0;\n  color: #222;\n}", "body {\n  margin: 0 auto;\n  max-width: 720px;\n  color: #222;\n}")
    let edit = AgentToolDetail(name: "Edit", id: "e", target: "style.css", input: diff.lines.joined(separator: "\n"),
                               added: diff.added, removed: diff.removed, running: false)
    let write = AgentToolDetail(name: "Write", id: "w", target: "kontakt.html",
                                input: ["<form action=\"/senden\">", "  <label>Name <input name=\"name\"></label>", "</form>"].map { "+ " + $0 }.joined(separator: "\n"),
                                added: 3, running: false)
    let ls = AgentToolDetail(name: "Bash", id: "l", target: "ls", input: "ls", output: "index.html\nstyle.css\nbilder", running: false)
    let read = AgentToolDetail(name: "Read", id: "r", target: "index.html", output: "<!doctype html>", running: false)
    let test = AgentToolDetail(name: "Bash", id: "t", target: "npm test", input: "npm test")
    let answer = """
      **Das Gerüst steht.** Die Seite nutzt `style.css` und ein [Formular](https://example.org).

      `★ Insight ─────────────────────────────────────`
      - Jedes Feld braucht ein `label`, sonst liest VoiceOver nur „Textfeld“.
      - `max-width` hält Zeilen lesbar.
      `─────────────────────────────────────────────────`

      ```html
      <form action="/senden" method="post">
      ```
      """
    let messages = [
      AgentMessage(id: 1, kind: .user, text: "Bau mir eine kleine Startseite mit Kontaktformular."),
      AgentMessage(id: 2, kind: .text, text: "Ich schaue mir zuerst an, was schon da ist."),
      tool(3, read), tool(4, ls), tool(5, edit), tool(6, write),
      AgentMessage(id: 7, kind: .text, text: answer),
      tool(8, test),
      AgentMessage(id: 9, kind: .text, text: "Jetzt prüfe ich, ob die Tests", detail: AgentToolDetail.streamingMarker),
    ]
    return AgentRun(id: "live", prompt: "Bau mir eine kleine Startseite mit Kontaktformular.", directory: dir,
                    startedAt: "2026-10-11T08:56", status: .running, steps: ["Bash: npm test"], messages: messages,
                    changedFiles: ["style.css", "kontakt.html", "index.html", "bilder/logo.png", "scripts/deploy.sh", "README.md", "außerhalb: /etc/hosts"])
  }

  /// Chat-Zustand mit aufgeklapptem Diff (Schritt 5) und Befehl (Schritt 4).
  @MainActor static func liveChat() -> AgentChatState {
    let chat = AgentChatState()
    chat.select("live")
    chat.expanded = [AgentChatState.stepKey("live", 5), AgentChatState.stepKey("live", 4)]
    return chat
  }

  /// Insel und Fenster in Ruhig und Pfirsich: laufender Verlauf, nach oben gescrollt (Pille), Kontrollfeld mit Ausgaben.
  @MainActor static var snapshots: [SnapshotSpec] {
    var out: [SnapshotSpec] = []
    for p in [ThemePalette.ruhig, .pfirsich] {
      func themed(_ s: IslandStore) {
        s.previewState?.settings.theme = p.id
        s.previewState?.settings.insetCard = p.insetDefault
        s.previewState?.agentRuns = [live]
      }
      out.append(ShellSnapshots.islandAt("open-agents-live-\(p.id)", now: "2026-10-11T09:00") { s, _ in
        themed(s)
        s.previewContent = AnyView(AgentsView(installed: true, runs: [live], chat: liveChat()).tabyPage())
        s.open(tab: .agents)
      })
      out.append(ShellSnapshots.islandAt("open-agents-scrolled-\(p.id)", now: "2026-10-11T09:00") { s, _ in
        themed(s)
        s.previewContent = AnyView(AgentsView(installed: true, runs: [live], chat: liveChat(), scrolledUp: true).tabyPage())
        s.open(tab: .agents)
      })
      out.append(SnapshotSpec("window-agents-live-\(p.id)", size: CGSize(width: 1100, height: 720)) {
        Theme.palette = p
        let model = AppModel(services: FakeServices())
        return AnyView(DetachedAgentsView(runs: [live], chat: liveChat())
          .background(p.window).environmentObject(model).tabyNow("2026-10-11T09:00").environment(\.tabySnapshot, true))
      })
    }
    // Schmale Notch ohne Seitenspalte: Kontrollfeld klappt im Verlauf über die volle Breite auf.
    out.append(SnapshotSpec("view-agents-live-controls", size: CGSize(width: TabLayout.contentWidth, height: 420)) {
      let model = AppModel(services: FakeServices())
      return AnyView(AgentsView(installed: true, runs: [live], chat: liveChat(), showControls: true, scrolledUp: true).tabyPage()
        .environmentObject(model).tabyNow("2026-10-11T09:00").environment(\.tabySnapshot, true)
        .frame(maxHeight: .infinity, alignment: .top))
    })
    return out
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
      CheckCase("Agenten-Markdown: Codezaun, Listen, Überschrift und „★ Insight“ als Hinweis statt Strichen") {
        let text = "# Plan\nErst **lesen**.\n\n- eins\n- zwei\n  weiter\n1. a\n2. b\n\n```swift\nlet x = 1\n\nprint(x)\n```\n`★ Insight ─────────`\nKurz erklärt.\n`─────────────`\n---\nEnde"
        try expectEqual(AgentMarkdown.blocks(text), [
          .heading(1, "Plan"), .paragraph("Erst **lesen**."), .list(["eins", "zwei\nweiter"], ordered: false), .list(["a", "b"], ordered: true),
          .code("let x = 1\n\nprint(x)"), .insight("Insight", "Kurz erklärt."), .paragraph("Ende"),
        ])
        try expectEqual(AgentMarkdown.blocks("```\nnie geschlossen"), [.code("nie geschlossen")])
        try expectEqual(AgentMarkdown.blocks("#kein Titel"), [.paragraph("#kein Titel")])
        try expect(!AgentMarkdown.isRule("**"), "fett ist keine Linie")
        try expectEqual(AgentMarkdown.bulleted("- a\n1. b\nc"), "• a\n1. b\nc")
        let inline = AgentMarkdown.inline("ein `code` und **fett**")
        try expectEqual(String(inline.characters), "ein code und fett")
      },
      CheckCase("Agenten-Verlauf: folgt dem Ende, bis jemand hochscrollt; Wachstum allein ändert nichts; Sprung folgt wieder") {
        var f = AgentFollow()
        f.update(offset: 0, viewport: 300, content: 300)
        try expect(f.following && !f.showsJumpPill)
        f.update(offset: 0, viewport: 300, content: 900)
        try expect(f.following, "nur gewachsen")
        f.update(offset: 600, viewport: 300, content: 900)
        try expect(f.following, "am Ende")
        f.update(offset: 200, viewport: 300, content: 900)
        try expect(!f.following && f.showsJumpPill, "hochgescrollt")
        f.update(offset: 200, viewport: 300, content: 1500)
        try expect(!f.following, "bleibt oben, während Text kommt")
        f.update(offset: 1190, viewport: 300, content: 1500)
        try expect(f.following, "innerhalb der Toleranz wieder unten")
        f.leave(); try expect(f.showsJumpPill)
        f.jumped(); try expect(f.following)
      },
      CheckCase("Agenten-Schritte: Symbole, Diff-Färbung, höchstens 40 Zeilen, Bash zeigt Befehl und Ausgabe") {
        try expectEqual(AgentStepLogic.symbol("Bash"), "terminal")
        try expectEqual(AgentStepLogic.symbol("Edit"), "square.and.pencil")
        let bash = AgentToolDetail(name: "Bash", input: "npm test", output: "ok", running: false)
        try expectEqual(AgentStepLogic.bodyLines(bash), ["$ npm test", "", "ok"])
        let edit = AgentToolDetail(name: "Edit", input: "- a\n+ b", output: "Datei geändert", running: false)
        try expectEqual(AgentStepLogic.bodyLines(edit), ["- a", "+ b"], "Diff ohne Erfolgsmeldung")
        try expectEqual(AgentStepLogic.tint("+ b", diff: true), .added)
        try expectEqual(AgentStepLogic.tint("- a", diff: true), .removed)
        try expectEqual(AgentStepLogic.tint("- a", diff: false), .plain)
        let many = (0..<100).map(String.init)
        let v = AgentStepLogic.visible(many, showAll: false)
        try expectEqual(v.lines.count, 40); try expectEqual(v.hidden, 60)
        try expectEqual(AgentStepLogic.visible(many, showAll: true).hidden, 0)
      },
      CheckCase("Agenten-Ausgaben: nur Dateien im Lumi-Ordner, Programme nur im Finder, +/− summiert, Sprung zur ersten Änderung") {
        let ws = AgentWorkspace(root: "/Users/ich/Lumi Agenten")
        var run = AgentChatPreview.live
        run.directory = "/Users/ich/Lumi Agenten/website"
        run.changedFiles = ["index.html", "../../geheim.txt", "außerhalb: /etc/hosts", "bilder/logo.png"]
        let files = AgentOutputs.files(run, workspace: ws)
        try expectEqual(files.map(\.relative), ["index.html", "bilder/logo.png"])
        try expectEqual(files.first?.path, "/Users/ich/Lumi Agenten/website/index.html")
        try expectEqual(AgentOutputs.symbol("bilder/logo.png"), "photo")
        try expectEqual(AgentOutputs.symbol("style.css"), "chevron.left.forwardslash.chevron.right")
        try expectEqual(AgentOutputs.symbol("notiz.txt"), "doc")
        try expectEqual(AgentOutputs.activation(path: "/w/index.html", isExecutable: false, isDirectory: false), .open)
        try expectEqual(AgentOutputs.activation(path: "/w/deploy.sh", isExecutable: false, isDirectory: false), .reveal)
        try expectEqual(AgentOutputs.activation(path: "/w/Tool.app", isExecutable: false, isDirectory: true), .reveal)
        try expectEqual(AgentOutputs.activation(path: "/w/run", isExecutable: true, isDirectory: false), .reveal)
        let t = AgentOutputs.totals(AgentChatPreview.live)
        try expectEqual(t.added, 5); try expectEqual(t.removed, 1)
        try expectEqual(AgentOutputs.firstChange(AgentChatPreview.live), 5)
        try expectEqual(AgentOutputs.firstChange(AgentChatPreview.earlier), nil)
      },
    ]
  }
}
