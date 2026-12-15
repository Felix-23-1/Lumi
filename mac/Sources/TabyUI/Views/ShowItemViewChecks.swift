// Prüfungen und Snapshot für „Lumi zeigt Gefundenes“: Verlauf → leise Zeile mit „Öffnen“, AppModel.show → Reiter.
import SwiftUI
import TabyCore

enum ShowItemViewChecks {
  static func shown(_ kind: String, _ id: String, _ title: String) -> ChatMessage {
    ChatMessage(role: .tool, content: #"{"ok":true,"target":{"kind":"\#(kind)","id":"\#(id)","title":"\#(title)"}}"#, name: "show_item")
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Chat: erfolgreiches hand_to_agent wird zur Zeile „Agent arbeitet daran“ mit Ziel im Agenten, Fehler bleibt Werkzeugzeile") {
        let ok = ChatMessage(role: .tool, content: #"{"ok":true,"confirmed":true,"run_id":"r1","target":{"kind":"agentRun","id":"r1","title":"Aufräumen"}}"#, name: "hand_to_agent")
        let d = ChatLogic.display([ok])
        try expectEqual(d.first?.show, ShowTarget(kind: .agentRun, id: "r1", title: "Aufräumen"))
        try expectEqual(d.first?.text, "Agent arbeitet daran: Aufräumen")
        let busy = ChatMessage(role: .tool, content: #"{"ok":false,"code":"BUSY","error":"Es laufen schon zwei Agenten."}"#, name: "hand_to_agent")
        try expectEqual(ChatLogic.display([busy], rows: false).first?.show, nil)
        let call = ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: "c1", name: "hand_to_agent", arguments: #"{"task":"Geheimer Auftrag"}"#)])
        let rejected = ChatMessage(role: .tool, content: #"{"ok":false,"code":"REJECTED","error":"x"}"#, name: "hand_to_agent", toolCallId: "c1")
        let rows = ChatLogic.display([call, rejected], rows: true)
        try expect(rows.contains { $0.row?.title == "Abgelehnt" } && !rows.contains { $0.text.contains("Geheimer Auftrag") }, "Zeile ohne Auftragstext")
      },
      CheckCase("Chat: erfolgreiches show_item wird zur Zeile mit Ziel, Fehler bleibt Textzeile") {
        let d = ChatLogic.display([shown("vaultNote", "Notes/Plan.md", "Wochenplan")])
        try expectEqual(d.count, 1)
        try expectEqual(d.first?.show, ShowTarget(kind: .vaultNote, id: "Notes/Plan.md", title: "Wochenplan"))
        try expect(d.first?.isAction == true, "Aktionszeile")
        let failed = ChatMessage(role: .tool, content: #"{"ok":false,"code":"NOT_FOUND","error":"Die Notiz gibt es nicht mehr."}"#, name: "show_item")
        let f = ChatLogic.display([failed])
        try expectEqual(f.first?.show, nil)
        try expectEqual(f.first?.text, "Aktion fehlgeschlagen: Die Notiz gibt es nicht mehr.")
        let other = ChatMessage(role: .tool, content: shown("task", "t1", "x").content, name: "add_task")
        try expectEqual(ChatLogic.shownTarget(other), nil, "nur show_item")
        let noId = ChatMessage(role: .tool, content: #"{"ok":true,"target":{"kind":"task","id":"","title":"x"}}"#, name: "show_item")
        try expectEqual(ChatLogic.shownTarget(noId), nil, "ohne Kennung keine Zeile")
        let badKind = ChatMessage(role: .tool, content: #"{"ok":true,"target":{"kind":"unsinn","id":"1","title":"x"}}"#, name: "show_item")
        try expectEqual(ChatLogic.shownTarget(badKind), nil, "unbekannte Art")
        for k in [ShowTarget.Kind.task, .note, .event, .vaultNote, .file] {
          try expect(!ChatLogic.showSymbol(k).isEmpty, "Symbol \(k)")
        }
      },
      CheckCase("Zeigen: Aufgabe, Notiz, Obsidian-Notiz und Termin öffnen den passenden Reiter mit Fokus") {
        let model = AppModel(services: FakeServices())
        var tabs: [TabyTab] = []
        model.onOpenTab = { tabs.append($0) }
        model.show(ShowTarget(kind: .task, id: "t1", title: "A"))
        try expectEqual(model.focusedTaskId, "t1")
        model.show(ShowTarget(kind: .note, id: "n1", title: "B"))
        try expectEqual(model.focusedNoteId, "n1")
        model.show(ShowTarget(kind: .vaultNote, id: "Notes/Plan.md", title: "C"))
        try expectEqual(model.focusedVaultPath, "Notes/Plan.md")
        model.show(ShowTarget(kind: .event, id: "e1", title: "D"))
        try expectEqual(tabs, [.tasks, .notes, .notes, .calendar])
        try expectEqual(ObsidianLogic.fileTitle("Notes/Plan.md"), "Plan")
      },
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    [
      SnapshotSpec("view-chat-show-item", size: CGSize(width: TabLayout.contentWidth, height: 340)) {
        let fake = FakeServices()
        fake.current.messages = [
          ChatMessage(role: .user, content: "Zeig mir meine Notiz zum Wochenplan"),
          shown("vaultNote", "Notes/Plan.md", "Wochenplan"),
          shown("task", "t1", "Steuererklärung abgeben"),
          shown("event", "e1", "Zahnarzt"),
          ChatMessage(role: .assistant, content: "Hier ist deine Notiz „Wochenplan“. Dazu passen noch eine Aufgabe und ein Termin."),
        ]
        let model = AppModel(services: fake)
        return AnyView(ChatView(state: fake.current).tabyPage()
          .environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
      },
    ]
  }
}
