// Prüfungen und Bilder zum Chat im großen Fenster (Plan X): Logik (Leistenmodus, Lesespalte, Datumstrenner, Gruppierung,
// Nach-unten-Schwellen, Hinweiszeile, Fuß, Anhängen) und alle Szenen des Mockups in drei Größen, dunkel und hell.
import SwiftUI
import TabyCore

enum ChatWindowChecks {
  static let now = "2026-05-14T09:50"

  // MARK: Logik

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Chat-Fenster: Leistenmodus nach Breite und Einstellung, Grenze 880") {
        typealias L = ChatWindowLogic
        try expectEqual(L.railMode(width: 879, sidebarOn: true), .overlay, "unter 880: Überlagerung, egal was die Einstellung sagt")
        try expectEqual(L.railMode(width: 640, sidebarOn: false), .overlay)
        try expectEqual(L.railMode(width: 880, sidebarOn: true), .fixed)
        try expectEqual(L.railMode(width: 1100, sidebarOn: false), .hidden, "ab 880 gilt die Einstellung")
      },
      CheckCase("Chat-Fenster: Lesespalte min(720, Breite − Leiste − 56)") {
        typealias L = ChatWindowLogic
        try expectEqual(L.readingWidth(window: 1100, mode: .fixed), 720)
        try expectEqual(L.readingWidth(window: 980, mode: .fixed), 660)
        try expectEqual(L.readingWidth(window: 1100, mode: .hidden), 720)
        try expectEqual(L.readingWidth(window: 640, mode: .overlay), 584)
        try expectEqual(L.readingWidth(window: 300, mode: .overlay), 280, "nie schmaler als 280")
      },
      CheckCase("Chat-Fenster: Datumstrenner bei Tageswechsel, erster bekannter Tag, Mitternacht, unbekannte Zeit") {
        typealias L = ChatWindowLogic
        let today = "2026-05-14T09:50"
        let t = ["2026-05-13T23:58", "2026-05-14T00:01", "", "2026-05-14T09:41", "2026-05-10T10:00", "2026-05-14T09:45"]
        let s = L.separators(times: t, now: today)
        try expectEqual(s[0], "Gestern", "erster bekannter Tag bekommt einen Trenner")
        try expectEqual(s[1], "Heute", "Mitternacht trennt")
        try expectEqual(s[2], nil, "unbekannte Zeit: kein Trenner")
        try expectEqual(s[3], nil, "gleicher Tag wie davor")
        try expectEqual(s[4], "So 10. Mai", "älter: Wochentag, Tag, Monat")
        try expectEqual(s[5], "Heute")
        try expectEqual(L.separators(times: ["", ""], now: today), [:], "ohne Zeiten keine Trenner")
        try expectEqual(L.dayLabel("2025-12-24", today: "2026-05-14"), "Mi 24. Dezember 2025", "anderes Jahr nennt das Jahr")
        try expectEqual(L.time(at: 5, in: ["a"]), "", "Index hinter der Liste = unbekannt")
        try expectEqual(L.time(at: -1, in: ["a"]), "")
        try expectEqual(L.timeLabel("2026-05-14T14:58"), "14:58")
        try expectEqual(L.timeLabel("2026-05-14"), nil)
      },
      CheckCase("Chat-Fenster: Werkzeugzeilen — ab zwei fertigen Schritten gruppiert, Laufendes, Fehler, Rückgängig und Karten bleiben einzeln") {
        typealias L = ChatWindowLogic
        func row(_ id: String, _ phase: ToolRow.Phase = .done, undo: Bool = false, undone: Bool = false) -> DisplayMessage {
          var r = ToolRow(id: id, tool: "t", phase: phase, title: "Schritt \(id)")
          r.undoAvailable = undo; r.undone = undone
          return DisplayMessage(id: Int(id) ?? 0, role: .tool, text: "", isAction: true, row: r)
        }
        let text = DisplayMessage(id: 9, role: .assistant, text: "Fertig")
        try expectEqual(L.entries([row("0"), row("1"), row("2"), text]), [.group([0, 1, 2]), .item(3)])
        try expectEqual(L.entries([row("0"), text]), [.item(0), .item(1)], "ein Schritt allein bleibt eine Zeile")
        try expectEqual(L.entries([row("0"), row("1", .running), row("2")]), [.item(0), .item(1), .item(2)], "laufender Schritt trennt")
        try expectEqual(L.entries([row("0"), row("1"), row("2", .failed), row("3"), row("4")]), [.group([0, 1]), .item(2), .group([3, 4])])
        try expectEqual(L.entries([row("0"), row("1", undo: true)]), [.item(0), .item(1)], "rücknehmbar bleibt sichtbar")
        try expectEqual(L.entries([row("0", .waiting), row("1", .waiting)]), [.item(0), .item(1)], "Rückfragen nie verschluckt")
        let card = DisplayMessage(id: 5, role: .assistant, text: "Dokument", isAction: true, document: "d1")
        try expectEqual(L.entries([row("0"), card, row("1")]), [.item(0), .item(1), .item(2)], "Karten sind eigene Elemente")
        // Streaming-Neuaufbau: dieselbe Reihenfolge, dieselben Gruppen
        let a = [row("0"), row("1"), row("2")]
        try expectEqual(L.entries(a), L.entries(a))
        try expectEqual(L.groupTitle([ToolRow(id: "a", tool: "t", phase: .done, title: "Kalender gelesen"),
                                      ToolRow(id: "b", tool: "t", phase: .done, title: "Aufgaben gelesen"),
                                      ToolRow(id: "c", tool: "t", phase: .done, title: "Aufgaben gelesen")]),
                        "3 Schritte: Kalender gelesen, Aufgaben gelesen ×2")
      },
      CheckCase("Chat-Fenster: display liefert je Zeile die Quell-Nachricht, ändert aber nichts an den Zeilen") {
        let msgs = ChatListChecks.round(ChatListChecks.eventsJSON(ChatListChecks.week), reply: "Antwort")
        let a = ChatLogic.display(msgs, rows: true, now: now)
        let b = ChatLogic.displaySourced(msgs, rows: true, now: now)
        try expectEqual(a, b.items, "gleiche Zeilen wie display")
        try expectEqual(b.items.count, b.sources.count)
        try expectEqual(b.sources.first, 0, "die Frage kommt aus Nachricht 0")
        try expectEqual(b.sources.last, 3, "die Antwort aus Nachricht 3")
        try expect(b.items.indices.contains { b.items[$0].row != nil && b.sources[$0] == 2 }, "die Werkzeugzeile aus dem Ergebnis (Nachricht 2)")
      },
      CheckCase("Chat-Fenster: Nach unten erscheint ab 120 pt, geht erst unter 60 pt, „Neue Antwort“ nur beim Streamen") {
        typealias L = ChatWindowLogic
        try expect(!L.jumpVisible(distance: 120, wasVisible: false) && L.jumpVisible(distance: 121, wasVisible: false))
        try expect(L.jumpVisible(distance: 100, wasVisible: true), "Hysterese: bleibt sichtbar")
        try expect(L.jumpVisible(distance: 61, wasVisible: true) && !L.jumpVisible(distance: 60, wasVisible: true))
        try expectEqual(L.jumpLabel(streaming: true), "Neue Antwort")
        try expectEqual(L.jumpLabel(streaming: false), "Nach unten")
      },
      CheckCase("Chat-Fenster: Hinweiszeile je Zustand") {
        typealias L = ChatWindowLogic
        try expectEqual(L.hint(hermesChat: false, slashOpen: false, listening: false, locked: false), "⏎ senden · / Befehle · Dateien und Bilder hineinziehen")
        try expectEqual(L.hint(hermesChat: true, slashOpen: false, listening: false, locked: false), "⏎ an Hermes senden · /lumi Frage an Lumi")
        try expectEqual(L.hint(hermesChat: true, slashOpen: true, listening: false, locked: false), "Gesendet wird erst mit deinem nächsten ⏎", "Befehlsliste schlägt Hermes")
        try expectEqual(L.hint(hermesChat: false, slashOpen: true, listening: true, locked: false), "Lumi hört zu · Mikrofon beendet das Diktat", "Diktat schlägt Befehlsliste")
        try expectEqual(L.hint(hermesChat: false, slashOpen: false, listening: false, locked: true), nil, "gesperrt: keine Hinweiszeile")
      },
      CheckCase("Chat-Fenster: Fuß der Leiste je Aufbewahrung (7/30/90/immer/aus)") {
        typealias L = ChatWindowLogic
        try expectEqual(L.retentionFooter(days: 7), "Chats bleiben 7 Tage")
        try expectEqual(L.retentionFooter(days: 30), "Chats bleiben 30 Tage")
        try expectEqual(L.retentionFooter(days: 90), "Chats bleiben 90 Tage")
        try expectEqual(L.retentionFooter(days: 0), "Chats bleiben gespeichert")
        try expectEqual(L.retentionFooter(days: -1), "Chats werden beim Beenden gelöscht")
      },
      CheckCase("Chat-Fenster: Vorschau-Schalter — Beschriftung, Standard an, Leiste und Einstellungen schreiben dasselbe Feld") {
        typealias L = ChatWindowLogic
        try expectEqual(L.previewToggleTitle(on: true), "Vorschau ausblenden")
        try expectEqual(L.previewToggleTitle(on: false), "Vorschau zeigen")
        let f = FakeServices(sample: true, today: "2026-05-14")
        try expect(f.current.settings.chatListPreview, "Standard: an")
        // Einstellungen: Formular ändert das Feld → Diff ist genau dieses Feld.
        var form = f.current.settings
        form.chatListPreview = false
        let fromForm = SettingsLogic.patch(from: f.current.settings, to: form)
        try expectEqual(fromForm.chatListPreview, false)
        try expect(fromForm.chatHistoryDays == nil && fromForm.chatHistorySidebar == nil, "nur dieses Feld")
        // Leiste: derselbe Patch, gleiche Funktion, gleiche Wirkung.
        let saved = await f.updateSettings(SettingsPatch(chatListPreview: false), apiKey: nil)
        try expect(!saved.chatListPreview, "gespeichert")
        let back = await f.updateSettings(SettingsPatch(chatListPreview: !saved.chatListPreview), apiKey: nil)
        try expect(back.chatListPreview, "Umschalten zurück")
      },
      CheckCase("Chat-Fenster: Kontextzeile aus Zahlen, ohne Zahlen nur der zweite Satz; alle sechs Beispiele in zwei Gruppen") {
        typealias L = ChatWindowLogic
        let tail = "Frag mich etwas – oder gib mir etwas zu erledigen."
        try expectEqual(L.contextLine(events: 3, openTasks: 5), "Heute: 3 Termine, 5 offene Aufgaben. " + tail)
        try expectEqual(L.contextLine(events: 1, openTasks: 1), "Heute: 1 Termin, 1 offene Aufgabe. " + tail)
        try expectEqual(L.contextLine(events: 0, openTasks: 2), "Heute: 2 offene Aufgaben. " + tail)
        try expectEqual(L.contextLine(events: 0, openTasks: 0), tail)
        let all = ChatView.examplePrompts + ChatView.morePrompts
        try expectEqual(all.count, 6)
        try expectEqual(Set(all).count, 6, "sechs verschiedene Beispiele")
      },
      CheckCase("Chat-Fenster: Anhängen (Grenze des Dateidialogs) — höchstens 4 Bilder, höchstens 3 Dateien, keine Doppelten") {
        typealias L = ChatWindowLogic
        let imgs = (1...6).map { "/tmp/b\($0).png" }
        let r = L.attach(existing: ["/tmp/b1.png"], chosen: Array(imgs.dropFirst()))
        try expectEqual(r.files.filter(ImageEncoder.isImage).count, 4, "vier Bilder")
        try expectEqual(r.skippedImages, 2)
        let f = L.attach(existing: [], chosen: ["/tmp/a.pdf", "/tmp/b.pdf", "/tmp/c.pdf", "/tmp/d.pdf", "/tmp/a.pdf"])
        try expectEqual(f.files, ["/tmp/a.pdf", "/tmp/b.pdf", "/tmp/c.pdf"], "drei Dateien wie beim Ziehen")
        let m = L.attach(existing: ["/tmp/x.png"], chosen: ["/tmp/y.docx", "/tmp/x.png"])
        try expectEqual(m.files, ["/tmp/x.png", "/tmp/y.docx"], "Bild und Datei zusammen, Doppeltes nur einmal")
        try expectEqual(L.attach(existing: [], chosen: []).files, [])
      },
      CheckCase("Chat-Fenster: Sprache am Code-Zaun je Block, unfertiger Zaun beim Streamen zählt nicht") {
        let t = "A\n```swift\nlet x = 1\n```\nB\n```\nnackt\n```\n~~~"
        try expectEqual(AgentMarkdown.fenceLanguages(t), ["swift", ""])
        try expectEqual(AgentMarkdown.fenceLanguages("```bash\nls", streaming: false), ["bash"])
        try expectEqual(AgentMarkdown.fenceLanguages("Text\n```ba", streaming: true), [], "die unfertige letzte Zeile ist kein Zaun")
        try expectEqual(AgentMarkdown.fenceLanguages("```c++ \nx\n```"), ["c++"])
      },
    ]
  }

  // MARK: Bilder

  enum Scene: String, CaseIterable { case empty, run, history, hermes, error, confirm, slash, attach, nomodel, jump, rail, nopreview }

  static let sizes: [(tag: String, size: CGSize)] = [("1100", CGSize(width: 1100, height: 720)), ("980", CGSize(width: 980, height: 680)),
                                                     ("schmal", CGSize(width: 700, height: 560)), ("min", CGSize(width: 640, height: 480))]

  static let runReply = """
    Diese Woche hast du 6 Termine, einen Konflikt am Donnerstag und 4 offene Aufgaben.

    | Aufgabe | Fällig | Aufwand |
    |---|---|---:|
    | Angebot für Herrn Brandt | Do 14. Mai | 90 min |
    | Reisepass verlängern | Mi 20. Mai | 30 min |
    | Steuererklärung | Fr 22. Mai | 180 min |

    Als Nächstes würde ich:

    1. den Zahnarzt auf Freitag 09:00 legen
    2. das Standup kurz vorbereiten
    3. den Roadmap-Review absagen, falls es eng wird

    Wenn du die Woche exportieren willst, geht das so:

    ```bash
    # Wochenübersicht als Markdown
    lumi export --woche 21 --format md
    ```

    Soll ich den Zahnarzt verschieben?
    """

  static func runMessages() -> [ChatMessage] {
    [ChatMessage(role: .user, content: "Was hat sich seit gestern Abend geändert?"),
     ChatMessage(role: .assistant, content: "Nichts Dringendes. Zwei neue Termine, eine Aufgabe ist jetzt überfällig."),
     ChatMessage(role: .user, content: "Gib mir einen Überblick über die Woche."),
     ChatListChecks.asks(ChatListChecks.call("c1", "list_events"), ChatListChecks.call("c2", "list_tasks")),
     ChatListChecks.answer("c1", "list_events", ForeignContent.wrap(ChatListChecks.eventsJSON(ChatListChecks.week))),
     ChatListChecks.answer("c2", "list_tasks", ForeignContent.wrap(ChatListChecks.tasksJSON(ChatListChecks.openTasks))),
     ChatMessage(role: .assistant, content: runReply)]
  }

  static let runTimes = ["2026-05-13T22:10", "2026-05-13T22:10", "2026-05-14T09:41", "2026-05-14T09:41", "2026-05-14T09:41", "2026-05-14T09:41", "2026-05-14T09:42"]

  @MainActor static func fake(_ scene: Scene) -> (f: FakeServices, c: ChatController) {
    let f = FakeServices(sample: true, today: "2026-05-14")
    f.fillChatThreadsSample()
    f.current.settings.chatHistoryDays = 30
    f.current.settings.chatHistorySidebar = true
    var c = ChatController()
    switch scene {
    case .empty, .nomodel, .slash, .attach:
      f.current.messages = []; f.current.messageTimes = []
      f.current.chatThreads[0].messageCount = 0; f.current.chatThreads[0].preview = ""
      if scene == .nomodel { f.current.settings.llmModel = ""; f.current.settings.hasApiKey = false }
      if scene == .slash { c.input = "/" }
      if scene == .attach { c.input = "Fass die Datei zusammen" }
    case .history:
      f.current.messages = [ChatMessage(role: .user, content: "Was hat sich seit gestern Abend geändert?"),
                            ChatMessage(role: .assistant, content: "Nichts Dringendes. Zwei neue Termine, eine Aufgabe ist jetzt überfällig."),
                            ChatMessage(role: .user, content: "Schau noch einmal in Kalender und Aufgaben."),
                            ChatListChecks.asks(ChatListChecks.call("c1", "list_events"), ChatListChecks.call("c2", "list_tasks")),
                            ChatListChecks.answer("c1", "list_events", ForeignContent.wrap(ChatListChecks.eventsJSON([]))),
                            ChatListChecks.answer("c2", "list_tasks", ForeignContent.wrap(ChatListChecks.tasksJSON([]))),
                            ChatMessage(role: .assistant, content: "Heute ist nichts mehr offen. Morgen steht nur das Standup an.")]
      f.current.messageTimes = ["2026-05-13T22:10", "2026-05-13T22:10", "2026-05-14T09:41", "2026-05-14T09:41", "2026-05-14T09:41", "2026-05-14T09:41", "2026-05-14T09:42"]
    case .run, .rail, .jump, .error, .confirm, .nopreview:
      f.current.messages = runMessages(); f.current.messageTimes = runTimes
      f.current.chatThreads[0].messageCount = 7; f.current.chatThreads[0].preview = "Soll ich den Zahnarzt verschieben?"
      if scene == .error { c = ChatController(error: ChatLogic.errorText(.network)); c.lastText = "Gib mir einen Überblick über die Woche." }
      if scene == .jump { c = ChatController(thinking: true, partialText: "Ich schaue noch einmal in den Kalender und") }
      if scene == .confirm {
        f.current.pendingConfirmations = [PendingConfirmation(id: "k1", tool: "delete_task", summary: "Aufgabe „Steuererklärung abschicken“ löschen",
                                                              createdAt: "2026-05-14T09:49", threadId: "main")]
      }
    case .hermes:
      f.current.activeChatThreadId = "c3"
      f.current.messages = HermesChatUIChecks.hermesLog + [ChatMessage(role: .user, content: "Und seit wann ist das mit den Logins?")]
      f.current.messageTimes = ["2026-05-14T09:30", "2026-05-14T09:30", "2026-05-14T09:31", "2026-05-14T09:31"].prefix(f.current.messages.count).map { $0 }
      c = ChatController(thinking: true, turnThread: "c3")
    }
    if scene == .nopreview { f.current.settings.chatListPreview = false }
    return (f, c)
  }

  @MainActor static func view(_ scene: Scene, size: CGSize, light: Bool) -> AnyView {
    Theme.palette = light ? .pfirsich : .ruhig
    MeetingChatSession.shared.reset()
    let (f, c) = fake(scene)
    let model = AppModel(services: f, preloaded: f.current)
    if scene == .attach { model.droppedFiles = ["/tmp/skizze.png", "/tmp/foto.jpg", "/tmp/Angebot Brandt.pdf"] }
    let chat = ChatView(state: f.current, controller: c, history: ChatHistoryUI(), hermesReady: true, railOpen: scene == .rail, jump: scene == .jump)
    return AnyView(VStack(spacing: 0) {
      StopBar(center: model.stop, chats: f.current.chatThreads).padding(.horizontal, 28)
      chat
    }
    .frame(width: size.width, height: size.height)
    .background(Theme.palette.window)
    .environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true)
    .environment(\.tabyDetached, true).environment(\.tabyFillHeight, true)
    .environment(\.colorScheme, Theme.palette.dark ? .dark : .light))
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    var out: [SnapshotSpec] = []
    for scene in Scene.allCases {
      for s in sizes {
        // Szenen, die erst bei schmaler Breite etwas zeigen, nur dort; die Überlagerung gibt es nur unter 880 pt.
        if scene == .rail && s.size.width >= 880 { continue }
        if s.tag == "min" && ![.run, .rail, .empty].contains(scene) { continue }
        if (scene == .history || scene == .nopreview) && s.tag != "980" { continue }
        // Hell zuerst, dunkel zuletzt: die Palette ist global und muss danach wieder „Ruhig“ sein.
        for light in [true, false] {
          out.append(SnapshotSpec("window-chat-\(scene.rawValue)-\(s.tag)-\(light ? "hell" : "dunkel")", size: s.size) {
            view(scene, size: s.size, light: light)
          })
        }
      }
    }
    return out
  }
}
