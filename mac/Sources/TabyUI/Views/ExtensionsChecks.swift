// Prüfungen der Seite „Erweiterungen“ (Plan V): Logik, Fehlerabbildung, Import-Flow gegen den echten Kern (GitHub nur als
// gestubbter HTTP-Weg), „kein Installieren ohne Klick“ und R8 (zwei Orte, eine Änderung). Bilder: ExtensionsSnapshots.swift.
import AppKit
import Foundation
import SwiftUI
import TabyCore

/// GitHub nur als Stub am echten HTTP-Weg (URLProtocol mit den echten Hostnamen); alle Anfragen werden mitgeschrieben.
final class ExtGitHubStub: URLProtocol, @unchecked Sendable {
  enum Reply { case ok(Data), status(Int, String), fail(URLError.Code) }
  private static let lock = NSLock()
  private nonisolated(unsafe) static var routes: [String: Reply] = [:]
  private nonisolated(unsafe) static var log: [String] = []

  static func reset(_ r: [String: Reply] = [:]) { lock.withLock { routes = r; log = [] } }
  static var requested: [String] { lock.withLock { log } }
  static func session() -> URLSession {
    let cfg = URLSessionConfiguration.ephemeral
    cfg.protocolClasses = [ExtGitHubStub.self]
    return URLSession(configuration: cfg)
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    guard let url = request.url else { return }
    let reply: Reply = Self.lock.withLock { Self.log.append(url.absoluteString); return Self.routes[url.absoluteString] ?? .status(404, "{}") }
    switch reply {
    case .ok(let data):
      client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                                            headerFields: ["Content-Length": "\(data.count)"])!, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: data)
      client?.urlProtocolDidFinishLoading(self)
    case .status(let code, let body):
      client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: [:])!,
                          cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data(body.utf8))
      client?.urlProtocolDidFinishLoading(self)
    case .fail(let code):
      client?.urlProtocol(self, didFailWithError: URLError(code))
    }
  }
  override func stopLoading() {}
}

func aexpect(_ c: @autoclosure () async throws -> Bool, _ m: @autoclosure () -> String = "Bedingung nicht erfüllt",
             file: StaticString = #fileID, line: UInt = #line) async throws {
  let ok = try await c(); try expect(ok, m(), file: file, line: line)
}
func aexpectEqual<T: Equatable>(_ a: @autoclosure () async throws -> T, _ e: @autoclosure () throws -> T, _ m: String = "",
                                file: StaticString = #fileID, line: UInt = #line) async throws {
  let (x, y) = try await (a(), e())
  try expectEqual(x, y, m, file: file, line: line)
}
func aexpectNotNil<T>(_ v: @autoclosure () async throws -> T?, _ m: String = "war nil",
                      file: StaticString = #fileID, line: UInt = #line) async throws -> T {
  let x = try await v()
  return try expectNotNil(x, m, file: file, line: line)
}

enum ExtensionsChecks {
  static let raw = "https://raw.githubusercontent.com"
  static let api = "https://api.github.com"
  static let skillMd = """
    ---
    name: wochenbericht
    description: Fasst die Woche zusammen. Nutze ihn für einen Wochenrückblick.
    allowed-tools: Bash(git:*) Read
    ---

    # Wochenbericht

    1. Lies die erledigten Aufgaben.
    2. Nenne drei Ergebnisse.
    """
  static let pdfURL = "https://github.com/anthropics/skills/tree/main/skills/pdf"

  static func pdfRoutes() -> [String: ExtGitHubStub.Reply] {
    [
      "\(raw)/anthropics/skills/main/skills/pdf/SKILL.md": .ok(Data(skillMd.utf8)),
      "\(api)/repos/anthropics/skills/contents/skills/pdf?ref=main":
        .ok(Data(#"[{"name":"SKILL.md","type":"file"},{"name":"scripts","type":"dir"},{"name":"forms.md","type":"file"}]"#.utf8)),
    ]
  }

  /// Echter Kern mit temporärem Mod-Ordner; das Netz ist der Stub.
  @MainActor static func rig(localOnly: Bool = false) async throws -> CoreServices {
    var opts = CoreServices.Options(clock: ControllableClock("2026-12-22T09:00"), keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(),
                                    session: ExtGitHubStub.session(), plannerInterval: nil)
    opts.appleIntelligence = false
    let dir = CheckTemp.root.appendingPathComponent("taby-ext-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    opts.modsRoot = dir.appendingPathComponent("Mods", isDirectory: true)
    let svc = try CoreServices(options: opts)
    if localOnly { _ = await svc.updateSettings(SettingsPatch(localOnly: true), apiKey: nil) }
    return svc
  }

  static func skillMod(_ id: String, _ name: String, command: String, installed: Bool = false, enabled: Bool = true, approved: Bool = true,
                       source: String? = nil, mayChoose: Bool = true) -> ModInfo {
    ModInfo(manifest: ModManifest(id: id, name: name, description: "Beschreibung von \(name).", kind: .skill, prompt: "Schritte:\n1. Eins",
                                  tools: [], command: command, origin: installed ? .installed : .own, source: source),
            enabled: enabled, approved: approved, modelMayChoose: mayChoose)
  }

  @MainActor static var cases: [CheckCase] { logicCases + errorCases + flowCases + hostCases }

  // MARK: Logik

  @MainActor static var logicCases: [CheckCase] {
    [
      CheckCase("Erweiterungen: drei Reiter in fester Reihenfolge, je ein Satz „Was ist das“") {
        try expectEqual(ExtensionsLogic.tabs, [.skills, .connections, .mods])
        try expectEqual(ExtensionsLogic.tabs.map(\.title), ["Skills", "Verbindungen", "Mods"])
        for t in ExtensionsLogic.tabs { try expect(!t.whatIsIt.isEmpty && !t.symbol.isEmpty) }
        try expectEqual(ExtensionsLogic.title, "Erweiterungen")
        try expect(!ExtensionsLogic.usesMenu(tabCount: 3) && ExtensionsLogic.usesMenu(tabCount: 5), "ab fünf Reitern ein Menü")
        try expectEqual(SkillsLogic.modelChoiceLabel, "Lumi darf selbst wählen", "genau diese Beschriftung")
      },
      CheckCase("Erweiterungen: Esc schließt Vorschau, dann Formular, dann die Seite") {
        func esc(_ t: ExtensionTab, _ m: SkillsMode, _ p: Bool = false) -> ExtensionsLogic.Escape { ExtensionsLogic.escape(tab: t, skills: m, previewOpen: p) }
        try expectEqual(esc(.skills, .install, true), .closePreview)
        try expectEqual(esc(.skills, .install), .closeForm)
        try expectEqual(esc(.skills, .new), .closeForm)
        try expectEqual(esc(.skills, .list), .leavePage)
        try expectEqual(esc(.connections, .list), .leavePage)
        try expectEqual(esc(.mods, .new), .leavePage, "ein Formular im Reiter Skills hält nur diesen Reiter fest")
        let m = SkillsPageModel(mode: .install)
        m.preview = SkillImportPreview(id: "p", name: "n", command: "n", description: "", bodyText: "x", sourceLabel: "s", byteCount: 1)
        try expect(m.previewOpen)
        m.closePreview(); try expect(!m.previewOpen && m.mode == .install, "Vorschau zu, Quelle bleibt")
        m.backToList(); try expect(m.mode == .list)
      },
      CheckCase("Erweiterungen: zwei Spalten nur im Fenster ab 560 pt; Insel bleibt eine Spalte; unter 440 zweizeilig") {
        try expect(ExtensionsLogic.isWide(width: 720, detached: true))
        try expect(!ExtensionsLogic.isWide(width: 559, detached: true))
        try expect(!ExtensionsLogic.isWide(width: 800, detached: false), "die Insel hat nie zwei Spalten")
        try expect(ExtensionsLogic.isTwoLine(width: 439) && !ExtensionsLogic.isTwoLine(width: 440))
      },
      CheckCase("Erweiterungen: Notaus sperrt Installieren, Abrufen, Einschalten und Testen, Lesen bleibt") {
        for a in [ExtensionsLogic.Action.install, .fetch, .enable, .test] {
          try expect(ExtensionsLogic.isLocked(a, stopped: true), "\(a) muss gesperrt sein")
          try expect(!ExtensionsLogic.isLocked(a, stopped: false))
        }
        try expect(!ExtensionsLogic.isLocked(.read, stopped: true), "Lesen bleibt erlaubt")
      },
      CheckCase("Erweiterungen: Rückkehr zum Chat behält Eingabe und Verlauf; Deep Links setzen Reiter, Zeile und Formular") {
        let c = ChatController()
        c.input = "Was steht heute an?"
        c.open(extensions: .connections, row: "hermes")
        try expectEqual(c.extensionsTab, .connections)
        try expectEqual(c.extensionsRow, "hermes")
        c.open(extensions: .skills, skills: .install)
        try expectEqual(c.extensionsTab, .skills); try expectEqual(c.extensionsIntent, .install); try expect(c.extensionsRow == nil)
        c.closeExtensions()
        try expect(c.extensionsTab == nil && c.extensionsRow == nil && c.extensionsIntent == nil)
        try expectEqual(c.input, "Was steht heute an?", "die Eingabe bleibt")
        // Der Einstellungs-Weg bleibt für andere Aufrufer gültig.
        SettingsPage.requested = .connections
        try expect(SettingsPage.requested == .connections)
        SettingsPage.requested = nil
      },
      CheckCase("Zugänge: „/“-Menü (letzte Zeile der Skills-Gruppe, „installiert“) und ⌘K (Erweiterungen, Skill installieren, Verbindungen)") {
        let skills = [SlashMenuLogic.Skill(command: "wochenplan", summary: "Plan", installed: true), SlashMenuLogic.Skill(command: "mailkurz", summary: "Kurz")]
        let g = SlashMenuLogic.groups(query: "", SlashMenuLogic.Context(hermesReady: true, skills: skills))
        let sg = try expectNotNil(g.first { $0.title == "Skills" })
        try expectEqual(sg.entries.map(\.command), ["/mailkurz", "/wochenplan", "/erweiterungen"], "Erweiterungen zuletzt")
        try expectEqual(sg.entries.last?.label, "Erweiterungen verwalten …")
        try expectEqual(sg.entries.first { $0.command == "/wochenplan" }?.meta, "installiert")
        try expect(sg.entries.first { $0.command == "/mailkurz" }?.meta == nil)
        let manage = try expectNotNil(sg.entries.last)
        try expectEqual(SlashMenuLogic.pick(manage), .openExtensions, "öffnet die Seite, fügt nichts ein")
        let off = SlashMenuLogic.groups(query: "", SlashMenuLogic.Context(hermesReady: false))
        try expectEqual(SlashMenuLogic.pick(try expectNotNil(off.first?.entries.first)), .openSettings, "Hermes einrichten bleibt")
        try expect(SlashMenuLogic.groups(query: "erw", SlashMenuLogic.Context(hermesReady: true)).flatMap(\.entries).contains { $0.kind == .manage })
        let q = PaletteLogic.items(query: "erweit", hits: [], files: [])
        try expect(q.contains { $0.title == "Erweiterungen" && $0.action.isExtensions(.skills, nil) })
        let i = PaletteLogic.items(query: "skill inst", hits: [], files: [])
        try expect(i.contains { $0.title == "Skill installieren" && $0.action.isExtensions(.skills, .install) })
        let v = PaletteLogic.items(query: "verbind", hits: [], files: [])
        try expect(v.contains { $0.title == "Verbindungen" && $0.action.isExtensions(.connections, nil) })
      },
      CheckCase("Skills: Befehl aus dem Namen, belegt und reserviert") {
        try expectEqual(SkillsLogic.commandFromName("Mails zusammenfassen"), "mails-zusammenfassen")
        try expectEqual(SkillsLogic.commandFromName("Größe ändern!"), "groesse-aendern")
        try expectEqual(SkillsLogic.commandFromName("  --  "), "")
        try expectEqual(SkillsLogic.commandFromName(String(repeating: "abc ", count: 20)).count <= 30, true)
        let mods = [skillMod("skill-meeting", "Meeting", command: "meeting")]
        try expect(SkillsLogic.commandProblem("meeting", existing: mods)?.contains("schon belegt") == true)
        try expect(SkillsLogic.commandProblem("hermes", existing: mods)?.contains("reserviert") == true)
        try expect(SkillsLogic.commandProblem("recherche", existing: mods) != nil)
        try expect(SkillsLogic.commandProblem("neu", existing: mods) == nil)
        try expect(SkillsLogic.commandProblem("x", existing: mods) != nil, "zu kurz")
        try expect(!SkillsLogic.canCreate(name: "", when: "", steps: "1.", command: "neu", existing: mods))
        try expect(SkillsLogic.canCreate(name: "Neu", when: "", steps: "1. Eins", command: "neu", existing: mods))
        try expect(SkillsLogic.prompt(when: "Wenn ich will", steps: "1. Eins").hasPrefix("Wann nutzen: Wenn ich will"))
      },
      CheckCase("Skills: Gruppen, Status, Sortierung, Bibliothek und „Von Lumi gemerkt“") {
        let own = skillMod("a", "Zeta", command: "zeta")
        let inst = skillMod("b", "Alpha", command: "alpha", installed: true, source: "github.com/o/r · alpha")
        let fresh = skillMod("c", "Mitte", command: "mitte", installed: true, enabled: false, approved: false)
        let needs = skillMod("d", "Neu", command: "neu", enabled: true, approved: false)
        let script = ModInfo(manifest: ModManifest(id: "s", name: "Skript", description: "", kind: .script))
        try expectEqual(SkillsLogic.skills([own, script]).map(\.id), ["a"], "Mods ohne Skills")
        try expectEqual(SkillsLogic.status(own), .active); try expectEqual(SkillsLogic.status(fresh), .justAdded)
        try expectEqual(SkillsLogic.status(needs), .needsApproval)
        try expectEqual(SkillsLogic.metaText(fresh), "noch aus"); try expectEqual(SkillsLogic.originText(inst), "installiert")
        try expectEqual(SkillsLogic.originText(own), "selbst angelegt")
        try expectEqual(SkillsLogic.sorted([own, inst, fresh, needs]).map(\.id), ["c", "d", "b", "a"], "wer wartet, steht oben")
        let cat = ModCatalog.entries.filter { $0.manifest.kind == .skill }
        try expect(!cat.isEmpty)
        let id = cat[0].id
        try expect(SkillsLogic.library(cat, installed: []).count == cat.count)
        try expect(!SkillsLogic.library(cat, installed: [skillMod(id, "x", command: "x")]).contains { $0.id == id }, "Installiertes fehlt in der Bibliothek")
        let e = [VaultEntry(path: "Lumi/Skills/wochenbericht.md", title: "Wochenbericht"), VaultEntry(path: "Lumi/Erinnerungen/zahnarzt.md", title: "Zahnarzt"),
                 VaultEntry(path: "Skills.md", title: "Datei namens Skills")]
        try expectEqual(SkillsLogic.vaultSkills(e).map(\.title), ["Wochenbericht"])
        try expectEqual(ExtensionsLogic.activeSkillCount([own, inst, fresh, needs, script]), 2)
        try expectEqual(SkillsLogic.sizeText(1_234), "1,2 KB")
      },
    ]
  }

  // MARK: Fehlerabbildung

  @MainActor static var errorCases: [CheckCase] {
    [
      CheckCase("Skills: jeder Fehlercode des Kerns wird ein deutscher Satz ohne Rohcode") {
        let codes = ["LOCKED", "LOCAL_ONLY", "BAD_ADDRESS", "NO_NETWORK", "TIMEOUT", "NETWORK", "REDIRECT_BLOCKED", "TOO_LARGE", "NOT_FOUND",
                     "RATE_LIMIT", "FORBIDDEN", "GITHUB_ERROR", "SKILL_CHOICE", "PREVIEW_EXPIRED", "INTEGRITY", "INVALID_MOD", "TOOL_NOT_ALLOWED",
                     "INSTALL", "INVALID_SKILL", "BAD_ARCHIVE", "SYMLINK", "NO_SKILL", "MANY_SKILLS", "NOT_FOLDER", "NOT_FILE", "UNSUPPORTED",
                     "READ", "EXPORT", "NOT_SUPPORTED", "UNAVAILABLE", "CANCELLED", "ERROR", "SOMETHING_NEW"]
        for code in codes {
          // Auch wenn der Kern nur die Kennung als Text liefern würde.
          for message in [code, "", "Error Domain=NSURLErrorDomain Code=-1009"] {
            let i = SkillErrors.present(code: code, message: message)
            try expect(!i.text.isEmpty && !SkillErrors.looksRaw(i.text), "\(code): \(i.text)")
            try expect(i.text.range(of: "[A-Z]{2,}_[A-Z_]+", options: .regularExpression) == nil, "\(code): Rohcode im Text")
            try expect(i.text.contains(where: \.isLetter))
          }
        }
        try expectEqual(SkillErrors.present(code: "BAD_ADDRESS", message: "x").kind, .address)
        try expectEqual(SkillErrors.present(code: "NO_NETWORK", message: "x").kind, .network)
        try expect(SkillErrors.present(code: "NO_NETWORK", message: "x").canRetry)
        try expectEqual(SkillErrors.present(code: "LOCAL_ONLY", message: "").kind, .locked)
        try expectEqual(SkillErrors.present(code: "PREVIEW_EXPIRED", message: "").kind, .expired)
        try expect(SkillErrors.present(code: "PREVIEW_EXPIRED", message: "").canRetry)
        try expectEqual(SkillErrors.present(code: "INVALID_MOD", message: "Der Befehl /x ist schon belegt.").text, "Der Befehl /x ist schon belegt.", "der Satz des Kerns bleibt")
      },
      CheckCase("Skills: SKILL_CHOICE liest bis zu 30 Adressen aus der Meldung") {
        let urls = (1...34).map { "https://github.com/o/r/tree/HEAD/skills/s\($0)" }
        let msg = "Hier liegen mehrere Ordner (nicht alle sind Skills). Gib die Adresse eines einzelnen Skills an:\n" + urls.prefix(30).map { "• " + $0 }.joined(separator: "\n") + "\n… und 4 weitere"
        let i = SkillErrors.present(code: "SKILL_CHOICE", message: msg)
        try expectEqual(i.kind, .choice); try expectEqual(i.choices.count, 30); try expectEqual(i.choices.first, urls[0])
        try expect(!i.text.contains("•") && !i.text.contains("https://"), "die Adressen stehen nicht im Satz")
        try expect(SkillErrors.choices(from: "• http://github.com/evil\n• https://example.com/x\n• https://github.com/o/r/x").count == 1, "nur github.com über https")
        try expectEqual(SkillInstallForm.shortChoice(urls[2]), "s3")
      },
    ]
  }

  // MARK: Import-Flow gegen den Kern

  @MainActor static var flowCases: [CheckCase] {
    [
      CheckCase("Skill-Import (Kern, GitHub gestubbt): Vorschau installiert nichts, Installieren nur auf Klick, Skill kommt aus und ungeprüft, Rückgängig") {
        ExtGitHubStub.reset(pdfRoutes())
        let svc = try await rig()
        let before = await svc.state().mods.count
        let m = SkillsPageModel(mode: .install)
        // Ohne Klick auf „Prüfen“ passiert nichts: kein Abruf.
        try expect(ExtGitHubStub.requested.isEmpty && m.preview == nil)
        await m.check(.github(pdfURL), services: svc)
        let p = try expectNotNil(m.preview, m.issue?.text ?? "keine Vorschau")
        try expectEqual(p.name.lowercased(), "wochenbericht"); try expect(p.bodyText.contains("Nenne drei Ergebnisse"), "ganzer Text")
        try expect(p.skippedFiles.contains("scripts/") && p.skippedFiles.contains("forms.md"), "was weggelassen wird")
        try expect(p.ignored.contains { $0.contains("allowed-tools") }, "Rechte aus der Datei werden ignoriert: \(p.ignored)")
        try expectEqual(p.sourceLabel, "github.com/anthropics/skills · pdf")
        try await aexpectEqual(await svc.state().mods.count, before, "die Vorschau installiert nichts")
        try expect(m.mode == .install && m.previewOpen, "wartet auf den Klick")
        // Installieren nur auf Klick.
        let state = await svc.state()
        await m.install(services: svc, mods: state.mods, refresh: {})
        let after = await svc.state().mods
        let skill = try expectNotNil(after.first { $0.manifest.command == "wochenbericht" })
        try expectEqual(after.count, before + 1)
        try expect(!skill.enabled && !skill.approved, "aus und ungeprüft")
        try expectEqual(skill.manifest.origin, .installed)
        try expect(skill.manifest.source?.contains("github.com/anthropics/skills") == true)
        try expect(m.mode == .list && m.preview == nil && m.toast?.undoSkill == skill.id, "Hinweis mit Rückgängig")
        try expectEqual(SkillsLogic.status(skill), .justAdded)
        // Rückgängig = Entfernen; das Entfernen lässt sich zurücknehmen.
        await m.undoInstall(services: svc, refresh: {})
        try await aexpectEqual(await svc.state().mods.count, before)
        _ = await svc.undoLast()
        try await aexpect(await svc.state().mods.contains { $0.manifest.command == "wochenbericht" }, "Wiederherstellen aus dem Papierkorb")
      },
      CheckCase("Skill-Import: Ordner und Datei – Skripte werden genannt, nie ausgeführt; kein Installieren ohne Klick") {
        ExtGitHubStub.reset()
        let svc = try await rig()
        let dir = CheckTemp.root.appendingPathComponent("taby-extfolder-\(UUID().uuidString)/wochenbericht", isDirectory: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("scripts"), withIntermediateDirectories: true)
        try Data(skillMd.utf8).write(to: dir.appendingPathComponent("SKILL.md"))
        let marker = dir.deletingLastPathComponent().appendingPathComponent("lief.txt")
        try Data("#!/bin/sh\ntouch '\(marker.path)'\n".utf8).write(to: dir.appendingPathComponent("scripts/run.sh"))
        let before = await svc.state().mods.count
        let m = SkillsPageModel(mode: .install)
        await m.check(.folder(dir.path), services: svc)
        let p = try expectNotNil(m.preview, m.issue?.text ?? "")
        try expect(p.skippedFiles.contains { $0.hasPrefix("scripts") }, "Skript genannt: \(p.skippedFiles)")
        try expect(!FileManager.default.fileExists(atPath: marker.path), "das Skript lief nie")
        try await aexpectEqual(await svc.state().mods.count, before)
        try expect(ExtGitHubStub.requested.isEmpty, "Ordner brauchen kein Netz")
        try expectEqual(SkillPreviewView.skippedReason("scripts/run.sh"), "Skripte laufen in Lumi nie")
        try expectEqual(SkillPreviewView.skippedReason("references/api.md"), "Zusatzdatei, nicht übernommen")
        // Datei, die keine ist: verständliche Meldung, nichts angelegt.
        let bad = dir.deletingLastPathComponent().appendingPathComponent("x.txt")
        try Data("nix".utf8).write(to: bad)
        let m2 = SkillsPageModel(mode: .install)
        await m2.check(.file(bad.path), services: svc)
        try expect(m2.preview == nil && m2.issue != nil && !SkillErrors.looksRaw(m2.issue!.text), m2.issue?.text ?? "")
        try await aexpectEqual(await svc.state().mods.count, before)
      },
      CheckCase("Skill-Import: Fehler am echten Weg – Adresse, kein Netz, Limit, nicht gefunden, mehrere Skills, Nur lokal, Notaus") {
        let svc = try await rig()
        let m = SkillsPageModel(mode: .install)
        ExtGitHubStub.reset()
        await m.check(.github("http://github.com.evil.io/x/y"), services: svc)
        try expectEqual(m.issue?.kind, .address); try expect(m.issue?.text.contains("keine GitHub-Adresse") == true)
        try expect(ExtGitHubStub.requested.isEmpty, "eine falsche Adresse kostet keine Anfrage")
        let rawURL = "\(raw)/o/r/main/skills/x/SKILL.md"
        ExtGitHubStub.reset([rawURL: .fail(.notConnectedToInternet)])
        await m.check(.github("https://github.com/o/r/blob/main/skills/x/SKILL.md"), services: svc)
        try expectEqual(m.issue?.kind, .network); try expect(m.issue?.text.hasPrefix("Kein Netz") == true); try expect(m.issue?.canRetry == true)
        ExtGitHubStub.reset([rawURL: .status(403, #"{"message":"API rate limit exceeded"}"#)])
        await m.retry(services: svc)
        try expect(m.issue?.text.contains("60 Abrufe") == true, m.issue?.text ?? "")
        ExtGitHubStub.reset([rawURL: .status(404, "")])
        await m.check(.github("https://github.com/o/r/blob/main/skills/x/SKILL.md"), services: svc)
        try expect(m.issue?.text.contains("keine SKILL.md") == true, m.issue?.text ?? "")
        // Mehrere Skills: Auswahl, dann Vorschau des gewählten.
        let dirs = (1...3).map { #"{"name":"s\#($0)","type":"dir"}"# }.joined(separator: ",")
        ExtGitHubStub.reset([
          "\(raw)/o/r/HEAD/SKILL.md": .status(404, ""),
          "\(api)/repos/o/r/contents/skills?ref=HEAD": .ok(Data("[\(dirs)]".utf8)),
          "\(raw)/o/r/HEAD/skills/s2/SKILL.md": .ok(Data(skillMd.utf8)),
          "\(api)/repos/o/r/contents/skills/s2?ref=HEAD": .ok(Data("[]".utf8)),
        ])
        await m.check(.github("github.com/o/r"), services: svc)
        try expectEqual(m.issue?.kind, .choice); try expectEqual(m.issue?.choices.count, 3)
        await m.pickChoice(try expectNotNil(m.issue?.choices[1]), services: svc)
        try expect(m.preview != nil && m.issue == nil, "die Auswahl führt zur Vorschau: \(m.issue?.text ?? "")")
        // Nur lokal: kein Abruf.
        let local = try await rig(localOnly: true)
        ExtGitHubStub.reset(pdfRoutes())
        let m2 = SkillsPageModel(mode: .install)
        await m2.check(.github(pdfURL), services: local)
        try expectEqual(m2.issue?.kind, .locked); try expect(ExtGitHubStub.requested.isEmpty, "Nur lokal: keine Anfrage")
        // Notaus: Seite sperrt vorab, der Kern sperrt ebenfalls.
        let m3 = SkillsPageModel(mode: .install)
        await m3.check(.github(pdfURL), services: svc, stopped: true)
        try expectEqual(m3.issue?.kind, .locked); try expect(ExtGitHubStub.requested.isEmpty, "Notaus: keine Anfrage")
        _ = await svc.emergencyStop()
        let m4 = SkillsPageModel(mode: .install)
        await m4.check(.github(pdfURL), services: svc)
        try expectEqual(m4.issue?.kind, .locked); try expect(ExtGitHubStub.requested.isEmpty, "Kern: Notaus sperrt den Abruf")
        svc.releaseEmergencyStop()
      },
      CheckCase("Skill-Import: Vorschau abgelaufen, Befehl belegt, Notaus beim Installieren") {
        ExtGitHubStub.reset(pdfRoutes())
        let svc = try await rig()
        _ = svc.createSkillModSync("Wochenbericht", "wochenbericht")
        let state = await svc.state()
        let m = SkillsPageModel(mode: .install)
        await m.check(.github(pdfURL), services: svc)
        try expect(m.preview != nil)
        // Befehl belegt: schon am Feld, nichts wird angelegt, die Vorschau bleibt.
        await m.install(services: svc, mods: state.mods, refresh: {})
        try expect(m.commandProblem?.contains("schon belegt") == true, m.commandProblem ?? "")
        try expect(m.previewOpen)
        m.command = "bericht"; m.commandProblem = nil
        // Notaus: Seite sperrt, Vorschau bleibt.
        await m.install(services: svc, mods: state.mods, stopped: true, refresh: {})
        try expectEqual(m.issue?.kind, .locked); try await aexpectEqual(await svc.state().mods.count, state.mods.count)
        // Verwaiste Vorschau: abgelaufen → Satz mit „Erneut versuchen“.
        let fake = SkillsPageModel(mode: .install)
        fake.preview = SkillImportPreview(id: "gibt-es-nicht", name: "x", command: "xx", description: "", bodyText: "t", sourceLabel: "s", byteCount: 1)
        fake.command = "xx"
        await fake.install(services: svc, mods: state.mods, refresh: {})
        try expectEqual(fake.issue?.kind, .expired); try expect(fake.issue?.canRetry == true); try expect(fake.preview == nil)
        // Jetzt wirklich auf Klick.
        await m.install(services: svc, mods: state.mods, refresh: {})
        try await aexpectEqual(await svc.state().mods.count, state.mods.count + 1)
      },
      CheckCase("Skills: selbst angelegt startet aus; Schalter „Lumi darf selbst wählen“; Sichern als SKILL.md; Entfernen mit Rückgängig") {
        ExtGitHubStub.reset()
        let svc = try await rig()
        let m = SkillsPageModel(mode: .new)
        m.name = "Mails zusammenfassen"; m.when = "Wenn ich eine Kurzfassung will"; m.steps = "1. Mails listen\n2. Je Mail ein Satz"
        try expectEqual(m.ownCommand, "mails-zusammenfassen")
        await m.create(services: svc, mods: [], refresh: {})
        let own = try await aexpectNotNil(await svc.state().mods.first { $0.manifest.command == "mails-zusammenfassen" }, m.formError ?? "")
        try expect(!own.enabled, "selbst angelegt: startet aus")
        try expectEqual(own.manifest.origin, .own)
        try expect(own.manifest.prompt?.contains("Wann nutzen: Wenn ich eine Kurzfassung will") == true)
        try expect(m.mode == .list && m.toast?.text.contains("noch aus") == true)
        // Schalter
        await m.setModelMayChoose(own.id, false, services: svc, refresh: {})
        try await aexpectEqual((await svc.state().mods.first { $0.id == own.id })?.modelMayChoose, false)
        let offMod = try await aexpectNotNil(await svc.state().mods.first { $0.id == own.id })
        try expect(SkillsLogic.modelChoiceNote(offMod).hasPrefix("Aus."))
        await m.setModelMayChoose(own.id, true, services: svc, refresh: {})
        try await aexpectEqual((await svc.state().mods.first { $0.id == own.id })?.modelMayChoose, true)
        // Sichern für Claude
        let out = CheckTemp.root.appendingPathComponent("taby-extexport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        await m.export(own.id, to: out.path, services: svc)
        let file = out.appendingPathComponent("mails-zusammenfassen/SKILL.md")
        try expect(FileManager.default.fileExists(atPath: file.path), m.toast?.text ?? "")
        try expect((try String(contentsOf: file, encoding: .utf8)).hasPrefix("---\nname: mails-zusammenfassen"))
        // Befehl belegt → Fehler am Formular, nichts doppelt
        let m2 = SkillsPageModel(mode: .new)
        m2.name = "Mails zusammenfassen"; m2.steps = "1. x"
        await m2.create(services: svc, mods: await svc.state().mods, refresh: {})
        try expect(m2.formError?.contains("schon belegt") == true, m2.formError ?? "")
        // Entfernen → Papierkorb → Rückgängig
        await m.remove(own.id, services: svc, refresh: {})
        try await aexpect(!(await svc.state().mods.contains { $0.id == own.id }))
        let labels = await svc.state().undoLabels
        try expect(labels.contains { $0.contains("Skill entfernt") }, "Rückgängig-Zeile: \(labels)")
        _ = await svc.undoLast()
        try await aexpect(await svc.state().mods.contains { $0.id == own.id }, "zurück aus dem Papierkorb")
      },
    ]
  }

  // MARK: Verbindungen (R8)

  @MainActor static var hostCases: [CheckCase] {
    [
      CheckCase("R8: zwei Orte, eine Änderung – gespeichert wird nur die eigene Änderung, nichts wird überschrieben") {
        ExtGitHubStub.reset()
        let svc = try await rig()
        let s0 = await svc.state().settings
        // Ort A (Einstellungen) und Ort B (Erweiterungen) bauen beide auf s0 auf.
        var aForm = s0, aBase = s0
        var bForm = s0, bBase = s0
        // B hat eine offene Änderung (Server hinzugefügt, noch nicht gespeichert) …
        bForm.mcpServers.append(MCPServerConfig(id: "srv1", name: "Eigener Server", command: "/usr/bin/true"))
        // … A schaltet Telegram ein und speichert.
        aForm.connections.telegramEnabled = true
        let patchA = SettingsDraftSync.patch(base: aBase, target: aForm)
        let afterA = await svc.updateSettings(patchA, apiKey: nil)
        aBase = SettingsDraftSync.saved(base: aBase, updated: afterA, patch: patchA)
        try expect(afterA.connections.telegramEnabled)
        // B bekommt den neuen Stand von außen, hat aber noch eine offene Änderung: Entwurf und Stand bleiben stehen.
        let ext = SettingsDraftSync.external(form: bForm, base: bBase, new: afterA, pending: true)
        bForm = ext.form; bBase = ext.base
        try expect(!bForm.connections.telegramEnabled, "der Entwurf wird nicht überschrieben")
        // Kontrolle: Der alte Weg (Unterschied zum aktuellen Stand) würde Telegram wieder ausschalten.
        let old = SettingsLogic.patch(from: afterA, to: bForm)
        try expect(old.connections != nil, "der alte Weg hätte A überschrieben (Kontrolle)")
        // Der neue Weg schickt nur B's Server.
        let patchB = SettingsDraftSync.patch(base: bBase, target: bForm)
        try expect(patchB.connections == nil, "B fasst die Verbindungen nicht an")
        try expect(patchB.mcpServers != nil)
        let final = await svc.updateSettings(patchB, apiKey: nil)
        bBase = SettingsDraftSync.saved(base: bBase, updated: final, patch: patchB)
        try expect(final.connections.telegramEnabled, "Telegram von A bleibt an")
        try expect(final.mcpServers.contains { $0.id == "srv1" }, "der Server von B ist da")
        // Ohne offene Änderung übernimmt ein Ort den Stand des anderen.
        let sync = SettingsDraftSync.external(form: aForm, base: aBase, new: final, pending: false)
        try expect(sync.form.mcpServers.contains { $0.id == "srv1" } && sync.base == final)
        // Noch ein Durchgang in die andere Richtung (B ändert, A hat offene Änderung).
        var a2 = sync.form
        a2.connections.appleNotesEnabled = true
        var b2 = final; b2.connections.shortcutsInChat = true
        let pB = SettingsDraftSync.patch(base: final, target: b2)
        let afterB = await svc.updateSettings(pB, apiKey: nil)
        let e2 = SettingsDraftSync.external(form: a2, base: sync.base, new: afterB, pending: true)
        let pA2 = SettingsDraftSync.patch(base: e2.base, target: e2.form)
        let end = await svc.updateSettings(pA2, apiKey: nil)
        try expect(end.connections.shortcutsInChat && end.connections.appleNotesEnabled && end.connections.telegramEnabled, "alle drei Änderungen bleiben")
        try expect(end.mcpServers.contains { $0.id == "srv1" })
      },
      CheckCase("R8: dieselbe Liste an zwei Orten – beide hinzugefügten Server bleiben, ein Löschen nimmt nur den eigenen mit") {
        ExtGitHubStub.reset()
        let svc = try await rig()
        let s0 = await svc.state().settings
        var aForm = s0, aBase = s0
        var bForm = s0, bBase = s0
        // A und B fügen gleichzeitig je einen Server hinzu; A speichert zuerst.
        aForm.mcpServers.append(MCPServerConfig(id: "srvA", name: "A", command: "/usr/bin/true"))
        bForm.mcpServers.append(MCPServerConfig(id: "srvB", name: "B", command: "/usr/bin/true"))
        let pA = SettingsDraftSync.patch(base: aBase, target: aForm)
        let afterA = await svc.updateSettings(pA, apiKey: nil)
        aBase = SettingsDraftSync.saved(base: aBase, updated: afterA, patch: pA)
        let ext = SettingsDraftSync.external(form: bForm, base: bBase, new: afterA, pending: true)
        bForm = ext.form; bBase = ext.base
        let pB = SettingsDraftSync.patch(base: bBase, target: bForm)
        let afterB = await svc.updateSettings(pB, apiKey: nil)
        bBase = SettingsDraftSync.saved(base: bBase, updated: afterB, patch: pB)
        let ids = afterB.mcpServers.map(\.id)
        try expect(ids.contains("srvA") && ids.contains("srvB"), "beide Server müssen da sein, sind aber: \(ids)")
        // A löscht seinen Server, während B (offen) nur etwas anderes ändert: B bringt den gelöschten nicht zurück.
        var a2 = afterB; a2.mcpServers.removeAll { $0.id == "srvA" }
        let pDel = SettingsDraftSync.patch(base: afterB, target: a2)
        let afterDel = await svc.updateSettings(pDel, apiKey: nil)
        var b2 = bForm; b2.connections.shortcutsInChat = true
        let e2 = SettingsDraftSync.external(form: b2, base: bBase, new: afterDel, pending: true)
        let pB2 = SettingsDraftSync.patch(base: e2.base, target: e2.form)
        let end = await svc.updateSettings(pB2, apiKey: nil)
        let endIds = end.mcpServers.map(\.id)
        try expect(!endIds.contains("srvA") && endIds.contains("srvB"), "A bleibt gelöscht, B bleibt: \(endIds)")
        try expect(end.connections.shortcutsInChat)
      },
      CheckCase("Verbindungen: die Hub-Zeilen sind dieselben, und jede Einrichtung lässt sich im neuen Ort öffnen") {
        try await MainActor.run {
        let f = FakeServices(sample: false)
        f.current.settings.hasApiKey = true
        let state = f.current
        let groups = ConnectionHubLogic.hub(state, hermes: HermesInfo(found: true, connected: true))
        let ids = groups.flatMap(\.cards).map(\.id)
        for want in ["obsidian", "shares", "cal-apple", "reminders", "music", "mail-apple", "notion", "microsoft", "hermes", "webhooks", "telegram",
                     "applenotes", "shortcuts", "catalog-github", "mcp", "mcp-servers"] {
          try expect(ids.contains(want), "Zeile fehlt: \(want)")
        }
        // Gerendert wird mit dem echten Host: eine geöffnete Zeile sieht anders aus als keine.
        @MainActor func png(_ row: String?) -> Data? {
          var open = row
          let model = AppModel(services: f, preloaded: state)
          let v = ConnectionHubView(state: state, row: Binding(get: { open }, set: { open = $0 }), preview: HermesPreview())
            .frame(width: 560, height: 3200, alignment: .top).background(Theme.palette.window)
            .environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true)
          let r = ImageRenderer(content: v); r.scale = 1
          return r.nsImage?.tiffRepresentation
        }
        let closed = try expectNotNil(png(nil), "Bild der geschlossenen Ansicht")
        // Gegenprobe: gleiche Eingabe = gleiches Bild, unbekannte Zeile öffnet nichts – sonst beweist der Vergleich unten nichts.
        try expect(png(nil) == closed, "Bild nicht stabil")
        try expect(png("gibt-es-nicht") == closed, "eine unbekannte Zeile darf nichts öffnen")
        for id in ["obsidian", "shares", "cal-apple", "reminders", "music", "mail-apple", "notion", "microsoft", "hermes", "webhooks", "telegram",
                   "applenotes", "shortcuts", "catalog-github", "mcp", "mcp-servers"] {
          let open = try expectNotNil(png(id), "Bild für \(id)")
          try expect(open != closed, "Einrichtung „\(id)“ öffnet sich im neuen Ort nicht")
        }
        }
      },
    ]
  }
}

extension PaletteLogic.Action {
  func isExtensions(_ tab: ExtensionTab, _ mode: SkillsMode?) -> Bool {
    if case .extensions(let t, let m) = self { return t == tab && m == mode }
    return false
  }
}

extension CoreServices {
  /// Nur für die Prüfungen: legt einen eigenen Skill an (Kern-Weg `addSkillMod`).
  @discardableResult func createSkillModSync(_ name: String, _ command: String) -> ToolResult<ModInfo> {
    addSkillMod(name: name, command: command, prompt: "Schritte:\n1. Eins", tools: [])
  }
}
