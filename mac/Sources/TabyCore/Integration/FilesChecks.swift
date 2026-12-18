// Prüfungen für das Paket Dateien: Abfrage, Ausschlüsse, Zuordnung mit Attrappe
// (kein echtes mdfind) und das Datenschutz-Gate (Cloud-Modell sieht keine Dateien).
import Foundation

@MainActor
enum FilesChecks {
  final class ArgsBox: @unchecked Sendable {
    var calls: [(String, [String])] = []
  }

  /// Leerer Startordner in einem temporären Verzeichnis.
  static func makeHome() throws -> URL {
    let home = CheckTemp.root
      .appendingPathComponent("taby-files-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    return home
  }

  /// Legt eine Datei mit festem Änderungsdatum an; liefert ihren Pfad.
  static func put(_ rel: String, in home: URL, modified: String) throws -> String {
    let url = home.appendingPathComponent(rel)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("x".utf8).write(to: url)
    let date = try expectNotNil(LocalTime.parse(modified), "Datum")
    try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    return url.path
  }

  static func rig(apple: Bool, model: String) async throws -> CoreServices {
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T08:00"),
                                    keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
    opts.appleIntelligence = apple
    let svc = try CoreServices(options: opts)
    _ = await svc.updateSettings(SettingsPatch(llmModel: model), apiKey: nil)
    return svc
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Geteilte Ansicht: Voreinstellung an mit Notizen/Mail/Kalender + Aufgaben, Schalter und Paare werden gespeichert") {
        let svc = try await rig(apple: false, model: "openai/gpt-5")
        try expectEqual(svc.settings.autoSplit, true)
        try expectEqual(svc.settings.tabPairs, ["notes+tasks", "mail+tasks", "calendar+tasks"])
        _ = await svc.updateSettings(SettingsPatch(autoSplit: false, tabPairs: ["chat+tasks"]), apiKey: nil)
        try expectEqual(svc.settings.autoSplit, false)
        try expectEqual(svc.settings.tabPairs, ["chat+tasks"])
      },
      CheckCase("Sprachgespräch: Gesprächsstil nur solange es läuft; eigener Text ersetzt den Standard; wird gespeichert") {
        let svc = try await rig(apple: false, model: "openai/gpt-5")
        try expectEqual(svc.voiceStyleNote(svc.settings), "", "ohne Sprachgespräch kein Zusatz")
        await svc.setVoiceChat(true)
        try expectEqual(svc.voiceStyleNote(svc.settings), SystemPrompt.defaultVoiceStyle, "Standard")
        try expect(SystemPrompt.defaultVoiceStyle.contains("Rückfrage"), "der Standard fragt bei Unklarheit nach")
        _ = await svc.updateSettings(SettingsPatch(voicePrompt: "  Sprich wie ein Kapitän.  "), apiKey: nil)
        try expectEqual(svc.settings.voicePrompt, "  Sprich wie ein Kapitän.  ", "gespeichert")
        try expectEqual(svc.voiceStyleNote(svc.settings), "Sprich wie ein Kapitän.", "eigener Text, getrimmt")
        _ = await svc.updateSettings(SettingsPatch(voicePrompt: "   "), apiKey: nil)
        try expectEqual(svc.voiceStyleNote(svc.settings), SystemPrompt.defaultVoiceStyle, "nur Leerzeichen = Standard")
        await svc.setVoiceChat(false)
        try expectEqual(svc.voiceStyleNote(svc.settings), "", "nach dem Gespräch wieder weg")
      },
      CheckCase("Zeilen im Chat: Hinweis „nicht noch einmal auflisten“ nur im Text-Chat, nicht im Sprachgespräch") {
        let svc = try await rig(apple: false, model: "openai/gpt-5")
        try expectEqual(svc.listRowsNote(), SystemPrompt.listRowsNote, "Text-Chat")
        try expect(SystemPrompt.listRowsNote.contains("list_events") && SystemPrompt.listRowsNote.contains("list_tasks") && SystemPrompt.listRowsNote.contains("[gekürzt"))
        await svc.setVoiceChat(true)
        try expectEqual(svc.listRowsNote(), "", "Sprachgespräch ohne Zeilen")
        await svc.setVoiceChat(false)
        try expectEqual(svc.listRowsNote(), SystemPrompt.listRowsNote)
      },
      CheckCase("Laufwerke: nur nicht lokale Volumes sind Netzlaufwerke, der Startvolume nie") {
        let volumes = [NetworkDrives.Volume(name: "Macintosh HD", path: "/", isLocal: true),
                       NetworkDrives.Volume(name: "Extern", path: "/Volumes/Extern", isLocal: true),
                       NetworkDrives.Volume(name: "Büro-NAS", path: "/Volumes/Büro-NAS", isLocal: false),
                       NetworkDrives.Volume(name: "Seltsam", path: "/", isLocal: false)]
        try expectEqual(NetworkDrives.drives(volumes), [NetworkDrive(name: "Büro-NAS", path: "/Volumes/Büro-NAS")])
      },
      CheckCase("Laufwerke: Pfadgrenze – .. und Verknüpfungen aus dem Laufwerk heraus zählen nicht, Nachbarn mit gleichem Anfang auch nicht") {
        let base = try makeHome()
        let share = base.appendingPathComponent("nas"), other = base.appendingPathComponent("nas-privat"), secret = base.appendingPathComponent("geheim")
        for d in [share, other, secret] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        try FileManager.default.createSymbolicLink(at: share.appendingPathComponent("raus"), withDestinationURL: secret)
        let drives = [NetworkDrive(name: "NAS", path: share.path)]
        try expect(NetworkDrives.isInside(share.path, drives: drives), "Wurzel")
        try expect(NetworkDrives.isInside(share.appendingPathComponent("a/b").path, drives: drives), "darunter")
        try expect(!NetworkDrives.isInside(share.path + "/../geheim", drives: drives), "..")
        try expect(!NetworkDrives.isInside(share.appendingPathComponent("raus").path, drives: drives), "Verknüpfung nach draußen")
        try expect(!NetworkDrives.isInside(other.path, drives: drives), "Nachbar nas-privat")
        try expect(!NetworkDrives.isInside("/etc", drives: drives), "fremder Pfad")
        try expect(!NetworkDrives.isInside(share.path, drives: []), "ohne Laufwerke nichts")
      },
      CheckCase("Laufwerke: Ordner zuerst, dann nach Name; versteckte Einträge und Programme fehlen; Suche braucht jedes Wort") {
        let home = try makeHome()
        _ = try put("b.txt", in: home, modified: "2026-10-10T10:00")
        _ = try put("Projekte/Angebot Kunde A.pdf", in: home, modified: "2026-10-11T10:00")
        _ = try put("Projekte/Rechnung.pdf", in: home, modified: "2026-10-11T10:00")
        _ = try put(".versteckt", in: home, modified: "2026-10-10T10:00")
        _ = try put("Tool.app/x", in: home, modified: "2026-10-10T10:00")
        _ = try put("a.txt", in: home, modified: "2026-10-10T10:00")
        let list = NetworkDrives.list(home.path)
        try expectEqual(list.map(\.name), ["Projekte", "a.txt", "b.txt"])
        try expectEqual(list.first?.isFolder, true)
        try expectEqual(list.last?.modifiedAt, "2026-10-10T10:00")
        try expectEqual(NetworkDrives.search(home.path, query: "angebot kunde").map(\.name), ["Angebot Kunde A.pdf"])
        try expectEqual(NetworkDrives.search(home.path, query: "angebot zzz").count, 0)
        try expectEqual(NetworkDrives.search(home.path, query: "  ").count, 0)
      },
      CheckCase("Laufwerke: Suche bricht bei zu vielen Treffern und bei abgelaufener Zeit ab") {
        let home = try makeHome()
        for i in 0..<(NetworkDrives.maxHits + 10) { _ = try put("bericht-\(i).txt", in: home, modified: "2026-10-10T10:00") }
        try expectEqual(NetworkDrives.search(home.path, query: "bericht").count, NetworkDrives.maxHits)
        // Erster Aufruf setzt die Frist, jeder weitere liegt eine Stunde danach: sie ist sofort abgelaufen.
        final class Jump: @unchecked Sendable { var calls = 0 }
        let jump = Jump()
        let start = Date()
        let clock: @Sendable () -> Date = { jump.calls += 1; return jump.calls == 1 ? start : start.addingTimeInterval(3600) }
        try expectEqual(NetworkDrives.search(home.path, query: "bericht", now: clock).count, 0, "Frist schon vorbei: nichts")
      },
      CheckCase("Laufwerke: der Dienst liest und sucht nur in verbundenen Netzlaufwerken") {
        let share = try makeHome(), local = try makeHome()
        _ = try put("Protokoll.txt", in: share, modified: "2026-10-10T10:00")
        _ = try put("Privat.txt", in: local, modified: "2026-10-10T10:00")
        var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T08:00"),
                                        keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
        opts.appleIntelligence = false
        let path = share.path
        opts.mountedVolumes = { [NetworkDrives.Volume(name: "NAS", path: path, isLocal: false)] }
        let svc = try CoreServices(options: opts)
        let drives = await svc.networkDrives()
        let listed = await svc.listDriveFolder(share.path)
        let found = await svc.searchDrive(share.path, query: "protokoll")
        let deniedList = await svc.listDriveFolder(local.path)
        let deniedSearch = await svc.searchDrive(local.path, query: "privat")
        try expectEqual(drives.map(\.path), [share.path])
        try expectEqual(listed.map(\.name), ["Protokoll.txt"])
        try expectEqual(found.count, 1)
        try expectEqual(deniedList.count, 0, "lokaler Ordner: verweigert")
        try expectEqual(deniedSearch.count, 0, "lokale Suche: verweigert")
      },
      CheckCase("Dateien: Abfrage setzt jedes Wort in Anführung und escaped Sonderzeichen") {
        try expectEqual(FileSearch.query(for: "Angebot"),
                        "(kMDItemDisplayName == \"*Angebot*\"cd || kMDItemTextContent == \"*Angebot*\"cd)")
        try expect(FileSearch.query(for: "   ") == nil, "leer ergibt keine Abfrage")
        try expect(FileSearch.query(for: "a b")?.contains(" && ") == true, "Wörter werden UND-verknüpft")
        try expect(FileSearch.query(for: "x\"y")?.contains("*x\\\"y*") == true, "Anführungszeichen escaped")
        try expect(FileSearch.query(for: "a*")?.contains("*a\\**") == true, "Stern escaped")
        try expect(FileSearch.query(for: "a\\b")?.contains("*a\\\\b*") == true, "Backslash escaped")
      },
      CheckCase("Dateien: Ausschluss ~/Library, versteckte Ordner und .app; fremde Pfade fallen weg") {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let good = try put("Dokumente/Angebot.pdf", in: home, modified: "2026-10-14T16:20")
        let lib = try put("Library/Angebot.txt", in: home, modified: "2026-10-15T09:00")
        let hidden = try put(".versteckt/Angebot.txt", in: home, modified: "2026-10-15T09:00")
        let app = try put("Tool.app/Contents/Angebot.txt", in: home, modified: "2026-10-15T09:00")
        let dot = try put(".Angebot-Kopie.txt", in: home, modified: "2026-10-15T09:00")
        let lines = [good, lib, hidden, app, dot, "/etc/hosts"].joined(separator: "\n")
        let stub: FileSearch.Runner = { _, _ in ProcessOutput(status: 0, stdout: lines) }
        let hits = FileSearch.find("Angebot", home: home.path, run: stub)
        try expectEqual(hits.map(\.name), ["Angebot.pdf"], "nur der normale Treffer bleibt")
        try expectEqual(hits.first?.modifiedAt, "2026-10-14T16:20", "Datum als lokale Zeit")
      },
      CheckCase("Dateien: neueste zuerst, höchstens 20 Treffer") {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        var paths: [String] = []
        for i in 0..<25 {
          paths.append(try put("f\(i).txt", in: home, modified: "2026-10-01T08:\(String(format: "%02d", i))"))
        }
        let stub: FileSearch.Runner = { _, _ in ProcessOutput(status: 0, stdout: paths.joined(separator: "\n")) }
        let hits = FileSearch.find("f", home: home.path, run: stub)
        try expectEqual(hits.count, 20, "Obergrenze 20")
        try expectEqual(hits.first?.name, "f24.txt", "neueste zuerst")
        try expectEqual(hits.last?.name, "f5.txt", "älteste der 20 zuletzt")
      },
      CheckCase("Dateien: mdfind nur mit Argumentliste, Startordner ist der Benutzerordner") {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let box = ArgsBox()
        let stub: FileSearch.Runner = { exe, args in
          box.calls.append((exe, args))
          return ProcessOutput(status: 0)
        }
        _ = FileSearch.find("a\"; rm -rf ~", home: home.path, run: stub)
        let call = try expectNotNil(box.calls.first, "mdfind gestartet")
        try expectEqual(call.0, "/usr/bin/mdfind")
        try expectEqual(call.1.count, 3, "drei Argumente, kein Shell-Text")
        try expectEqual(call.1[0], "-onlyin")
        try expectEqual(call.1[1], home.path)
        try expect(call.1[2].contains("kMDItemDisplayName"), "Abfrage als ein Argument")
      },
      CheckCase("Dateien: Fehler oder Zeitüberschreitung ergeben keine Treffer") {
        let failing: FileSearch.Runner = { _, _ in throw CocoaError(.fileReadUnknown) }
        try expect(FileSearch.find("x", home: "/tmp", run: failing).isEmpty, "Fehler")
        let slow: FileSearch.Runner = { _, _ in ProcessOutput(status: 0, timedOut: true, stdout: "/tmp/x") }
        try expect(FileSearch.find("x", home: "/tmp", run: slow).isEmpty, "Zeitüberschreitung")
      },
      CheckCase("Dateien: Kern-Suche nutzt Startordner und Attrappe") {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let path = try put("Angebot.pdf", in: home, modified: "2026-10-14T16:20")
        var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T08:00"),
                                        keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
        opts.fileSearchHome = home.path
        opts.fileSearchRunner = { _, _ in ProcessOutput(status: 0, stdout: path) }
        let svc = try CoreServices(options: opts)
        let hits = await svc.findFiles("Angebot")
        try expectEqual(hits.map(\.name), ["Angebot.pdf"])
        try expectEqual(hits.first?.path, path)
      },
      CheckCase("Freigabe: findet Datei im Suchordner, mit Freigabename, ignoriert Dateien außerhalb") {
        let share = try makeHome()
        defer { try? FileManager.default.removeItem(at: share) }
        _ = try put("Unterlagen/Steuer/Rechnung Müller.pdf", in: share, modified: "2026-10-14T16:20")
        _ = try put("Privat/Rechnung geheim.pdf", in: share, modified: "2026-10-14T16:20")
        _ = try put("Unterlagen/.versteckt/Rechnung.pdf", in: share, modified: "2026-10-14T16:20")
        _ = try put("Unterlagen/Prog.app/Rechnung.txt", in: share, modified: "2026-10-14T16:20")
        let hits = ShareFileSearch.search("rechnung muller", roots: [SecretRoot(shareName: "NAS", mountPath: share.path, folder: "Unterlagen")],
                                          clock: ControllableClock("2026-10-12T08:00"))
        try expectEqual(hits.map(\.name), ["Rechnung Müller.pdf"])
        try expectEqual(hits.first?.share, "NAS")
      },
      CheckCase("Freigabe: folgt keinem Symlink aus der Freigabe heraus") {
        let share = try makeHome()
        let outside = try makeHome()
        defer { try? FileManager.default.removeItem(at: share); try? FileManager.default.removeItem(at: outside) }
        _ = try put("Draussen/Plan.txt", in: outside, modified: "2026-10-14T16:20")
        _ = try put("Docs/Plan innen.txt", in: share, modified: "2026-10-14T16:20")
        try FileManager.default.createSymbolicLink(atPath: share.path + "/Docs/Link", withDestinationPath: outside.path + "/Draussen")
        try FileManager.default.createSymbolicLink(atPath: share.path + "/Aus", withDestinationPath: outside.path + "/Draussen")
        let clock = ControllableClock("2026-10-12T08:00")
        let docs = ShareFileSearch.search("plan", roots: [SecretRoot(shareName: "NAS", mountPath: share.path, folder: "Docs")], clock: clock)
        try expectEqual(docs.map(\.name), ["Plan innen.txt"])
        let aus = ShareFileSearch.search("plan", roots: [SecretRoot(shareName: "NAS", mountPath: share.path, folder: "Aus")], clock: clock)
        try expect(aus.isEmpty, "Suchordner als Symlink nach außen")
        let up = ShareFileSearch.search("plan", roots: [SecretRoot(shareName: "NAS", mountPath: share.path, folder: "../x")], clock: clock)
        try expect(up.isEmpty, "kein ..")
      },
      CheckCase("Freigabe: Tiefe, Trefferzahl und Zeit sind begrenzt") {
        let share = try makeHome()
        defer { try? FileManager.default.removeItem(at: share) }
        _ = try put("A/b/c/Tief.txt", in: share, modified: "2026-10-14T16:20")
        for i in 0..<30 { _ = try put("A/Treffer\(i).txt", in: share, modified: "2026-10-14T16:20") }
        let roots = [SecretRoot(shareName: "NAS", mountPath: share.path, folder: "A")]
        let clock = ControllableClock("2026-10-12T08:00")
        try expect(ShareFileSearch.search("tief", roots: roots, clock: clock, maxDepth: 1).isEmpty, "zu tief")
        try expectEqual(ShareFileSearch.search("tief", roots: roots, clock: clock, maxDepth: 2).count, 1)
        try expectEqual(ShareFileSearch.search("treffer", roots: roots, clock: clock).count, FileSearch.maxHits)
        try expectEqual(ShareFileSearch.search("treffer", roots: roots, clock: clock, maxHits: 3).count, 3)
        try expectEqual(ShareFileSearch.search("treffer", roots: roots, clock: clock, maxVisited: 5).count < 6, true, "Eintragsgrenze")
        let ticking = TickingClock(Date(timeIntervalSince1970: 1_800_000_000))
        try expect(ShareFileSearch.search("treffer", roots: roots, clock: ticking, seconds: 2).count < 5, "Zeitgrenze")
      },
      CheckCase("Freigabe: nicht eingehängte Freigabe wird still übersprungen, nichts wird eingehängt") {
        let share = try makeHome()
        defer { try? FileManager.default.removeItem(at: share) }
        _ = try put("Docs/Angebot.pdf", in: share, modified: "2026-10-14T16:20")
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fake = FakeShares()
        var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T08:00"),
                                        keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), plannerInterval: nil)
        opts.fileSearchHome = home.path
        opts.fileSearchRunner = { _, _ in ProcessOutput(status: 0, stdout: "") }
        opts.shares = fake.system
        let svc = try CoreServices(options: opts)
        _ = await svc.updateSettings(SettingsPatch(networkShares: [NetworkShare(id: "n", name: "NAS", url: "smb://nas.local/Dokumente", searchFolders: ["Docs"])]), apiKey: nil)
        let off = await svc.findFiles("Angebot")
        try expect(off.isEmpty, "nicht eingehängt: nichts")
        try expect(fake.mounts.isEmpty, "Suche hängt nie ein")
        fake.volumes = [MountedVolume(path: share.path, fsType: "smbfs", source: "//u@nas.local/Dokumente")]
        let on = await svc.findFiles("Angebot")
        try expectEqual(on.map(\.name), ["Angebot.pdf"])
        try expectEqual(on.first?.share, "NAS")
      },
      CheckCase("Freigabe: Zusammenführen ohne doppelte Pfade, neueste zuerst") {
        let a = FileHit(path: "/Volumes/X/a.pdf", name: "a.pdf", modifiedAt: "2026-10-10T10:00")
        let aShare = FileHit(path: "/Volumes/X/a.pdf", name: "a.pdf", modifiedAt: "2026-10-10T10:00", share: "NAS")
        let b = FileHit(path: "/Users/i/b.pdf", name: "b.pdf", modifiedAt: "2026-10-12T10:00")
        let merged = ShareFileSearch.merge([b, a], [aShare])
        try expectEqual(merged.map(\.path), ["/Users/i/b.pdf", "/Volumes/X/a.pdf"])
        try expectEqual(merged.last?.share, "NAS")
        let old = try JSONDecoder().decode(FileHit.self, from: Data(#"{"path":"/p","name":"p"}"#.utf8))
        try expect(old.share == nil, "alte Daten ohne share")
      },
      CheckCase("Datenschutz: find_files nur bei Apple Intelligence, nie bei einem Cloud-Modell") {
        let cloud = try await rig(apple: true, model: "openai/gpt-5")
        try expect(cloud.filesToolDefs().isEmpty, "Cloud-Modell bekommt kein find_files")
        let off = try await rig(apple: false, model: TabySettings.appleIntelligenceModel)
        try expect(off.filesToolDefs().isEmpty, "Apple aus: kein find_files")
        let on = try await rig(apple: true, model: TabySettings.appleIntelligenceModel)
        try expectEqual(on.filesToolDefs().map(\.name), ["find_files"])
        try expect(!ToolRegistry.definitions.contains { $0.name == "find_files" }, "nie in der Werkzeugliste")
        let denied = await cloud.filesTool("find_files", "{\"query\":\"Angebot\"}")
        try expectEqual(denied?["code"]?.stringValue, "FILES_OFF", "Ausführung trotzdem gesperrt")
      },
      CheckCase("Datenschutz: Cloud-Verlauf ohne find_files-Turn, Dateinamen erreichen das Modell nicht") {
        let history = [
          ChatMessage(role: .user, content: "Such mein Angebot"),
          ChatMessage(role: .assistant, content: nil,
                      toolCalls: [ToolCall(id: "f1", name: "find_files", arguments: "{\"query\":\"Angebot\"}")]),
          ChatMessage(role: .tool, content: "{\"files\":[{\"path\":\"/Users/ich/Documents/Angebot.pdf\"}]}",
                      name: "find_files", toolCallId: "f1"),
          ChatMessage(role: .assistant, content: "Gefunden: Angebot.pdf"),
          ChatMessage(role: .user, content: "Danke"),
          ChatMessage(role: .assistant, content: "Gern"),
        ]
        let llm = ScriptedLlmClient([.message(ChatMessage(role: .assistant, content: "Ok"))])
        _ = try await AgentLoop.run(AgentLoopChecks.deps(llm), history: FileSearch.cloudHistory(history),
                                    userText: "Was war noch?")
        let sent = llm.requests.flatMap { $0.messages }.compactMap(\.content).joined(separator: "\n")
        try expect(!sent.contains("Angebot"), "kein Dateiname in der ausgehenden Anfrage")
        try expect(sent.contains("Gern"), "übrige Turns bleiben im Verlauf")
      },
      CheckCase("Datenschutz: Chat-Modell Apple ist lokal, Cloud-Client nie mit Apple-Namen") {
        let on = try await rig(apple: true, model: TabySettings.appleIntelligenceModel)
        try expect(on.llmClient() is AppleIntelligenceClient, "lokaler Client")
        let unavailable = try await rig(apple: false, model: TabySettings.appleIntelligenceModel)
        try expect(unavailable.llmClient() == nil, "ohne Apple kein Cloud-Ausweichen")
        let cloud = try await rig(apple: true, model: "openai/gpt-5")
        try expect(!(cloud.llmClient() is AppleIntelligenceClient), "Cloud bleibt Cloud")
      },
      CheckCase("Datenschutz: Zusammenfassen ohne Apple Intelligence verweigert mit Hinweis") {
        let cloud = try await rig(apple: true, model: "openai/gpt-5")
        let r = await cloud.summarizeFile("/Users/ich/Documents/Angebot.pdf")
        try expectEqual(r.errorMessage, "Zusammenfassen gibt es nur mit Apple Intelligence – so verlässt die Datei deinen Mac nicht.")
        let off = try await rig(apple: false, model: TabySettings.appleIntelligenceModel)
        let offResult = await off.summarizeFile("/x.pdf")
        try expect(offResult.errorMessage?.contains("nicht verfügbar") == true, "Apple aus: Hinweis statt Cloud")
        let unsupported = try await rig(apple: true, model: TabySettings.appleIntelligenceModel)
        let typeResult = await unsupported.summarizeFile("/x.png")
        try expect(typeResult.errorMessage?.contains("txt, md, rtf, pdf, docx") == true, "Dateityp abgelehnt")
      },
    ]
  }
}
