// Prüfungen und Snapshots: Hermes-Chat und Befehlsliste (Plan S1/S2, Mockup hermes-chat-slash-menue.html).
// Logik als reine Funktionen geprüft (Reihenfolge, Filter, kein Treffer, ausgegraut, Hermes-Chat-Variante); die Bilder folgen den Nummern des Mockups.
import SwiftUI
import TabyCore

enum HermesChatUIChecks {
  static let skills: [ModInfo] = [
    skill("wochenplan", "Wochenplan", "Sieht offene Aufgaben und die Termine der Woche durch und schlägt einen Plan vor."),
    skill("meeting", "Meeting-Vorbereitung", "Nimmt den nächsten Termin und sucht passende Mails, Notizen und Kontakte für eine kurze Vorbereitung."),
    skill("abschluss", "Tagesabschluss", "Fasst erledigte und offene Aufgaben des Tages zusammen und öffnet dafür einen Mail-Entwurf."),
  ]

  static func skill(_ command: String, _ name: String, _ description: String, enabled: Bool = true, approved: Bool = true) -> ModInfo {
    ModInfo(manifest: ModManifest(id: "skill-" + command, name: name, description: description, kind: .skill, command: command),
            enabled: enabled, approved: approved)
  }

  static func ctx(ready: Bool = true, hermesChat: Bool = false, new: Bool = false, mods: [ModInfo] = skills) -> SlashMenuLogic.Context {
    SlashMenuLogic.Context(hermesReady: ready, inHermesChat: hermesChat, isNewChat: new, skills: SlashMenuLogic.skills(from: mods))
  }

  static func commands(_ m: SlashMenuLogic.Menu?) -> [String] { m?.entries.map(\.command) ?? [] }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Hermes-Zeichen: lädt die SVG aus dem Ordner, Reserve ohne Ordner, Menü ohne Vogel-Symbol") {
        let dir = HermesMark.resourceDirectory
        defer { HermesMark.resourceDirectory = dir }
        let img = try expectNotNil(HermesMark.image, "SVG nicht geladen: \(String(describing: dir))")
        try expect(img.width > 0 && img.height > 0)
        HermesMark.resourceDirectory = nil
        try expect(HermesMark.image == nil, "ohne Ordner greift die Reserve")
        for c in [ctx(new: true), ctx(ready: false, new: true), ctx(hermesChat: true)] {
          let m = try expectNotNil(SlashMenuLogic.menu(input: "/", c))
          try expect(!m.entries.contains { $0.symbol == "bird" })
        }
      },
      CheckCase("Hermes im laufenden Chat (Hauptchat): „/hermes “ bietet den eigenen Hermes-Chat an, im neuen oder Hermes-Chat nicht, ohne Einrichtung nicht") {
        let f = SlashMenuLogic.offersOwnHermesChat
        try expect(f("/hermes prüfe", false, false, true), "im laufenden Chat")
        try expect(!f("/hermes prüfe", true, false, true), "neuer Chat: wird ohnehin Hermes-Chat")
        try expect(!f("/hermes prüfe", false, true, true), "Hermes-Chat")
        try expect(!f("/hermes prüfe", false, false, false), "Hermes nicht bereit")
        try expect(!f("/hermes", false, false, true) && !f("Hallo", false, false, true), "erst mit „/hermes “")
      },
      CheckCase("Befehlsliste: „/“ öffnet, Leerzeichen oder anderer Anfang schließt; Reihenfolge Hermes, Skills (alphabetisch), Befehle") {
        try expect(SlashMenuLogic.isOpen("/") && SlashMenuLogic.isOpen("/he"))
        try expect(!SlashMenuLogic.isOpen("") && !SlashMenuLogic.isOpen("hallo /") && !SlashMenuLogic.isOpen("/hermes ") && !SlashMenuLogic.isOpen("/a\nb"))
        let m = try expectNotNil(SlashMenuLogic.menu(input: "/", ctx(new: true)))
        try expectEqual(m.groups.map(\.title), ["Hermes", "Skills", "Befehle"])
        try expectEqual(commands(m), ["/hermes", "/abschluss", "/meeting", "/wochenplan", "/erweiterungen", "/recherche"], "Erweiterungen verwalten schließt die Skills-Gruppe")
        try expectEqual(m.selected, 0, "der erste Eintrag ist vorgewählt")
        try expectEqual(m.entries[0].detail, SlashMenuLogic.hermesNew, "im neuen Chat: Hermes-Chat starten")
        try expectEqual(m.entries[1].detail, skills[2].manifest.description, "Beschreibung aus dem Manifest")
        try expectEqual(m.footer.trailing, "Tippen filtert")
        try expectEqual(m.footer.keys.map(\.label), ["wählen", "einfügen", "schließen"])
        // Mitten in einem Chat: derselbe Eintrag, der Satz sagt ehrlich, dass daraus kein Hermes-Chat wird.
        let mid = try expectNotNil(SlashMenuLogic.menu(input: "/", ctx(new: false)))
        try expectEqual(mid.entries[0].detail, SlashMenuLogic.hermesMid)
        try expect(!mid.entries[0].detail.contains("starten"))
        // Nur freigegebene und eingeschaltete Skills; ein Skill „hermes“ nur ohne Einrichtung.
        let mods = skills + [skill("aus", "Aus", "x", enabled: false), skill("neu", "Neu", "x", approved: false), skill("hermes", "Mein Hermes", "Eigener Skill")]
        try expect(!commands(SlashMenuLogic.menu(input: "/", ctx(mods: mods))).contains("/aus"))
        try expect(!commands(SlashMenuLogic.menu(input: "/", ctx(mods: mods))).contains("/neu"))
        try expectEqual(commands(SlashMenuLogic.menu(input: "/", ctx(mods: mods))).filter { $0 == "/hermes" }.count, 1, "kein doppelter Hermes-Eintrag")
        try expect(commands(SlashMenuLogic.menu(input: "/", ctx(ready: false, mods: mods))).filter { $0 == "/hermes" }.count == 2, "ohne Einrichtung gilt der Skill")
      },

      CheckCase("Befehlsliste: Tippen filtert nach dem Anfang, leere Gruppen verschwinden, ein Treffer ist vorgewählt") {
        let he = try expectNotNil(SlashMenuLogic.menu(input: "/he", ctx(new: true)))
        try expectEqual(he.groups.map(\.title), ["Hermes"])
        try expectEqual(commands(he), ["/hermes"])
        let me = try expectNotNil(SlashMenuLogic.menu(input: "/me", ctx(new: true)))
        try expectEqual(me.groups.map(\.title), ["Skills"])
        try expectEqual(me.current?.command, "/meeting")
        try expectEqual(commands(SlashMenuLogic.menu(input: "/HE", ctx(new: true))), ["/hermes"], "Groß/Klein egal")
        try expectEqual(commands(SlashMenuLogic.menu(input: "/re", ctx(new: true))), ["/recherche"])
        try expectEqual(commands(SlashMenuLogic.menu(input: "/hermes", ctx(new: true))), ["/hermes"])
        // Mitten im Wort wird nicht gefunden: „/ermes“ ist kein Anfang.
        try expect(SlashMenuLogic.menu(input: "/ermes", ctx(new: true))?.noHit == true)
      },

      CheckCase("Befehlsliste: kein Treffer zeigt „Kein Befehl gefunden“, die Fußzeile nur Esc, ⏎ sendet den Text so wie er ist") {
        let m = try expectNotNil(SlashMenuLogic.menu(input: "/xyz", ctx(new: true)))
        try expect(m.noHit)
        try expectEqual(m.query, "xyz")
        try expectEqual(m.footer.keys.map(\.label), ["schließen"])
        try expectEqual(SlashMenuLogic.noHitText, "Kein Befehl gefunden")
        try expect(m.current == nil, "nichts zum Einfügen: ⏎ bleibt das Senden")
      },

      CheckCase("Befehlsliste: Hermes nicht eingerichtet – ausgegraut mit Weg zur Einrichtung, ⏎ öffnet die Einstellungen statt einzufügen") {
        let m = try expectNotNil(SlashMenuLogic.menu(input: "/", ctx(ready: false, new: true)))
        let h = m.entries[0]
        try expectEqual(h.command, "/hermes")
        try expect(h.disabled)
        try expectEqual(h.detail, "Hermes ist noch nicht eingerichtet")
        try expectEqual(h.hint, "Hermes einrichten")
        try expectEqual(m.selected, 0, "vorgewählt, damit ⏎ gleich zur Einrichtung führt")
        try expectEqual(SlashMenuLogic.pick(h), .openSettings)
        try expectEqual(m.footer.keys.map(\.label), ["wählen", "einrichten", "schließen"])
        try expectEqual(m.groups.map(\.title), ["Hermes", "Skills", "Befehle"], "Skills und Befehle laufen normal")
        let s = m.entries[1]
        try expectEqual(SlashMenuLogic.pick(s), .insert("/abschluss "), "Skill: Befehl samt Leerzeichen, gesendet wird nie")
        try expectEqual(SlashMenuLogic.pick(SlashMenuLogic.menu(input: "/", ctx(new: true))!.entries[0]), .insert("/hermes "))
      },

      CheckCase("Befehlsliste: im Hermes-Chat steht „/lumi“ vorn, „/hermes“ fehlt, Hinweis „mit Verlauf“") {
        let m = try expectNotNil(SlashMenuLogic.menu(input: "/", ctx(hermesChat: true)))
        try expectEqual(m.groups.map(\.title), ["Lumi", "Skills", "Befehle"])
        try expectEqual(m.entries[0].command, "/lumi")
        try expect(!commands(m).contains("/hermes"))
        try expectEqual(m.footer.trailing, "mit Verlauf")
        // Auch ohne Einrichtung bleibt „/lumi“ (der Ausweg), nie ein ausgegrauter Hermes-Eintrag.
        let off = try expectNotNil(SlashMenuLogic.menu(input: "/", ctx(ready: false, hermesChat: true)))
        try expectEqual(off.entries[0].command, "/lumi")
        try expect(off.entries.allSatisfy { !$0.disabled })
        try expectEqual(commands(SlashMenuLogic.menu(input: "/lu", ctx(hermesChat: true))), ["/lumi"])
      },

      CheckCase("Befehlsliste: ↑↓ ohne Umbruch, Auswahl bleibt im Bereich, Beschreibung nur erste Zeile") {
        try expectEqual(SlashMenuLogic.move(0, by: -1, count: 5), 0)
        try expectEqual(SlashMenuLogic.move(4, by: 1, count: 5), 4)
        try expectEqual(SlashMenuLogic.move(1, by: 1, count: 5), 2)
        try expectEqual(SlashMenuLogic.move(3, by: 1, count: 0), 0)
        try expectEqual(SlashMenuLogic.menu(input: "/", ctx(new: true), selected: 99)?.selected, 5)
        try expectEqual(SlashMenuLogic.oneLine("Erste Zeile.\nZweite Zeile."), "Erste Zeile.")
      },

      CheckCase("Hermes-Chat Anzeige: Antwort ohne Vorsatz und mit Absender, im normalen Chat wie heute „Hermes:“, „/lumi“ als „an Lumi“") {
        let call = ToolCall(id: "c1", name: "ask_hermes", arguments: "{}")
        let msgs: [ChatMessage] = [
          ChatMessage(role: .user, content: "Prüfe den Server"),
          ChatMessage(role: .assistant, content: nil, toolCalls: [call]),
          ChatMessage(role: .tool, content: ForeignContent.wrap(JSONValue.object(["ok": true, "untrusted_content": "nginx läuft"]).jsonString()),
                      name: "ask_hermes", toolCallId: "c1"),
          ChatMessage(role: .user, content: "/lumi Fass das zusammen"),
          ChatMessage(role: .assistant, content: "Hermes:\nDirekter Text"),
        ]
        let h = ChatLogic.display(msgs, rows: true, hermesChat: true)
        try expectEqual(h.map(\.text), ["Prüfe den Server", "nginx läuft", "Fass das zusammen", "Direkter Text"])
        try expectEqual(h.map(\.hermes), [false, true, false, true])
        try expectEqual(h.map(\.toLumi), [false, false, true, false])
        let n = ChatLogic.display(msgs, rows: true)
        try expectEqual(n[1].text, "Hermes:\nnginx läuft", "normaler Chat wie heute")
        try expect(n.allSatisfy { !$0.hermes && !$0.toLumi })
        // Der Text vor dem Speichern: „/hermes“ fällt weg, nie in einem normalen Chat mit Verlauf.
        try expectEqual(SlashMenuLogic.shownUserText("/hermes prüfe", hermesChat: false, isNewChat: true, hermesReady: true).text, "prüfe")
        try expectEqual(SlashMenuLogic.shownUserText("/hermes prüfe", hermesChat: false, isNewChat: false, hermesReady: true).text, "/hermes prüfe")
        try expectEqual(SlashMenuLogic.shownUserText("/hermes prüfe", hermesChat: false, isNewChat: true, hermesReady: false).text, "/hermes prüfe")
      },

      CheckCase("Hermes-Chat Kennzeichnung: Kopf, Verlaufszeile, Menü, Hinweisblock, Platzhalter, Ankündigung beim Tippen") {
        let t = ChatHistoryChecks.thread("h", "Prüfe den Server", "2026-12-16T14:52", kind: .hermes)
        try expectEqual(ChatHistoryLogic.subtitle(t, isNew: false, now: ChatHistoryChecks.now, noModel: false), "Hermes-Chat · Nachrichten gehen an Hermes")
        var w = t; w.activity = .waitingForYou
        try expectEqual(ChatHistoryLogic.subtitle(w, isNew: false, now: ChatHistoryChecks.now, noModel: false), "Hermes-Chat · wartet auf dich")
        var a = t; a.activity = .answering
        try expectEqual(ChatHistoryLogic.meta(a, now: ChatHistoryChecks.now), ChatHistoryLogic.RowMeta(text: "", dot: .accent))
        try expectEqual(ChatHistoryLogic.meta(w, now: ChatHistoryChecks.now).dot, .warn)
        try expectEqual(ChatMenuPalette.items(for: t).map(\.kind), [.rename, .continueNormal, .saveVault, .saveFile, .copy, .delete])
        let normal = ChatHistoryChecks.thread("n", "Normal", "2026-12-16T14:52")
        try expect(!ChatMenuPalette.items(for: normal).contains { $0.kind == .continueNormal }, "nur im Hermes-Chat")
        try expect(!ChatMenuPalette.items(for: ChatHistoryChecks.thread("m", "Hauptchat", "2026-12-16T08:40", kind: .main)).contains { $0.kind == .continueNormal })
        try expectEqual(ChatMenuPalette.Item(kind: .continueNormal).title, "Als normalen Chat weiterführen")
        let u = DisplayMessage(id: 0, role: .user, text: "x")
        try expect(ChatHermesLogic.showBanner(hermesChat: true, display: [u]), "frischer Hermes-Chat")
        try expect(ChatHermesLogic.showBanner(hermesChat: true, display: []))
        try expect(!ChatHermesLogic.showBanner(hermesChat: true, display: [u, u]), "nicht mehr nach der zweiten Nachricht")
        try expect(!ChatHermesLogic.showBanner(hermesChat: false, display: [u]))
        try expectEqual(SlashMenuLogic.placeholder(hermesChat: true, locked: false, queued: false, lockedText: "L", other: "Frag Lumi ..."), "An Hermes schreiben …")
        try expectEqual(SlashMenuLogic.placeholder(hermesChat: true, locked: false, queued: true, lockedText: "L", other: "x"), "Schreib weiter – wird eingereiht")
        try expectEqual(SlashMenuLogic.placeholder(hermesChat: true, locked: true, queued: true, lockedText: "L", other: "x"), "L")
        try expectEqual(SlashMenuLogic.placeholder(hermesChat: false, locked: false, queued: false, lockedText: "L", other: "Frag Lumi ..."), "Frag Lumi ...")
        try expect(SlashMenuLogic.announcesHermesChat(input: "/hermes prüfe", isNewChat: true, hermesReady: true))
        try expect(!SlashMenuLogic.announcesHermesChat(input: "/hermes", isNewChat: true, hermesReady: true), "erst mit Leerzeichen")
        try expect(!SlashMenuLogic.announcesHermesChat(input: "/hermes prüfe", isNewChat: false, hermesReady: true), "nur im neuen Chat")
        try expect(!SlashMenuLogic.announcesHermesChat(input: "/hermes prüfe", isNewChat: true, hermesReady: false))
      },

      CheckCase("Hermes-Fehlerzeile: nur nach einem Hermes-Auftrag, Aktionen nur unter der letzten Zeile und nur im Leerlauf") {
        let log = failLog + [ChatMessage(role: .assistant, content: "Hermes ist nicht erreichbar.")]
        let d = ChatLogic.display(log, hermesChat: true)
        let i = d.count - 1
        try expectEqual(ChatHermesLogic.failureLine(in: d, at: i, hermesChat: true), "Hermes ist nicht erreichbar.")
        try expect(ChatHermesLogic.showActions(in: d, at: i, busy: false, cardsWaiting: false))
        try expect(!ChatHermesLogic.showActions(in: d, at: i, busy: true, cardsWaiting: false), "während der Arbeit keine Aktionen")
        try expect(!ChatHermesLogic.showActions(in: d, at: i, busy: false, cardsWaiting: true), "mit wartender Karte keine Aktionen")
        // Eine Antwort von Hermes mit demselben Satz ist kein Fehler; eine Folgenachricht nimmt die Aktionen weg.
        try expect((ChatHermesLogic.failureLine(in: d, at: 1, hermesChat: true) == nil))
        let more = ChatLogic.display(log + [ChatMessage(role: .user, content: "Noch mal")], hermesChat: true)
        try expect(!ChatHermesLogic.showActions(in: more, at: i, busy: false, cardsWaiting: false))
        try expect(ChatHermesLogic.failureLine(in: more, at: i, hermesChat: true) != nil, "die Zeile bleibt, nur ohne Aktionen")
        // Normaler Chat: nur nach „/hermes …“; ein anderer Satz von Lumi bleibt Lumi-Text.
        let n1 = ChatLogic.display([ChatMessage(role: .user, content: "/hermes prüfe den Server"), ChatMessage(role: .assistant, content: "Hermes ist nicht erreichbar.")])
        try expect(ChatHermesLogic.failureLine(in: n1, at: 1, hermesChat: false) != nil)
        let n2 = ChatLogic.display([ChatMessage(role: .user, content: "Wie spät ist es?"), ChatMessage(role: .assistant, content: "Abgebrochen.")])
        try expect((ChatHermesLogic.failureLine(in: n2, at: 1, hermesChat: false) == nil))
        // „An Lumi“ im Hermes-Chat ist kein Hermes-Auftrag.
        let l = ChatLogic.display([ChatMessage(role: .user, content: "/lumi hallo"), ChatMessage(role: .assistant, content: "Abgebrochen.")], hermesChat: true)
        try expect((ChatHermesLogic.failureLine(in: l, at: 1, hermesChat: true) == nil))
        // Ergebniszeile von „Verbindung prüfen“; „nicht eingerichtet“ öffnet stattdessen die Einstellungen.
        try expectEqual(ChatHermesLogic.checkLine(.ok)?.text, "Hermes antwortet.")
        try expectEqual(ChatHermesLogic.checkLine(.failed("Hermes lehnt den Schlüssel ab."))?.failed, true)
        try expect(ChatHermesLogic.checkLine(.notSetUp) == nil)
      },

      CheckCase("Hermes-Karte: Titel „Auftrag an Hermes senden?“, Knöpfe „Ablehnen“ und „An Hermes senden“; andere Karten unverändert") {
        let p = PendingConfirmation(id: "1", tool: "ask_hermes", summary: "x", createdAt: "2026-12-16T14:52")
        try expectEqual(ConfirmationCards.title(p), "Auftrag an Hermes senden?")
        try expectEqual(ConfirmationCards.confirmLabel(p), "An Hermes senden")
        let d = PendingConfirmation(id: "2", tool: "delete_task", summary: "x", createdAt: "2026-12-16T14:52")
        try expectEqual(ConfirmationCards.confirmLabel(d), "Löschen")
      },
    ]
  }

  // MARK: - Snapshots

  static let hq = "Prüfe den Server: läuft nginx noch und wie voll ist die Platte?"
  static let answer = "nginx läuft seit 12 Tagen. Die Platte / ist zu 71 % belegt, 38 GB sind frei. Letzter Neustart war am 2. Dezember.\nAuffällig: 3 fehlgeschlagene SSH-Logins heute Nacht, alle von derselben Adresse."

  static func hermesPair(_ body: String = answer, id: String = "c1") -> [ChatMessage] {
    [ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: id, name: "ask_hermes", arguments: "{}")]),
     ChatMessage(role: .tool, content: JSONValue.object(["ok": true, "untrusted_content": .string(body)]).jsonString(), name: "ask_hermes", toolCallId: id)]
  }

  static var failLog: [ChatMessage] { hermesLog + [ChatMessage(role: .user, content: "Und seit wann ist das mit den Logins?")] }

  static var hermesLog: [ChatMessage] { [ChatMessage(role: .user, content: hq)] + hermesPair() }

  @MainActor private static func fake(active: String, threads: [ChatThread], messages: [ChatMessage] = [], sidebar: Bool = false,
                                      pending: [PendingConfirmation] = []) -> FakeServices {
    let f = FakeServices(sample: false)
    f.current.chatThreads = threads
    f.current.activeChatThreadId = active
    f.current.settings.chatHistorySidebar = sidebar
    f.current.messages = messages
    f.current.mods = skills
    f.current.pendingConfirmations = pending
    return f
  }

  @MainActor private static func page(_ f: FakeServices, input: String = "", ui: ChatHistoryUI? = nil, ready: Bool = true, selected: Int = 0,
                                      controller: ChatController? = nil, width: CGFloat = 680) -> AnyView {
    MeetingChatSession.shared.reset()
    let model = AppModel(services: f, preloaded: f.current)
    let c = controller ?? ChatController()
    c.input = input
    return AnyView(ChatView(state: f.current, controller: c, history: ui ?? ChatHistoryUI(), hermesReady: ready, slashSelected: selected).tabyPage()
      .environmentObject(model).tabyNow(ChatHistoryChecks.now).environment(\.tabySnapshot, true)
      .environment(\.tabyPageWidth, width).tabyContentCap(470))
  }

  private static func hermesThread(_ a: ChatThreadActivity = .idle) -> ChatThread {
    ChatHistoryChecks.thread("h1", "Prüfe den Server: läuft nginx noch?", "2026-12-16T14:52", n: 3, kind: .hermes, a)
  }

  private static func withHermes(_ a: ChatThreadActivity = .idle) -> [ChatThread] {
    var t = ChatHistoryChecks.threads()
    t.insert(hermesThread(a), at: 1)
    t.append(ChatHistoryChecks.thread("hb", "Hermes: Backup prüfen", "2026-12-15T17:20", kind: .hermes))
    return t
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: 680, height: 470)
    let narrow = CGSize(width: 440, height: 470)
    let week = ChatHistoryChecks.thread("w", "Wochenübersicht", "2026-12-16T14:30", n: 2)
    let weekLog = [ChatMessage(role: .user, content: "Wie steht es um meine Woche?"),
                   ChatMessage(role: .assistant, content: "Fünf Termine, der dichteste Tag ist Mittwoch. Dazu 7 offene Aufgaben.")]
    let card = PendingConfirmation(id: "k1", tool: "ask_hermes", summary: "Auftrag an Hermes (127.0.0.1:8642): „Und seit wann ist das mit den Logins?“",
                                   createdAt: "2026-12-16T14:53", threadId: "h1")
    return [
      SnapshotSpec("hermes-chat-1a-slash-new", size: size) { page(fake(active: "neu", threads: ChatHistoryChecks.threads()), input: "/") },
      SnapshotSpec("hermes-chat-1b-slash-mid", size: size) { page(fake(active: "w", threads: [week] + ChatHistoryChecks.threads(), messages: weekLog), input: "/") },
      SnapshotSpec("hermes-chat-2a-filter-he", size: size) { page(fake(active: "neu", threads: ChatHistoryChecks.threads()), input: "/he") },
      SnapshotSpec("hermes-chat-2b-filter-me", size: size) { page(fake(active: "w", threads: [week] + ChatHistoryChecks.threads(), messages: weekLog), input: "/me") },
      SnapshotSpec("hermes-chat-3a-no-hit", size: size) { page(fake(active: "neu", threads: ChatHistoryChecks.threads()), input: "/xyz") },
      SnapshotSpec("hermes-chat-4a-not-ready", size: size) { page(fake(active: "neu", threads: ChatHistoryChecks.threads()), input: "/", ready: false) },
      SnapshotSpec("hermes-chat-4b-not-ready-reply", size: size) {
        let t = ChatHistoryChecks.thread("p", "Prüfe den Server", "2026-12-16T14:31", n: 2)
        return page(fake(active: "p", threads: [t] + ChatHistoryChecks.threads(),
                         messages: [ChatMessage(role: .user, content: "/hermes prüfe den Server"),
                                    ChatMessage(role: .assistant, content: HermesChatRules.notSetUp)]), ready: false)
      },
      SnapshotSpec("hermes-chat-5a-announce", size: size) {
        page(fake(active: "neu", threads: ChatHistoryChecks.threads()), input: "/hermes prüfe den Server: läuft nginx noch?")
      },
      SnapshotSpec("hermes-chat-5b-just-started", size: size) {
        let c = ChatController(thinking: true, pendingUserText: nil, turnThread: "h1")
        return page(fake(active: "h1", threads: withHermes(.answering), messages: [ChatMessage(role: .user, content: "Prüfe den Server: läuft nginx noch?")], sidebar: true),
                    ui: ChatHistoryUI(), controller: c)
      },
      SnapshotSpec("hermes-chat-6a-running", size: size) {
        page(fake(active: "h1", threads: withHermes(), messages: hermesLog, sidebar: true))
      },
      SnapshotSpec("hermes-chat-6b-working", size: size) {
        let log = hermesLog + [ChatMessage(role: .user, content: "Und seit wann ist das mit den Logins?")]
        let c = ChatController(thinking: true, turnThread: "h1")
        return page(fake(active: "h1", threads: withHermes(.answering), messages: log, sidebar: true), controller: c)
      },
      SnapshotSpec("hermes-chat-6c-error", size: size) {
        page(fake(active: "h1", threads: withHermes(), messages: failLog + [ChatMessage(role: .assistant, content: "Hermes ist nicht erreichbar.")], sidebar: true))
      },
      SnapshotSpec("hermes-chat-6c2-error-normal-chat", size: size) {
        let log = weekLog + [ChatMessage(role: .user, content: "/hermes prüfe den Server"), ChatMessage(role: .assistant, content: "Hermes lehnt den Schlüssel ab.")]
        return page(fake(active: "w", threads: [week] + ChatHistoryChecks.threads(), messages: log, sidebar: true))
      },
      SnapshotSpec("hermes-chat-6c3-error-narrow", size: narrow) {
        page(fake(active: "h1", threads: withHermes(), messages: failLog + [ChatMessage(role: .assistant, content: "Hermes hat nicht innerhalb von 10 Minuten geantwortet.")]), width: narrow.width)
      },
      SnapshotSpec("hermes-chat-6d-single-order", size: size) {
        let log = weekLog + [ChatMessage(role: .user, content: "/hermes prüfe den Server"),
                             ChatMessage(role: .assistant, content: "Hermes:\nnginx läuft seit 12 Tagen. Die Platte / ist zu 71 % belegt, 38 GB sind frei.")]
        return page(fake(active: "w", threads: [week] + ChatHistoryChecks.threads(), messages: log, sidebar: true))
      },
      SnapshotSpec("hermes-chat-7a-confirm", size: size) {
        page(fake(active: "h1", threads: withHermes(.waitingForYou), messages: hermesLog + [ChatMessage(role: .user, content: "Und seit wann ist das mit den Logins?")],
                  sidebar: true, pending: [card]))
      },
      SnapshotSpec("hermes-chat-8a-slash-in-hermes-chat", size: size) {
        page(fake(active: "h1", threads: withHermes(), messages: hermesLog, sidebar: true), input: "/")
      },
      SnapshotSpec("hermes-chat-8b-to-lumi", size: size) {
        let log = hermesLog + [ChatMessage(role: .user, content: "/lumi Fass das für meine Notizen in drei Stichpunkten zusammen"),
                               ChatMessage(role: .assistant, content: "• nginx läuft, 12 Tage Laufzeit\n• Platte 71 % voll, 38 GB frei\n• 3 fehlgeschlagene SSH-Logins, eine Adresse")]
        return page(fake(active: "h1", threads: withHermes(), messages: log, sidebar: true))
      },
      SnapshotSpec("hermes-chat-8c-menu", size: size) {
        page(fake(active: "h1", threads: withHermes(), messages: hermesLog, sidebar: true),
             ui: ChatHistoryUI(menu: .init(id: "h1", anchor: CGPoint(x: 390, y: 40))))
      },
      SnapshotSpec("hermes-chat-8d-back-toast", size: size) {
        page(fake(active: "w", threads: [week] + ChatHistoryChecks.threads(), messages: weekLog, sidebar: true), ui: ChatHistoryUI(backToast: "w"))
      },
      SnapshotSpec("hermes-chat-9a-narrow-slash", size: narrow) {
        page(fake(active: "h1", threads: withHermes(), messages: hermesLog), input: "/", width: narrow.width)
      },
      SnapshotSpec("hermes-chat-9b-narrow-working", size: narrow) {
        let log = [ChatMessage(role: .user, content: hq)] + hermesPair() + [ChatMessage(role: .user, content: "Und seit wann ist das mit den Logins?")]
        return page(fake(active: "h1", threads: withHermes(.answering), messages: log), controller: ChatController(thinking: true, turnThread: "h1"), width: narrow.width)
      },
    ]
  }
}
