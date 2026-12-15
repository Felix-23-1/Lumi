// Prüfungen und Bilder für „Alles anhalten“: Texte, Zustand, gesperrte Eingabe, Rückfrage ohne Sicherungspunkt, Zeile nach dem Lauf.
import SwiftUI
import TabyCore

private final class FixedClock: TabyCore.Clock {
  var at: Date
  init(_ iso: String) { at = LocalTime.parse(iso) ?? Date(timeIntervalSince1970: 0) }
  func now() -> Date { at }
}

enum EmergencyStopChecks {
  private static func must<T>(_ value: T?, _ what: String) throws -> T {
    try expect(value != nil, what)
    return value!
  }
  private static let noCheckpointMessage = "Sicherungspunkt nicht möglich (Projekt zu groß: 4,2 GB, Grenze 2 GB). Trotzdem ohne Sicherungspunkt starten?"

  @MainActor private static func waitSending(_ chat: AgentChatState) async {
    for _ in 0..<200 where chat.sending { try? await Task.sleep(nanoseconds: 10_000_000) }
    try? await Task.sleep(nanoseconds: 30_000_000)
  }

  @MainActor private static func rig(clock: String = "2026-10-11T14:06") -> (stub: StubServices, model: AppModel, center: StopCenter) {
    let stub = StubServices()
    let model = AppModel(services: stub)
    let center = StopCenter(services: stub, clock: FixedClock(clock), refresh: { await model.refresh() })
    StopCenters.install(center, for: model)
    return (stub, model, center)
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Alles anhalten: Zahlen im Toast mit Einzahl/Mehrzahl, nichts gelaufen = ehrlicher Satz") {
        try expectEqual(StopLogic.toast(runs: 2, cards: 1), "2 Läufe und 1 Karte gestoppt")
        try expectEqual(StopLogic.toast(runs: 1, cards: 2), "1 Lauf und 2 Karten gestoppt")
        try expectEqual(StopLogic.toast(runs: 1, cards: 0), "1 Lauf gestoppt")
        try expectEqual(StopLogic.toast(runs: 0, cards: 1), "1 Karte gestoppt")
        try expectEqual(StopLogic.stopped(runs: 0, cards: 0), nil)
        try expectEqual(StopLogic.toast(runs: 0, cards: 0), "Alles angehalten · es lief gerade nichts")
        try expectEqual(StopLogic.barDetail(runs: 2, cards: 1, at: "2026-10-11T14:06"), "2 Läufe und 1 Karte gestoppt · 14:06")
        try expectEqual(StopLogic.barDetail(runs: 0, cards: 0, at: "2026-10-11T14:06"), "Es lief gerade nichts · 14:06")
        try expectEqual(StopLogic.hhmm("2026-10-11T09:05"), "09:05")
        try expectEqual(StopLogic.hhmm("14:06"), "14:06")
      },
      CheckCase("Alles anhalten: gesperrt = Eingabe gesperrt, Code LOCKED wird am Code erkannt") {
        try expect(StopLogic.inputLocked(stopped: true), "angehalten sperrt")
        try expect(!StopLogic.inputLocked(stopped: false), "ruhig sperrt nicht")
        try expect(StopLogic.isLocked(code: "LOCKED") && !StopLogic.isLocked(code: "INVALID"), "nur der Code zählt")
        let chat = AgentChatState()
        chat.draft = "Bau die Seite um"
        try expect(AgentSend.canSend(nil, chat: chat), "ruhig: senden geht")
        try expect(!AgentSend.canSend(nil, chat: chat, locked: true), "gesperrt: senden geht nicht")
        chat.checkpointQuestion = .init(prompt: "x", folder: "/a", continuing: nil, reason: "r")
        try expect(!AgentSend.canSend(nil, chat: chat), "offene Rückfrage: erst entscheiden")
      },
      CheckCase("Alles anhalten: Klick stoppt sofort ohne Rückfrage, Toast mit Zahlen, Leiste mit Uhrzeit; Freigeben räumt auf") {
        let (stub, _, center) = rig()
        stub.stopCounts = (2, 1)
        center.toastSeconds = 30
        try expect(!center.locked, "vorher ruhig")
        await center.press()
        try expectEqual(stub.stopCalls, 1)
        try expect(center.locked, "gesperrt")
        try expectEqual(center.toast, "2 Läufe und 1 Karte gestoppt")
        try expectEqual(center.summary, StopCenter.Summary(runs: 2, cards: 1, at: "2026-10-11T14:06"))
        await center.press()
        try expectEqual(stub.stopCalls, 1, "zweiter Klick im Angehalten-Zustand stoppt nicht noch einmal")
        await center.release()
        try expectEqual(stub.releaseCalls, 1)
        try expect(!center.locked && center.summary == nil && center.toast == nil, "frei, Leiste und Toast weg")
      },
      CheckCase("Alles anhalten: der Toast verschwindet nach der Anzeigedauer, die Sperre bleibt") {
        let (stub, _, center) = rig()
        stub.stopCounts = (1, 0)
        center.toastSeconds = 0.05
        await center.press()
        try expectEqual(center.toast, "1 Lauf gestoppt")
        for _ in 0..<100 where center.toast != nil { try await Task.sleep(nanoseconds: 20_000_000) }
        try expect(center.toast == nil, "Toast weg")
        try expect(center.locked, "Sperre bleibt bis zur Freigabe")
      },
      CheckCase("Alles anhalten: Sperre von anderer Stelle erscheint, Freigabe von anderer Stelle räumt auf") {
        let (stub, model, center) = rig()
        center.follow(model)
        stub.stopped = true
        await model.refresh()
        try expect(center.locked, "folgt dem Kern")
        try expect(center.summary == nil, "ohne eigene Zahlen keine erfundenen")
        stub.stopped = false
        stub.inner.emit(.stateChanged)  // der Kern meldet die Freigabe als Ereignis; der App-Zustand bleibt dabei oft gleich
        try expect(!center.locked, "Freigabe folgt")
      },
      CheckCase("Chat: gesperrt sendet nichts und sagt es in einem Satz, der Text bleibt") {
        let (stub, model, _) = rig()
        stub.stopped = true
        let chat = ChatController()
        chat.input = "Was steht heute an?"
        // Zentrum des Modells wurde vor der Sperre gebaut: Sperre per Folgen übernehmen.
        model.stop.sync()
        chat.send(model)
        try expectEqual(chat.error, StopLogic.lockedMessage)
        try expectEqual(chat.input, "Was steht heute an?", "Text bleibt stehen")
        try expect(!chat.thinking, "kein hängender Zug")
      },
      CheckCase("Agent-Start: gesperrt = Meldung statt Hängen (Code LOCKED), Text bleibt") {
        let (stub, model, _) = rig()
        stub.stopped = true
        let chat = AgentChatState()
        chat.draft = "Räum die README auf"
        AgentSend.send(nil, folder: "/Users/ich/Lumi/web", chat: chat, model: model)
        await waitSending(chat)
        try expectEqual(stub.startCalls, 1)
        try expect(chat.error?.contains("angehalten") == true, "Meldung: \(chat.error ?? "nil")")
        try expectEqual(chat.draft, "Räum die README auf")
        try expect(chat.checkpointQuestion == nil, "keine Sicherungspunkt-Frage")
      },
      CheckCase("Sicherungspunkt: NO_CHECKPOINT fragt, „Nicht starten“ startet nichts und gibt den Text zurück") {
        let (stub, model, _) = rig()
        stub.startResults = [.failure(code: "NO_CHECKPOINT", error: noCheckpointMessage)]
        let chat = AgentChatState()
        chat.draft = "Bau die Preisseite um"
        AgentSend.send(nil, folder: "/Users/ich/Lumi/web", chat: chat, model: model)
        await waitSending(chat)
        let q = try must(chat.checkpointQuestion, "Rückfrage da")
        try expectEqual(q.reason, "Sicherungspunkt nicht möglich (Projekt zu groß: 4,2 GB, Grenze 2 GB)")
        try expect(chat.error == nil, "kein roter Fehler")
        try expectEqual(chat.draft, "", "der Auftrag liegt in der Rückfrage")
        AgentSend.cancelCheckpoint(q, chat: chat)
        try expect(chat.checkpointQuestion == nil, "Frage weg")
        try expectEqual(chat.draft, "Bau die Preisseite um")
        try expectEqual(stub.startCalls, 1, "nichts weiter gestartet")
      },
      CheckCase("Sicherungspunkt: „Trotzdem starten“ startet denselben Auftrag und wählt den Lauf") {
        let (stub, model, _) = rig()
        let run = AgentRun(id: "r1", prompt: "Bau die Preisseite um", directory: "/Users/ich/Lumi/web", startedAt: "2026-10-11T14:02")
        stub.startResults = [.failure(code: "NO_CHECKPOINT", error: noCheckpointMessage), .ok(run)]
        let chat = AgentChatState()
        chat.draft = "Bau die Preisseite um"
        AgentSend.send(nil, folder: "/Users/ich/Lumi/web", chat: chat, model: model)
        await waitSending(chat)
        let q = try must(chat.checkpointQuestion, "Rückfrage da")
        AgentSend.startAnyway(q, chat: chat, model: model)
        await waitSending(chat)
        try expectEqual(stub.startCalls, 2)
        try expect(chat.checkpointQuestion == nil, "Frage weg")
        try expectEqual(chat.selectedRunId, "r1")
      },
      CheckCase("Sicherungspunkt: Rückfrage-Text ohne die angehängte Frage des Kerns") {
        try expectEqual(StopLogic.checkpointReason(noCheckpointMessage), "Sicherungspunkt nicht möglich (Projekt zu groß: 4,2 GB, Grenze 2 GB)")
        try expectEqual(StopLogic.checkpointReason(""), "Sicherungspunkt nicht möglich")
      },
      CheckCase("Zeile nach dem Lauf: Uhrzeit aus checkpointAt, nil = kein Sicherungspunkt, laufend/leer keine Zeile") {
        var run = AgentRun(id: "r", prompt: "p", directory: "/d", startedAt: "2026-10-11T14:01", status: .done,
                           changedFiles: ["README.md", "docs/install.md", "scripts/old-install.sh"], checkpointAt: "2026-10-11T14:02")
        try expectEqual(StopLogic.changeLine(run)?.text, "Sicherungspunkt von 14:02 · 3 Dateien geändert")
        try expectEqual(StopLogic.changeLine(run)?.time, "14:02")
        run.changedFiles = ["README.md"]
        try expectEqual(StopLogic.changeLine(run)?.text, "Sicherungspunkt von 14:02 · 1 Datei geändert")
        run.checkpointAt = nil
        let none = try must(StopLogic.changeLine(run), "Zeile")
        try expectEqual(none.text, "Kein Sicherungspunkt · 1 Datei geändert")
        try expect(!none.hasCheckpoint, "kein Punkt")
        run.messages = [AgentMessage(id: 1, kind: .error, text: "Kein Sicherungspunkt: Projekt zu groß")]
        try expectEqual(StopLogic.missingReason(run), "Projekt zu groß")
        run.changedFiles = []
        try expect(StopLogic.changeLine(run) == nil, "ohne Änderungen keine Zeile")
        run.changedFiles = ["a"]; run.status = .running
        try expect(StopLogic.changeLine(run) == nil, "laufend keine Zeile")
      },
      CheckCase("Sicherungspunkt: Start und Fortsetzen verlangen ihn, „Trotzdem starten“ nicht") {
        let (stub, model, _) = rig()
        let done = AgentRun(id: "r1", prompt: "x", directory: "/Users/ich/Lumi/web", startedAt: "2026-10-11T14:02", status: .done, sessionId: "s")
        let chat = AgentChatState()
        chat.draft = "Neue Aufgabe"
        AgentSend.send(nil, folder: "/Users/ich/Lumi/web", chat: chat, model: model)
        await waitSending(chat)
        try expectEqual(stub.startRequire, [true])
        stub.continueResults = [.failure(code: "NO_CHECKPOINT", error: noCheckpointMessage), .ok(done)]
        chat.draft = "Und weiter"
        AgentSend.send(done, folder: "", chat: chat, model: model)
        await waitSending(chat)
        try expectEqual(stub.continueCalls.map(\.require), [true])
        let q = try must(chat.checkpointQuestion, "Rückfrage bei Fortsetzen")
        try expectEqual(q.continuing, "r1")
        AgentSend.startAnyway(q, chat: chat, model: model)
        await waitSending(chat)
        try expectEqual(stub.continueCalls.map(\.require), [true, false])
        try expectEqual(stub.continueCalls.last?.prompt, "Und weiter", "der Auftrag bleibt erhalten")
      },
      CheckCase("Zurücksetzen: Texte, ganz und je Datei ohne Rückfrage, Ergebnis mit Dateizahl, Fehler des Kerns, Toast mit Rückgängig") {
        try expectEqual(StopLogic.restored(count: 3, file: nil, time: "14:02"), "3 Dateien auf 14:02 zurückgesetzt")
        try expectEqual(StopLogic.restored(count: 1, file: "README.md", time: "14:02"), "README.md zurückgesetzt")
        try expectEqual(StopLogic.restored(count: 1, file: nil, time: "14:02"), "1 Datei auf 14:02 zurückgesetzt")
        try expect(StopLogic.notInCheckpoint.contains(".gitignore") && StopLogic.notInCheckpoint.contains("leere Ordner"), "ehrlicher Hinweis")
        let (stub, model, _) = rig()
        let run = AgentRun(id: "r1", prompt: "x", directory: "/d", startedAt: "2026-10-11T14:01", status: .done,
                           changedFiles: ["a", "b", "c"], checkpointAt: "2026-10-11T14:02")
        let chat = AgentChatState()
        stub.restoreResult = .ok(3)
        AgentSend.restore(run, files: nil, chat: chat, model: model)
        for _ in 0..<200 where chat.restoring { try await Task.sleep(nanoseconds: 10_000_000) }
        try expectEqual(chat.restoreNotice["r1"], "3 Dateien auf 14:02 zurückgesetzt")
        try expectEqual(model.stop.toast, "3 Dateien auf 14:02 zurückgesetzt")
        try expect(stub.restoreCalls.first?.files == nil, "ganz = files nil")
        guard case .action(let title, let undo) = model.stop.toastLink else { try expect(false, "Toast ohne Rückgängig"); return }
        try expectEqual(title, "Rückgängig")
        try expect(chat.undoable.contains("r1"), "rücknehmbar")
        stub.undoResult = .ok(3)
        undo()
        for _ in 0..<200 where chat.restoring { try await Task.sleep(nanoseconds: 10_000_000) }
        try expectEqual(stub.undoCalls, ["r1"])
        try expectEqual(chat.restoreNotice["r1"], "3 Dateien wiederhergestellt")
        try expectEqual(model.stop.toast, "3 Dateien wiederhergestellt")
        try expect(!chat.undoable.contains("r1"), "nur einmal rücknehmbar")
        stub.undoResult = .failure(code: "NOT_FOUND", error: "Es gibt nichts, was sich zurücknehmen lässt.")
        AgentSend.undoRestore(run, chat: chat, model: model)
        for _ in 0..<200 where chat.restoring { try await Task.sleep(nanoseconds: 10_000_000) }
        try expectEqual(chat.restoreError["r1"], "Es gibt nichts, was sich zurücknehmen lässt.")
        try expect(chat.restoreNotice["r1"] == nil, "Erfolgsmeldung weg")
        stub.restoreResult = .ok(3)
        stub.restoreResult = .ok(1)
        AgentSend.restore(run, files: ["a"], chat: chat, model: model)
        for _ in 0..<200 where chat.restoring { try await Task.sleep(nanoseconds: 10_000_000) }
        try expectEqual(chat.restoreNotice["r1"], "a zurückgesetzt")
        try expectEqual(stub.restoreCalls.last?.files ?? [], ["a"])
        stub.restoreResult = .failure(code: "BUSY", error: "Der Agent arbeitet noch.")
        AgentSend.restore(run, files: nil, chat: chat, model: model)
        for _ in 0..<200 where chat.restoring { try await Task.sleep(nanoseconds: 10_000_000) }
        try expectEqual(chat.restoreError["r1"], "Der Agent arbeitet noch.")
        try expect(chat.restoreNotice["r1"] == nil, "alte Erfolgsmeldung weg")
      },
      CheckCase("Fortsetzen: nur gestoppt mit Sitzung, fester Satz, mit Pflicht-Sicherungspunkt, gesperrt nichts") {
        let a = AgentRun(id: "a", prompt: "p", directory: "/d", startedAt: "2026-10-11T14:01", status: .stopped, sessionId: "s-a")
        var b = a; b.id = "b"; b.sessionId = nil
        var c = a; c.id = "c"; c.status = .done
        try expect(StopLogic.canResume(a) && !StopLogic.canResume(b) && !StopLogic.canResume(c), "nur gestoppt mit Sitzung")
        let (stub, model, _) = rig()
        let chat = AgentChatState()
        stub.stopped = true
        model.stop.sync()
        AgentSend.resume(a, chat: chat, model: model)
        try expect(stub.continueCalls.isEmpty, "gesperrt ruft nichts auf")
        stub.stopped = false
        model.stop.sync()
        AgentSend.resume(b, chat: chat, model: model)
        try expect(stub.continueCalls.isEmpty, "ohne Sitzung ruft nichts auf")
        AgentSend.resume(a, chat: chat, model: model)
        await waitSending(chat)
        try expectEqual(stub.continueCalls.count, 1)
        try expectEqual(stub.continueCalls.first?.prompt, "Bitte mach dort weiter, wo du aufgehört hast.")
        try expectEqual(stub.continueCalls.first?.require, true)
      },
      CheckCase("Alle fortsetzen: Rückfrage ohne Sicherungspunkt, Rest zählt ehrlich, Freigabe-Toast bietet es an") {
        let (stub, model, center) = rig()
        center.follow(model)
        let a = AgentRun(id: "a", prompt: "p", directory: "/d", startedAt: "2026-10-11T14:01", status: .stopped, sessionId: "s-a")
        var b = a; b.id = "b"; b.sessionId = "s-b"
        var c = a; c.id = "c"; c.sessionId = "s-c"
        stub.inner.current.agentRuns = [a, b, c]
        await model.refresh()
        stub.continueResults = [.failure(code: "NO_CHECKPOINT", error: noCheckpointMessage), .failure(code: "OTHER", error: "Claude Code fehlt."), .ok(c)]
        let chat = AgentChatState()
        AgentSend.resumeAll(chat: chat, model: model)
        await waitSending(chat)
        try expectEqual(stub.continueCalls.map(\.id), ["a", "b", "c"])
        try expectEqual(chat.checkpointQuestion?.continuing, "a")
        try expectEqual(chat.error, "1 von 3 Läufen ließen sich nicht fortsetzen: Claude Code fehlt.")
        try expectEqual(StopLogic.resumeFailure(failed: 1, total: 1, message: nil), "Der Lauf ließ sich nicht fortsetzen.")
        stub.stopped = true
        center.sync()
        stub.stopped = false
        await center.release()
        try expectEqual(center.toast, "Freigegeben · Lumi arbeitet wieder")
        if case .action(let title, _) = center.toastLink { try expectEqual(title, "Alle fortsetzen") } else { try expect(false, "Toast ohne Alle fortsetzen") }
      },
    ]
  }

  // MARK: Bilder

  private static let doneRun = AgentRun(
    id: "d1", prompt: "Räum die README auf und lösch das alte Installationsskript.", directory: "/Users/ich/Lumi/website",
    startedAt: "2026-10-11T14:02", status: .done, result: "Fertig. Die Installation steht jetzt in docs/install.md.",
    messages: [AgentMessage(id: 1, kind: .user, text: "Räum die README auf und lösch das alte Installationsskript."),
               AgentMessage(id: 2, kind: .result, text: "Fertig. Die Installation steht jetzt in docs/install.md, die README verweist darauf, das alte Skript ist weg.")],
    sessionId: "s-1", changedFiles: ["README.md", "docs/install.md", "scripts/old-install.sh"], checkpointAt: "2026-10-11T14:02")

  private static var noPointRun: AgentRun {
    var r = doneRun
    r.id = "d2"
    r.messages.insert(AgentMessage(id: 3, kind: .error, text: "Kein Sicherungspunkt: Projekt zu groß (4,2 GB, Grenze 2 GB)"), at: 1)
    r.changedFiles = ["pages/preise.tsx", "components/Tabelle.tsx"]
    r.checkpointAt = nil
    return r
  }

  private static var stoppedRun: AgentRun {
    var r = doneRun
    r.id = "s1"; r.status = .stopped; r.changedFiles = []; r.result = nil
    r.messages = [AgentMessage(id: 1, kind: .user, text: "Räum die README auf und lösch das alte Installationsskript.")]
    return r
  }

  @MainActor private static func center(_ model: AppModel, locked: Bool, hover: Bool = false, toast: String? = nil,
                                        runs: Int = 2, cards: Int = 1) -> StopCenter {
    let c = StopCenter(services: model.services, clock: FixedClock("2026-10-11T14:06"))
    c.preview(locked: locked, summary: locked ? .init(runs: runs, cards: cards, at: "2026-10-11T14:06") : nil, toast: toast)
    StopCenters.install(c, for: model)
    return c
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let now = "2026-10-11T14:06"
    let chatRuns = [AgentChatPreview.live]
    return [
      SnapshotSpec("view-stop-buttons", size: CGSize(width: 620, height: 230)) {
        let model = AppModel(services: FakeServices())
        let calm = center(model, locked: false)
        let on = center(model, locked: true)
        return AnyView(VStack(alignment: .leading, spacing: 14) {
          HStack(spacing: 18) {
            Text("Ruhe").foregroundStyle(Theme.tertiary).frame(width: 90, alignment: .leading)
            StopButton(center: calm, hotkey: true)
            StopButton(center: calm, hotkey: true, previewHover: true)
            StopButton(center: on, hotkey: true)
          }
          HStack(spacing: 18) {
            Text("Seitenleiste").foregroundStyle(Theme.tertiary).frame(width: 90, alignment: .leading)
            StopSideItem(center: calm, expanded: false).frame(width: 60)
            StopSideItem(center: calm, expanded: true).frame(width: 180)
            StopSideItem(center: on, expanded: true).frame(width: 180)
          }
          VStack(alignment: .leading, spacing: 8) {
            StopBar(center: on).frame(width: 560)
            StopToast(text: "2 Läufe und 1 Karte gestoppt") {}
          }
        }.font(.system(size: 12)).padding(20).tabyPage())
      },
      ShellSnapshots.islandAt("stop-chat-calm", now: now) { s, _ in
        _ = center(s.model, locked: false)
        s.open(tab: .chat)
      },
      ShellSnapshots.islandAt("stop-chat-locked", now: now) { s, _ in
        _ = center(s.model, locked: true, toast: "2 Läufe und 1 Karte gestoppt")
        s.open(tab: .chat)
      },
      ShellSnapshots.islandAt("stop-agents-calm", now: now) { s, _ in
        _ = center(s.model, locked: false)
        s.previewState?.agentRuns = chatRuns
        s.previewContent = AnyView(AgentsView(installed: true, runs: chatRuns, chat: AgentChatPreview.liveChat()).tabyPage())
        s.open(tab: .agents)
      },
      ShellSnapshots.islandAt("stop-agents-locked", now: now) { s, _ in
        _ = center(s.model, locked: true)
        s.previewState?.agentRuns = chatRuns
        s.previewContent = AnyView(AgentsView(installed: true, runs: chatRuns, chat: AgentChatPreview.liveChat()).tabyPage())
        s.open(tab: .agents)
      },
      ShellSnapshots.islandAt("stop-agents-nothing-ran", now: now) { s, _ in
        _ = center(s.model, locked: true, runs: 0, cards: 0)
        s.open(tab: .today)
      },
      ShellSnapshots.islandAt("stop-agent-checkpoint-question", now: now) { s, _ in
        _ = center(s.model, locked: false)
        let chat = AgentChatState()
        chat.draft = ""
        chat.checkpointQuestion = .init(prompt: "Bau die Preisseite auf die neue Tabelle um.", folder: "/Users/ich/Lumi/website", continuing: nil,
                                        reason: "Sicherungspunkt nicht möglich (Projekt zu groß: 4,2 GB, Grenze 2 GB)")
        s.previewState?.agentRuns = [doneRun]
        s.previewContent = AnyView(AgentsView(installed: true, runs: [doneRun], chat: chat).tabyPage())
        s.open(tab: .agents)
      },
      ShellSnapshots.islandAt("stop-agent-changes-closed", now: now) { s, _ in
        _ = center(s.model, locked: false)
        let chat = AgentChatState()
        chat.select("d1")
        s.previewState?.agentRuns = [doneRun]
        s.previewContent = AnyView(AgentsView(installed: true, runs: [doneRun], chat: chat).tabyPage())
        s.open(tab: .agents)
      },
      ShellSnapshots.islandAt("stop-agent-changes-open", now: now) { s, _ in
        _ = center(s.model, locked: false)
        let chat = AgentChatState()
        chat.select("d1")
        chat.expanded.insert(AgentChatState.stepKey("d1", -1))
        s.previewState?.agentRuns = [doneRun]
        s.previewContent = AnyView(AgentsView(installed: true, runs: [doneRun], chat: chat).tabyPage())
        s.open(tab: .agents)
      },
      ShellSnapshots.islandAt("stop-agent-restore-confirm-done", now: now) { s, _ in
        _ = center(s.model, locked: false)
        let chat = AgentChatState()
        chat.select("d1")
        chat.expanded.insert(AgentChatState.stepKey("d1", -1))
        chat.restoreNotice["d1"] = "3 Dateien auf 14:02 zurückgesetzt"
        chat.undoable.insert("d1")
        s.previewState?.agentRuns = [doneRun]
        s.previewContent = AnyView(AgentsView(installed: true, runs: [doneRun], chat: chat).tabyPage())
        s.open(tab: .agents)
      },
      ShellSnapshots.islandAt("stop-agent-resume-locked", now: now) { s, _ in
        _ = center(s.model, locked: true)
        let chat = AgentChatState()
        chat.select("s1")
        s.previewState?.agentRuns = [stoppedRun]
        s.previewContent = AnyView(AgentsView(installed: true, runs: [stoppedRun], chat: chat).tabyPage())
        s.open(tab: .agents)
      },
      ShellSnapshots.islandAt("stop-agent-resume-free", now: now) { s, _ in
        _ = center(s.model, locked: false)
        let chat = AgentChatState()
        chat.select("s1")
        s.previewState?.agentRuns = [stoppedRun]
        s.previewContent = AnyView(AgentsView(installed: true, runs: [stoppedRun], chat: chat).tabyPage())
        s.open(tab: .agents)
      },
      ShellSnapshots.islandAt("stop-agent-no-checkpoint", now: now) { s, _ in
        _ = center(s.model, locked: false)
        let chat = AgentChatState()
        chat.select("d2")
        s.previewState?.agentRuns = [noPointRun]
        s.previewContent = AnyView(AgentsView(installed: true, runs: [noPointRun], chat: chat).tabyPage())
        s.open(tab: .agents)
      },
    ]
  }
}
