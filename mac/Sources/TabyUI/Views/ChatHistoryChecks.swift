// Prüfungen und Snapshots für den Chat-Verlauf (Bauplan O, Paket 5): Logik (Gruppen, Texte, Datum), Controller an der Kern-Grenze
// (Stub-Kern), Meeting-Bindung und alle Zustände des Mockups als Bilder (680 breit wie die offene Insel).
import SwiftUI
import TabyCore

private final class ChatFixedClock: TabyCore.Clock {
  let iso: String
  init(_ iso: String) { self.iso = iso }
  func now() -> Date { LocalTime.parse(iso) ?? Date(timeIntervalSince1970: 0) }
}

enum ChatHistoryChecks {
  static let now = "2026-12-16T15:00"

  static func thread(_ id: String, _ title: String, _ updated: String, n: Int = 4, kind: ChatThreadKind = .normal,
                     _ activity: ChatThreadActivity = .idle, key: String? = nil) -> ChatThread {
    ChatThread(id: id, title: title, kind: kind, meetingKey: key, createdAt: updated, updatedAt: updated, messageCount: n, activity: activity)
  }

  static func threads(urlaub: ChatThreadActivity = .idle, meet: ChatThreadActivity = .idle, rech: ChatThreadActivity = .idle) -> [ChatThread] {
    [thread("main", "Hauptchat", "2026-12-16T08:40", n: 12, kind: .main),
     thread("garten", "Bauplan Gartenhaus", "2026-12-16T14:52"),
     thread("meet", "Meeting: Angebot Müller GmbH", "2026-12-16T14:41", kind: .meeting, meet, key: "m1"),
     thread("urlaub", "Urlaub Februar planen", "2026-12-16T13:10", n: 2, urlaub),
     thread("rech", "Rechnung Steuerberater", "2026-12-15T18:02", n: 2, rech),
     thread("heute", "Was steht heute an?", "2026-12-15T08:12", n: 2),
     thread("mama", "Geschenk für Mama", "2026-12-12T10:00"),
     thread("kw", "Wochenplan KW 51", "2026-12-11T09:00")]
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Chat-Verlauf: Gruppen Immer da, Heute, Gestern, Letzte 7 Tage; neueste zuerst, leere Gruppen fehlen") {
        let s = ChatHistoryLogic.sections(threads().reversed(), now: now)
        try expectEqual(s.map(\.title), ["Immer da", "Heute", "Gestern", "Letzte 7 Tage"])
        try expectEqual(s[1].threads.map(\.id), ["garten", "meet", "urlaub"])
        try expectEqual(s[3].threads.map(\.id), ["mama", "kw"])
        try expectEqual(ChatHistoryLogic.sections([threads()[0]], now: now).map(\.title), ["Immer da"], "leerer Verlauf: nur der Hauptchat")
        let old = [thread("main", "Hauptchat", now, kind: .main), thread("x", "Alt", "2026-11-01T10:00")]
        try expectEqual(ChatHistoryLogic.sections(old, now: now).last?.title, "Älter")
      },
      CheckCase("Chat-Verlauf: Zeile rechts nennt die Tätigkeit, sonst die Zeit") {
        func m(_ a: ChatThreadActivity) -> ChatHistoryLogic.RowMeta { ChatHistoryLogic.meta(thread("t", "T", "2026-12-16T14:52", a), now: now) }
        try expectEqual(m(.idle).text, "14:52")
        try expectEqual(m(.answering).text, "antwortet …")
        try expectEqual(m(.answering).dot, .accent)
        try expectEqual(m(.queued).text, "in der Warteschlange")
        try expectEqual(m(.waitingForYou).text, "wartet auf dich")
        try expectEqual(m(.stopped).text, "gestoppt")
        try expectEqual(m(.stopped).dot, .off)
        try expectEqual(ChatHistoryLogic.meta(thread("t", "T", "2026-12-15T18:02"), now: now).text, "18:02", "gestern: Uhrzeit")
        try expectEqual(ChatHistoryLogic.meta(thread("t", "T", "2026-12-12T10:00"), now: now).text, "Sa")
        try expectEqual(ChatHistoryLogic.meta(thread("t", "T", "2026-12-01T10:00"), now: now).text, "01.12.")
      },
      CheckCase("Chat-Verlauf: Titel kürzen, Kopfzeile, Datum und Ablauf der Sicherungen") {
        try expectEqual(ChatHistoryLogic.shortTitle("Kurz"), "Kurz")
        let long = String(repeating: "a", count: 50)
        try expectEqual(ChatHistoryLogic.shortTitle(long, limit: 10), String(repeating: "a", count: 9) + "…")
        try expectEqual(ChatHistoryLogic.stamp("2026-12-16T14:52", now: now), "Heute, 14:52")
        try expectEqual(ChatHistoryLogic.stamp("2026-12-15T18:02", now: now), "Gestern, 18:02")
        try expectEqual(ChatHistoryLogic.hitDate("2026-12-03T10:00", now: now), "3. Dez.")
        try expectEqual(ChatHistoryLogic.hitDate("2026-12-11T10:00", now: now), "Fr")
        try expectEqual(ChatHistoryLogic.expiryText("2026-12-23"), "läuft am 23.12. ab")
        try expectEqual(ChatHistoryLogic.expiryText("2026-12-23T04:00"), "läuft am 23.12. ab")
        let g = threads()[1]
        try expectEqual(ChatHistoryLogic.subtitle(g, isNew: false, now: now, noModel: false), "Heute, 14:52 · 4 Nachrichten")
        try expectEqual(ChatHistoryLogic.subtitle(nil, isNew: true, now: now, noModel: true), "Kein Modell gewählt")
        try expectEqual(ChatHistoryLogic.subtitle(threads()[0], isNew: false, now: now, noModel: false), "Telegram, Aufträge und Hinweise landen hier")
        try expectEqual(ChatHistoryLogic.headerTitle(nil, isNew: true), "Neuer Chat")
      },
      CheckCase("Chat-Verlauf: Hauptchat bekommt einen leisen Punkt nur bei neuen Nachrichten und nur woanders") {
        let t = threads()
        try expect(ChatHistoryLogic.mainHasNew(t, active: "garten", seen: 10))
        try expect(!ChatHistoryLogic.mainHasNew(t, active: "garten", seen: 12))
        try expect(!ChatHistoryLogic.mainHasNew(t, active: "main", seen: 1))
        try expect(!ChatHistoryLogic.mainHasNew(t, active: "garten", seen: nil))
      },
      CheckCase("Chat-Verlauf: Breite – mit offener Leiste bleiben 400 pt Text (456 mit den Rändern) für den Chat") {
        try expectEqual(ChatHistoryLogic.chatWidth(pageWidth: IslandMetrics.paneWidth), 400)
        try expect(ChatHistoryLogic.chatWidth(pageWidth: IslandMetrics.paneWidth) + 56 >= 456)
        try expect(ChatHistoryLogic.isInline(pageWidth: IslandMetrics.paneWidth, detached: false))
        try expect(!ChatHistoryLogic.isInline(pageWidth: TabLayout.contentWidth, detached: false), "geteilte Ansicht (470): Liste statt Chat")
        try expect(ChatHistoryLogic.isInline(pageWidth: 470, detached: true))
      },
      CheckCase("Chat-Verlauf: Wartezeile nennt den Chat, in dem Lumi rechnet") {
        let t = threads(urlaub: .answering, rech: .queued)
        let other = ChatHistoryLogic.busyElsewhere(t, active: "rech")
        try expectEqual(other?.id, "urlaub")
        try expectEqual(ChatHistoryLogic.waitLine(other!), "Wird gesendet, sobald Lumi in „Urlaub Februar planen“ fertig ist")
        try expect(ChatHistoryLogic.busyElsewhere(t, active: "garten") == nil, "nur, wenn dieser Chat wartet")
      },
      CheckCase("Chat-Verlauf: Lösch-Texte sagen ehrlich, was weg ist und was bleibt; alle löschen verlangt das Wort") {
        let t = threads()[1]
        let d = ChatHistoryLogic.deleteText(t, backupDays: 7, vaultOn: true)
        try expectEqual(d.title, "„Bauplan Gartenhaus“ für immer löschen?")
        try expect(d.removes.first?.contains("alle 4 Nachrichten") == true)
        try expect(d.removes.contains { $0.contains("Lumi/Gespräche") })
        try expect(d.keeps.contains("noch bis zu 7 Tage") && d.keeps.contains("Protokoll") && d.keeps.contains("selbst exportiert"))
        try expectEqual(d.confirm, "Für immer löschen")
        try expect(d.running == nil && d.typeWord == nil)
        try expect(!ChatHistoryLogic.deleteText(t, backupDays: 7, vaultOn: false).removes.contains { $0.contains("Lumi/Gespräche") }, "ohne Vault kein Vault-Satz")
        let run = ChatHistoryLogic.deleteText(threads(urlaub: .answering)[3], backupDays: 1, vaultOn: false)
        try expectEqual(run.confirm, "Abbrechen und für immer löschen")
        try expect(run.running != nil && run.keeps.contains("1 Tag;"))
        let all = ChatHistoryLogic.deleteAllText(count: 14, messages: 1212, backupDays: 7, vaultOn: true)
        try expectEqual(all.title, "Alle 14 Chats für immer löschen?")
        try expectEqual(all.typeWord, "löschen")
      },
      CheckCase("Chat-Verlauf: Ergebnis nennt Ablaufdatum, alte Dateien ohne Marke und Vault-Problem; sonst nur ein Hinweis") {
        try expect(!ChatHistoryLogic.needsResult(ChatDeleteReport(messages: 4)))
        let r = ChatDeleteReport(messages: 4, backupsExpireAt: "2026-12-23", unmarkedSummaryFiles: 2, vaultProblem: "Notaus gilt.")
        let lines = ChatHistoryLogic.resultLines(r)
        try expectEqual(lines.count, 3)
        try expect(lines[0].contains("läuft am 23.12. ab"))
        try expect(lines[1].contains("2 alte Gesprächsdateien") && lines[1].contains("Sie bleiben"))
        try expectEqual(lines[2], "Notaus gilt.")
        try expect(ChatHistoryLogic.resultLines(ChatDeleteReport(unmarkedSummaryFiles: 1))[0].contains("Eine alte Gesprächsdatei"))
      },
      CheckCase("Chat-Verlauf: Aufbewahrung Aus/7/30/90/Immer = -1/7/30/90/0") {
        try expectEqual(ChatHistoryLogic.retention.map(\.id), [-1, 7, 30, 90, 0])
        try expectEqual(ChatHistoryLogic.retention.map(\.title), ["Aus", "7 Tage", "30 Tage", "90 Tage", "Immer"])
        try expect(ChatHistoryLogic.retentionHint(-1).hasPrefix("Aus:"))
      },
      CheckCase("Chat-Verlauf: Treffer-Wörter werden ohne Akzente und Groß/Klein hervorgehoben") {
        let p = ChatHistoryLogic.marked("Punkt Fundament, 9 Pfeiler", query: "fundament pfeiler")
        try expectEqual(p.filter(\.hit).map(\.text), ["Fundament", "Pfeiler"])
        try expectEqual(p.map(\.text).joined(), "Punkt Fundament, 9 Pfeiler")
        try expectEqual(ChatHistoryLogic.marked("Café", query: "cafe").filter(\.hit).count, 1)
      },
      CheckCase("Chat-Verlauf: Menü – Hauptchat „Verlauf leeren“, sonst Umbenennen und Löschen; dazwischen Sichern, Datei, Kopieren") {
        try expectEqual(ChatMenuPalette.items(for: threads()[0]).map(\.title).last, "Verlauf leeren")
        try expectEqual(ChatMenuPalette.items(for: threads()[1]).map(\.title).first, "Umbenennen")
        try expectEqual(ChatMenuPalette.items(for: threads()[1]).map(\.title).last, "Löschen …")
        try expect(!ChatMenuPalette.items(for: threads()[0]).contains { $0.kind == .delete || $0.kind == .rename }, "Hauptchat: weder löschen noch umbenennen")
      },
      CheckCase("⌘K: Chats stehen als eigene Gruppe, Treffer im Titel und in Nachrichten") {
        let hits = [ChatThreadHit(threadId: "garten", title: "Bauplan Gartenhaus", date: "2026-12-16T14:52", snippet: "… Fundament …", inTitle: false)]
        let items = PaletteLogic.items(query: "fundament", hits: [], files: [], chats: hits)
        let chat = items.first { $0.group == "Chats" }
        try expectEqual(chat?.title, "Bauplan Gartenhaus")
        try expectEqual(chat?.meta, "… Fundament …")
        if case .chat(let h)? = chat?.action { try expectEqual(h.threadId, "garten") } else { try expect(false, "Aktion .chat erwartet") }
        try expect(PaletteLogic.groupOrder.contains("Chats"))
      },

      // MARK: Controller an der Kern-Grenze (Stub)
      CheckCase("Chat-Verlauf: Nachricht in einem anderen Chat, während einer rechnet, wartet im Kern; Zurückziehen gibt den Text zurück") {
        let svc = StubServices()
        svc.chatDelayNs = 150_000_000
        var st = AppState(); st.chatThreads = threads(urlaub: .answering); st.activeChatThreadId = "garten"
        let model = AppModel(services: svc, preloaded: st)
        let chat = ChatController(thinking: true, turnThread: "urlaub")
        try expect(!chat.owns("garten") && chat.owns("urlaub"))
        chat.input = "Und noch eine Frage"
        chat.send(model)
        try expectEqual(chat.waiting.map(\.thread), ["garten"])
        try expectEqual(chat.queued, nil, "nicht als Einreihung im selben Chat")
        try expectEqual(chat.input, "")
        chat.withdrawWaiting(thread: "garten")
        try expect(chat.waiting.isEmpty)
        try expectEqual(chat.input, "Und noch eine Frage")
      },
      CheckCase("Chat-Verlauf: Nachricht im selben Chat wird wie bisher eingereiht") {
        let svc = StubServices()
        var st = AppState(); st.activeChatThreadId = "urlaub"
        let model = AppModel(services: svc, preloaded: st)
        let chat = ChatController(thinking: true, turnThread: "urlaub")
        chat.input = "Zweite"
        chat.send(model)
        try expectEqual(chat.queued, "Zweite")
        try expect(chat.waiting.isEmpty)
      },
      CheckCase("Chat-Verlauf: Notaus räumt die Schlange, die wartende Nachricht bleibt als Entwurf in der Eingabe") {
        let svc = StubServices()
        svc.chatError = LlmError(.unknown, ToolRegistry.lockedMessage)
        var st = AppState(); st.chatThreads = threads(urlaub: .answering); st.activeChatThreadId = "garten"
        let model = AppModel(services: svc, preloaded: st)
        let chat = ChatController(thinking: true, turnThread: "urlaub")
        chat.input = "Bitte später"
        chat.send(model)
        for _ in 0..<200 where !chat.waiting.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        try expect(chat.waiting.isEmpty)
        try expectEqual(chat.input, "Bitte später")
        try expectEqual(chat.error, nil, "kein Fehler, nur der Entwurf")
      },
      CheckCase("Chat-Verlauf: die Eingabe bleibt je Chat erhalten, gelöschte Chats verlieren ihren Entwurf") {
        let chat = ChatController()
        chat.input = "halb getippt"
        chat.swapDraft(from: "a", to: "b")
        try expectEqual(chat.input, "")
        chat.input = "in b"
        chat.swapDraft(from: "b", to: "a")
        try expectEqual(chat.input, "halb getippt")
        chat.swapDraft(from: "a", to: "b")
        try expectEqual(chat.input, "in b")
      },

      // MARK: Meeting-Bindung
      CheckCase("Meeting-Chat: die Sitzung steht nur im Chat zu ihrem Meeting und bleibt beim Wegwechseln stehen") {
        let s = MeetingChatSession()
        s.preview(title: "Angebot", phase: .asking, start: nil, rows: [], steps: [], threadId: "meet")
        try expect(s.shows(in: "meet") && !s.shows(in: "main"))
        try expect(s.listOpen(in: "meet") && !s.listOpen(in: "main"), "Freitext ändert die Liste nur im Meeting-Chat")
        try expectEqual(s.phase, .asking, "Phase bleibt")
        s.forget(thread: "andere")
        try expect(s.active)
        s.forget(thread: "meet")
        try expect(!s.active && s.threadId == nil, "gelöschter Meeting-Chat nimmt die Sitzung mit")
      },
      CheckCase("Meeting-Chat: zweite Sitzung bei offenen Vorschlägen fragt nach, Behalten ändert nichts, Verwerfen beginnt neu") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake)
        let s = MeetingChatSession()
        let c = ActionCandidate(id: "a", text: "Angebot", owner: "ich", due: nil, confidence: .clear, evidence: "x", atSeconds: 1)
        let row = MeetingChatLogic.Row(candidate: c, selected: true)
        s.preview(title: "Angebot Müller", phase: .asking, start: nil, rows: [row], steps: [], threadId: "meet")
        s.begin(meetingId: "m2", title: "Kickoff", now: now, model: model)
        try expectEqual(s.replaceRequest?.openTitle, "Angebot Müller")
        try expectEqual(s.title, "Angebot Müller", "nichts verworfen")
        s.keepCurrent()
        try expect(s.replaceRequest == nil && s.phase == .asking)
        s.begin(meetingId: "m2", title: "Kickoff", now: now, model: model)
        s.confirmReplace(model: model)
        try expectEqual(s.title, "Kickoff")
        await s.settled()
      },
    ]
  }

  // MARK: - Snapshots

  @MainActor private static func fakeState(active: String, threads: [ChatThread], sidebar: Bool = true,
                                           messages: [ChatMessage] = [], noModel: Bool = false) -> FakeServices {
    let fake = FakeServices(sample: false)
    fake.current.chatThreads = threads
    fake.current.activeChatThreadId = active
    fake.current.settings.chatHistorySidebar = sidebar
    fake.current.messages = messages
    if noModel { fake.current.settings.llmModel = "" }
    return fake
  }

  static let gartenLog: [ChatMessage] = [
    ChatMessage(role: .user, content: "Mach mir einen Bauplan fürs Gartenhaus: 3 × 4 m, Fundament, Material, Reihenfolge."),
    ChatMessage(role: .assistant, content: "Hier ist der Plan: Fundament mit neun Punktfundamenten, dann Rahmen, Wände und Dach. Material: KVH 9 × 9, Lärche, Dachpappe."),
  ]
  static let meetPhase = ChatMessage(role: .assistant, content: "„Angebot Müller GmbH“ ist vorbei. Was davon sind Aufgaben? Hak ab, was stimmt.")

  @MainActor private static func page(_ fake: FakeServices, controller: ChatController? = nil, ui: ChatHistoryUI? = nil,
                                      hover: String? = nil, size: CGSize) -> AnyView {
    MeetingChatSession.shared.reset()
    let model = AppModel(services: fake, preloaded: fake.current)
    return AnyView(ChatView(state: fake.current, controller: controller ?? ChatController(), history: ui ?? ChatHistoryUI(), previewHover: hover).tabyPage()
      .environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true)
      .environment(\.tabyPageWidth, size.width).tabyContentCap(size.height))
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: 680, height: 470)
    return [
      SnapshotSpec("chat-history-1a-collapsed", size: size) {
        page(fakeState(active: "garten", threads: threads(), sidebar: false, messages: gartenLog), size: size)
      },
      SnapshotSpec("chat-history-1b-open", size: size) {
        page(fakeState(active: "garten", threads: threads(urlaub: .answering, meet: .waitingForYou), messages: gartenLog),
             ui: ChatHistoryUI(seenMain: 10), hover: "rech", size: size)
      },
      SnapshotSpec("chat-history-2a-new-chat", size: size) {
        page(fakeState(active: "neu", threads: threads()), size: size)
      },
      SnapshotSpec("chat-history-2b-empty-history", size: size) {
        page(fakeState(active: "neu", threads: [threads()[0]]), size: size)
      },
      SnapshotSpec("chat-history-3a-quick-question", size: size) {
        var t = threads(meet: .waitingForYou); t.insert(thread("apo", "Apotheke Öffnungszeiten", "2026-12-16T14:58", n: 2), at: 1)
        return page(fakeState(active: "apo", threads: t, messages: [
          ChatMessage(role: .user, content: "Wann hat die Apotheke am Markt heute offen?"),
          ChatMessage(role: .assistant, content: "Heute bis 18:30, Samstag bis 13:00.")]), size: size)
      },
      SnapshotSpec("chat-history-3b-meeting-chat", size: size) {
        let fake = fakeState(active: "meet", threads: threads(meet: .waitingForYou), messages: [meetPhase])
        let model = AppModel(services: fake, preloaded: fake.current)
        let own = ActionCandidate(id: "a", text: "Angebot an Müller schicken", owner: "ich", due: "2026-12-18", confidence: .clear,
                                  evidence: "ich schicke bis Freitag …", atSeconds: 761)
        let start = MeetingChatStart(title: "Angebot Müller GmbH", lineCount: 40, minutes: 31, own: [own], others: [], fromCode: false,
                                     hasModel: true, threadId: "meet")
        let rows = MeetingChatLogic.rows(start, settings: fake.current.settings)
        let page = ChatView(state: fake.current, controller: ChatController(), history: ChatHistoryUI()).tabyPage()
          .environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true).environment(\.tabyPageWidth, 680).tabyContentCap(470)
        MeetingChatSession.shared.preview(title: "Angebot Müller GmbH", phase: .asking, start: start, rows: rows,
                                          steps: MeetingChatLogic.startSteps(start, rows: rows), threadId: "meet")
        return AnyView(page)
      },
      SnapshotSpec("chat-history-3c-waiting", size: size) {
        let t = threads(urlaub: .answering, rech: .queued)
        let fake = fakeState(active: "rech", threads: t, messages: [
          ChatMessage(role: .user, content: "Wie hoch war die Rechnung vom Steuerberater?"),
          ChatMessage(role: .assistant, content: "1.240 € brutto, fällig am 20. Dezember.")])
        let c = ChatController(thinking: true, turnThread: "urlaub", waiting: [.init(id: UUID(), thread: "rech", text: "Leg mir dafür eine Aufgabe an")])
        return page(fake, controller: c, size: size)
      },
      SnapshotSpec("chat-history-4a-search", size: size) {
        let hits = [ChatThreadHit(threadId: "garten", title: "Bauplan Gartenhaus", date: "2026-12-16T14:52", snippet: "… Punkt fundament, 9 Pfeiler, frostfrei …", inTitle: false),
                    ChatThreadHit(threadId: "kw", title: "Wochenplan KW 51", date: "2026-12-11T09:00", snippet: "… Termin Firma Fundament bau Mi 10:00 …", inTitle: false),
                    ChatThreadHit(threadId: "main", title: "Hauptchat", date: "2026-12-03T09:00", snippet: "… wie tief muss ein Fundament …", inTitle: false)]
        return page(fakeState(active: "garten", threads: threads(), messages: gartenLog), ui: ChatHistoryUI(query: "fundament", hits: hits), size: size)
      },
      SnapshotSpec("chat-history-4b-no-hits", size: size) {
        page(fakeState(active: "garten", threads: threads(), messages: gartenLog), ui: ChatHistoryUI(query: "carport"), size: size)
      },
      SnapshotSpec("chat-history-5a-menu", size: size) {
        page(fakeState(active: "garten", threads: threads(), messages: gartenLog),
             ui: ChatHistoryUI(menu: .init(id: "garten", anchor: CGPoint(x: 0, y: 190))), hover: "garten", size: size)
      },
      SnapshotSpec("chat-history-5b-rename", size: size) {
        page(fakeState(active: "garten", threads: threads(), messages: gartenLog),
             ui: ChatHistoryUI(renaming: "garten", renameText: "Bauplan Gartenhaus 3×4"), size: size)
      },
      SnapshotSpec("chat-history-5c-main-menu", size: size) {
        page(fakeState(active: "main", threads: threads(), messages: [
          ChatMessage(role: .assistant, content: "Dein Wochenrückblick steht in den Notizen."),
          ChatMessage(role: .user, content: "Unterwegs (Telegram): Milch auf die Liste")]),
             ui: ChatHistoryUI(menu: .init(id: "main", anchor: CGPoint(x: 440, y: 40))), size: size)
      },
      SnapshotSpec("chat-history-6a-delete", size: size) {
        page(fakeState(active: "garten", threads: threads(), messages: gartenLog),
             ui: ChatHistoryUI(delete: .one(threads()[1])), size: CGSize(width: 680, height: 560))
      },
      SnapshotSpec("chat-history-6b-deleted-result", size: size) {
        let report = ChatDeleteReport(messages: 4, backupsExpireAt: "2026-12-23", unmarkedSummaryFiles: 2, vaultProblem: "Seine Zusammenfassung im Obsidian-Ordner bleibt, solange der Notaus gilt (dort wird nichts geschrieben).")
        return page(fakeState(active: "main", threads: Array(threads().filter { $0.id != "garten" }), messages: [
          ChatMessage(role: .assistant, content: "Dein Wochenrückblick steht in den Notizen.")]),
                    ui: ChatHistoryUI(result: ChatDeleteResult(title: "„Bauplan Gartenhaus“ ist gelöscht", lines: ChatHistoryLogic.resultLines(report))),
                    size: CGSize(width: 680, height: 560))
      },
      SnapshotSpec("chat-history-6c-delete-running", size: size) {
        page(fakeState(active: "urlaub", threads: threads(urlaub: .answering), messages: [
          ChatMessage(role: .user, content: "Such mir Flüge nach Lissabon, 12. bis 19. Februar")]),
             ui: ChatHistoryUI(delete: .one(threads(urlaub: .answering)[3])), size: CGSize(width: 680, height: 560))
      },
      SnapshotSpec("chat-history-meeting-replace", size: size) {
        let fake = fakeState(active: "meet", threads: threads(meet: .waitingForYou), messages: [meetPhase])
        let model = AppModel(services: fake, preloaded: fake.current)
        let s = MeetingChatSession.shared
        s.preview(title: "Angebot Müller GmbH", phase: .asking, start: nil, rows: [], steps: [], threadId: "meet")
        s.replaceRequest = .init(meetingId: "m2", title: "Kickoff", now: now, forceAsk: false, openTitle: "Angebot Müller GmbH")
        let v = ChatView(state: fake.current, controller: ChatController(), history: ChatHistoryUI()).tabyPage()
          .environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true).environment(\.tabyPageWidth, 680).tabyContentCap(470)
        return AnyView(v)
      },
      SnapshotSpec("chat-history-8b-halted", size: size) {
        let fake = fakeState(active: "urlaub", threads: threads(urlaub: .stopped), messages: [
          ChatMessage(role: .user, content: "Such mir Flüge nach Lissabon, 12. bis 19. Februar")])
        MeetingChatSession.shared.reset()
        let model = AppModel(services: fake, preloaded: fake.current)
        let c = StopCenter(services: model.services, clock: ChatFixedClock(now))
        c.preview(locked: true, summary: .init(runs: 1, cards: 0, at: now), toast: nil)
        StopCenters.install(c, for: model)
        return AnyView(VStack(spacing: 0) {
          StopBar(center: c)
          ChatView(state: fake.current, controller: ChatController(), history: ChatHistoryUI())
        }.tabyPage().environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true)
          .environment(\.tabyPageWidth, 680).tabyContentCap(470))
      },
      SnapshotSpec("chat-history-8c-no-model", size: size) {
        page(fakeState(active: "neu", threads: threads(), sidebar: true, noModel: true), size: size)
      },
      SnapshotSpec("chat-history-narrow-list", size: CGSize(width: 470, height: 470)) {
        let fake = fakeState(active: "garten", threads: threads(urlaub: .answering), messages: gartenLog)
        let ui = ChatHistoryUI(); ui.narrowListOpen = true
        return page(fake, ui: ui, size: CGSize(width: 470, height: 470))
      },
      SnapshotSpec("chat-history-11a-settings", size: CGSize(width: 680, height: 1100)) {
        settings(days: 30, delete: nil)
      },
      SnapshotSpec("chat-history-11b-settings-off-delete-all", size: CGSize(width: 680, height: 1100)) {
        settings(days: -1, delete: .all(chats: 14, messages: 1212))
      },
    ]
  }

  @MainActor private static func settings(days: Int, delete: ChatDeleteRequest?) -> AnyView {
    MeetingChatSession.shared.reset()
    let fake = fakeState(active: "main", threads: threads())
    fake.current.settings.chatHistoryDays = days
    let ui = ChatHistoryUI.shared
    ui.delete = delete; ui.typedWord = ""
    let model = AppModel(services: fake, preloaded: fake.current)
    let s = fake.current
    return AnyView(SettingsView(settings: s.settings, sources: s.calendarSources, jobs: s.jobs, page: .general).tabyPage()
      .environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true))
  }
}
