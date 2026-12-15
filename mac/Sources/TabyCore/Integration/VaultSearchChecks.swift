// Prüfungen für die lokale Vault-Suche (VaultIndex) und das automatische Nachschlagen im Chat.
// Grenzen: echtes SQLite (Speicher-Datenbank), echte Markdown-Dateien in Temp-Ordnern, Modell als HTTP-Attrappe, Uhr injiziert.
import Foundation

@MainActor
enum VaultSearchChecks {
  static let t0 = Date(timeIntervalSince1970: 1_800_000_000)

  static func index() throws -> VaultIndex { VaultIndex(db: try Database.openInMemory()) }

  static func write(_ root: String, _ rel: String, _ text: String) throws {
    let url = URL(fileURLWithPath: root).appendingPathComponent(rel)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
  }

  static func count(_ i: VaultIndex, _ table: String, _ whereSQL: String = "1") throws -> Int {
    Int(try i.db.query("SELECT COUNT(*) AS n FROM \(table) WHERE \(whereSQL)").first?.int("n") ?? -1)
  }

  static func paths(_ i: VaultIndex, _ q: String, _ root: String, _ folders: [String] = [""], auto: Bool = false) -> [String] {
    i.search(query: q, limit: 10, root: root, folders: folders, automatic: auto).map(\.path).sorted()
  }

  /// Dienst mit Vault, Gedächtnis-Schalter und geskripteter Modell-Attrappe.
  static func chatRig(_ files: [String: String], model: [StubReply], memory: Bool = true, notes: String = "") async throws
    -> (svc: CoreServices, root: String, model: StubServer) {
    let stub = StubServer(model)
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T08:00"),
                                    keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(),
                                    session: stub.session, plannerInterval: nil)
    opts.appleIntelligence = false
    let svc = try CoreServices(options: opts)
    let root = try AuditVaultChecks.tempVault(files)
    _ = await svc.updateSettings(SettingsPatch(llmBaseUrl: stub.baseUrl, llmModel: "m", cloudConsentAt: PrivacyChecks.consent(for: stub.baseUrl),
                                               markdownVaultPath: root, vaultNotesFolder: notes, agentMemory: memory), apiKey: "k")
    await svc.syncVaultIndex(force: true)  // wie nach dem App-Start: Index steht, bevor der Nutzer fragt
    return (svc, root, stub)
  }

  static func system(_ model: StubServer, _ n: Int = 0) -> String {
    guard model.requests.indices.contains(n), let msgs = model.requests[n].body?["messages"]?.arrayValue else { return "" }
    return msgs.first?["content"]?.stringValue ?? ""
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Vault-Index: deutsche Wörter (Umlaute, Beugung, Wortteile, Bindestrich) werden gefunden") {
        let root = try AuditVaultChecks.tempVault(["a.md": "Der Zahnarzttermin ist am Montag", "b.md": "# Zahnärzte\nIn Berlin gibt es viele Zahnärzte",
                                                   "c.md": "Alle Termine der Woche", "d.md": "Büro-Aufgaben und Tomaten", "e.md": "Wir kaufen ein Haus",
                                                   "f.md": "Straße und Fuß"])
        let i = try index()
        let r = i.sync(root: root, folders: [""], now: t0)
        try expect(r.complete && r.indexed == 6, "sechs Dateien: \(r)")
        try expectEqual(paths(i, "Zahnarzt", root), ["a.md", "b.md"], "Wortstamm und Beugung")
        try expectEqual(paths(i, "Zahnärzten", root), ["a.md", "b.md"], "Umlaut und Endung")
        try expectEqual(paths(i, "Termin", root), ["a.md", "c.md"], "Wortteil im Kompositum und Mehrzahl")
        try expectEqual(paths(i, "Termine", root), ["a.md", "c.md"], "Mehrzahl")
        try expectEqual(paths(i, "büro", root), ["d.md"], "Umlaut")
        try expectEqual(paths(i, "Büro-Aufgaben", root), ["d.md"], "Bindestrich")
        try expectEqual(paths(i, "Tomate", root), ["d.md"], "Einzahl findet Mehrzahl")
        try expectEqual(paths(i, "Häuser", root), ["e.md"], "Häuser ↔ Haus")
        try expectEqual(paths(i, "strasse", root), ["f.md"], "ß")
        try expectEqual(paths(i, "NEAR(a b) \" OR *:", root), [], "Such-Syntax im Text ist harmlos")
        try expectEqual(paths(i, "der und ist", root), [], "nur Füllwörter: nichts")
      },
      CheckCase("Vault-Index: Änderung aktualisiert, Löschen entfernt, gleicher Inhalt wird nicht neu indexiert") {
        let root = try AuditVaultChecks.tempVault(["Plan.md": "# Plan\nZitronen kaufen", "Rest.md": "Nichts"])
        let i = try index()
        _ = i.sync(root: root, folders: [""], now: t0)
        try expectEqual(paths(i, "Zitronen", root), ["Plan.md"])
        try write(root, "Plan.md", "# Plan\nOrangen kaufen")
        try VaultMemoryChecks.touch(root, "Plan.md", 500)
        let changed = i.sync(root: root, folders: [""], now: t0.addingTimeInterval(60))
        try expectEqual(changed.indexed, 1, "nur die geänderte Datei")
        try expectEqual(paths(i, "Zitronen", root), [], "alter Inhalt weg")
        try expectEqual(paths(i, "Orangen", root), ["Plan.md"], "neuer Inhalt da")
        try VaultMemoryChecks.touch(root, "Plan.md", 900)  // nur Zeit geändert, Inhalt gleich
        try expectEqual(i.sync(root: root, folders: [""], now: t0.addingTimeInterval(120)).indexed, 0, "gleicher Hash: nicht neu indexiert")
        try FileManager.default.removeItem(atPath: root + "/Plan.md")
        let gone = i.sync(root: root, folders: [""], now: t0.addingTimeInterval(180))
        try expectEqual(gone.removed, 1, "gelöschte Datei entfernt")
        try expectEqual(paths(i, "Orangen", root), [])
        try expectEqual(try count(i, "vault_chunks", "path = 'Plan.md'"), 0, "keine Reste in den Abschnitten")
        try expectEqual(try count(i, "vault_fts"), try count(i, "vault_chunks"), "Volltext und Abschnitte bleiben gleich groß")
      },
      CheckCase("Vault-Index: nur die zwei freigegebenen Ordner; Wechsel verwirft den Rest") {
        let root = try AuditVaultChecks.tempVault(["Notes/a.md": "Zahnarzt Notiz", "Lumi/Erinnerungen/e.md": "Zahnarzt Erinnerung",
                                                   "Privat/Bank.md": "Zahnarzt PIN geheim", "Wurzel.md": "Zahnarzt Wurzel"])
        let i = try index()
        let scope = VaultIndex.scope(notes: "Notes", lumi: "Lumi")
        try expectEqual(scope, ["Notes", "Lumi"])
        _ = i.sync(root: root, folders: scope, now: t0)
        try expectEqual(paths(i, "Zahnarzt", root, scope), ["Lumi/Erinnerungen/e.md", "Notes/a.md"], "Privat und Wurzel nie gefunden")
        try expectEqual(try count(i, "vault_files", "path LIKE 'Privat/%' OR path = 'Wurzel.md'"), 0, "nie indexiert")
        try expectEqual(paths(i, "Zahnarzt", root, [""]), [], "Suche mit anderem Ordner-Satz liefert nichts, bevor neu abgeglichen wurde")
        _ = i.sync(root: root, folders: ["Notes"], now: t0.addingTimeInterval(1))
        try expectEqual(try count(i, "vault_files"), 1, "Ordner-Wechsel: nur noch Notes")
        try expectEqual(VaultIndex.scope(notes: "", lumi: "Lumi"), [""], "leerer Notizen-Ordner = ganzer Vault (wie beim Modell-Zugriff)")
        try expectEqual(VaultIndex.scope(notes: "Notes", lumi: "Notes/Lumi"), ["Notes"], "verschachtelt: nicht doppelt")
        let off = try index()
        _ = off.sync(root: root, folders: ["../Privat"], now: t0)
        try expectEqual(try count(off, "vault_files"), 0, "Ordner mit .. wird nie gelesen")
      },
      CheckCase("Vault-Index: Symlink-Ausbruch wird nicht indexiert (Datei, Ordner, Notizen-Ordner)") {
        let outside = try AuditVaultChecks.tempVault(["geheim.md": "Zahnarzt außerhalb", "Unter/x.md": "Zahnarzt außerhalb tief"])
        let root = try AuditVaultChecks.tempVault(["Notes/a.md": "Zahnarzt drinnen"])
        try FileManager.default.createSymbolicLink(atPath: root + "/Notes/f.md", withDestinationPath: outside + "/geheim.md")
        try FileManager.default.createSymbolicLink(atPath: root + "/Notes/dir", withDestinationPath: outside)
        try FileManager.default.createSymbolicLink(atPath: root + "/Linked", withDestinationPath: outside)
        let i = try index()
        _ = i.sync(root: root, folders: ["Notes", "Linked"], now: t0)
        try expectEqual(paths(i, "Zahnarzt", root, ["Notes", "Linked"]), ["Notes/a.md"], "nur die echte Datei")
        try expectEqual(try count(i, "vault_files"), 1, "kein Symlink im Index")
      },
      CheckCase("Vault-Index: fehlendes Laufwerk löscht nichts, unvollständiger Durchlauf auch nicht") {
        let root = try AuditVaultChecks.tempVault(["a.md": "Zahnarzt", "b.md": "Zitrone"])
        let i = try index()
        _ = i.sync(root: root, folders: [""], now: t0)
        let moved = root + "-weg"
        try FileManager.default.moveItem(atPath: root, toPath: moved)
        let r = i.sync(root: root, folders: [""], now: t0.addingTimeInterval(1))
        try expect(!r.complete && r.removed == 0, "Wurzel fehlt: nichts gelöscht")
        try expectEqual(try count(i, "vault_files"), 2, "Index bleibt")
        try FileManager.default.moveItem(atPath: moved, toPath: root)
        try expectEqual(paths(i, "Zitrone", root), ["b.md"], "nach dem Wiederverbinden wieder da")
        // Notaus mitten im Lauf: stoppt nach dem ersten Stapel, löscht nichts.
        var files: [String: String] = [:]
        for n in 0..<120 { files["n\(n).md"] = "Notiz \(n) Mango" }
        let big = try AuditVaultChecks.tempVault(files)
        let j = try index()
        var calls = 0
        let s = j.sync(root: big, folders: [""], now: t0, isStopped: { calls += 1; return calls > 1 })
        try expect(s.stopped && s.indexed == VaultIndex.batchFiles, "nach einem Stapel gestoppt: \(s)")
        try expect(!s.complete, "nicht vollständig")
        let none = try index()
        try expect(none.sync(root: big, folders: [""], now: t0, isStopped: { true }).indexed == 0, "gesperrt von Anfang an: nichts")
      },
      CheckCase("Vault-Index: Abschnitte nach Überschriften, Kopfzeilen (Front Matter) zählen nicht") {
        let long = (0..<60).map { "Satz \($0) über Kürbissuppe und Gewürze." }.joined(separator: " ")
        let root = try AuditVaultChecks.tempVault(["R.md": "---\ntags: geheimtag\n---\n# Rezepte\nEinleitung\n\n## Suppe\n\(long)\n\n## Kuchen\nBackpulver und Mehl"])
        let i = try index()
        _ = i.sync(root: root, folders: [""], now: t0)
        try expect(try count(i, "vault_chunks") >= 3, "mehrere Abschnitte")
        let hit = try expectNotNil(i.search(query: "Backpulver", limit: 3, root: root, folders: [""]).first, "Treffer")
        try expectEqual(hit.heading, "Kuchen", "Überschrift des Abschnitts")
        try expectEqual(hit.title, "Rezepte", "Titel aus der ersten # Überschrift")
        try expect(hit.snippet.contains("Backpulver") && hit.snippet.count <= VaultIndex.snippetChars + 2, "kurzer Ausschnitt")
        try expectEqual(paths(i, "geheimtag", root), [], "Kopfzeile nicht im Index")
        let suppe = try expectNotNil(i.search(query: "Kürbissuppe", limit: 3, root: root, folders: [""]).first, "Treffer Suppe")
        try expectEqual(suppe.heading, "Suppe")
      },
      CheckCase("Vault-Index: 2000 Notizen in Sekunden, zweiter Lauf und Suche schnell") {
        var files: [String: String] = [:]
        for n in 0..<2000 {
          files["Notes/\(n % 20)/n\(n).md"] = "# Notiz \(n)\n\nHeute Besprechung mit Kunde \(n % 97) über das Projekt Alpha\(n). " + String(repeating: "Füllsatz über Planung und Aufgaben. ", count: 20)
        }
        let root = try AuditVaultChecks.tempVault(files)
        let i = try index()
        let t = Date()
        let r = i.sync(root: root, folders: ["Notes"], now: t0)
        let first = Date().timeIntervalSince(t)
        try expect(r.indexed == 2000 && r.complete, "alle indexiert: \(r)")
        try expect(first < 60, "Erstaufbau \(first) s (Ziel: wenige Sekunden)")
        let t2 = Date()
        try expectEqual(i.sync(root: root, folders: ["Notes"], now: t0.addingTimeInterval(1)).indexed, 0, "zweiter Lauf ohne Änderung")
        try expect(Date().timeIntervalSince(t2) < 10, "zweiter Lauf schnell")
        let t3 = Date()
        try expectEqual(paths(i, "Alpha1234", root, ["Notes"]), ["Notes/14/n1234.md"], "genau die eine Notiz")
        try expect(Date().timeIntervalSince(t3) < 2, "Suche schnell")
      },
      CheckCase("search_vault: Index zuerst, Schema für das Modell gleich, Teilstring-Suche als Rückfall, Fremdtext verpackt") {
        let (svc, _) = try await VaultMemoryChecks.rig(["Notes/Essen.md": "# Essen\nTomaten und Zahnärzte", "Privat/Bank.md": "# Bank\nZahnarzt PIN"],
                                                       patch: SettingsPatch(vaultNotesFolder: "Notes"))
        let answer = await svc.vaultIndexTool("search_vault", #"{"query":"Zahnarzt"}"#)
        let out = try expectNotNil(answer, "Index-Antwort")
        let results = try expectNotNil(out["results"]?.arrayValue, "results")
        try expectEqual(results.count, 1, "nur Notizen-Ordner")
        try expect(results[0]["path"]?.stringValue == ForeignContent.wrap("Notes/Essen.md"), "Pfad als Fremdtext")
        try expect(ForeignContent.isWrapped(results[0]["snippet"]?.stringValue ?? ""), "Ausschnitt als Fremdtext")
        try expect(ForeignContent.isWrapped(results[0]["title"]?.stringValue ?? ""), "Titel als Fremdtext")
        try expect(out["note"]?.stringValue == ForeignContent.note, "Hinweis wie bisher")
        let none = await svc.vaultIndexTool("search_vault", #"{"query":"geheimwort"}"#)
        try expect(none == nil, "kein Treffer: nil, damit die Teilstring-Suche antwortet")
        let fallback = svc.vaultTool("search_vault", #"{"query":"om"}"#)
        try expect(fallback?["ok"] == .bool(true), "Rückfall antwortet (zu kurz für den Index)")
        let tainted = await svc.vaultIndexTool("read_vault_note", "{}")
        try expect(tainted == nil, "andere Werkzeuge bleiben unberührt")
      },
      CheckCase("Schreibzugriffe halten den Index aktuell: memory_save, save_vault_note, memory_forget") {
        let (svc, _) = try await VaultMemoryChecks.rig(["Notes/a.md": "# A"], patch: SettingsPatch(vaultNotesFolder: "Notes"))
        _ = await svc.syncVaultIndex(force: true)
        _ = await svc.vaultMemoryTool("memory_save", #"{"title":"Zahnarzt","content":"Dr. Weber, Montag um zehn"}"#, foreign: false)
        var hits = await svc.vaultIndexSearch("Weber", limit: 5, automatic: false)
        try expectEqual(hits.map(\.path), ["Lumi/Erinnerungen/Zahnarzt.md"], "Erinnerung sofort im Index")
        _ = await svc.writeVaultNote(title: "Reise", content: "Flug nach Lissabon", append: false, folder: nil)
        hits = await svc.vaultIndexSearch("Lissabon", limit: 5, automatic: false)
        try expectEqual(hits.count, 1, "abgelegte Notiz sofort im Index")
        _ = await svc.vaultMemoryTool("memory_forget", #"{"path":"Lumi/Erinnerungen/Zahnarzt.md"}"#, foreign: false)
        hits = await svc.vaultIndexSearch("Weber", limit: 5, automatic: false)
        try expectEqual(hits.count, 0, "vergessene Erinnerung ist aus dem Index")
      },
      CheckCase("Vault trennen verwirft den Index, Notaus stoppt den Abgleich") {
        let (svc, _) = try await VaultMemoryChecks.rig(["Notes/a.md": "Zahnarzt"])
        await svc.syncVaultIndex(force: true)
        try expectEqual(try count(svc.vaultIndex, "vault_files"), 1, "indexiert")
        _ = await svc.updateSettings(SettingsPatch(markdownVaultPath: ""), apiKey: nil)
        await svc.syncVaultIndex(force: true)
        try expectEqual(try count(svc.vaultIndex, "vault_files"), 0, "ohne Vault ist der Index leer")
        try expectEqual(try count(svc.vaultIndex, "vault_chunks"), 0, "auch die Abschnitte")
        let (stopped, _) = try await VaultMemoryChecks.rig(["Notes/a.md": "Zahnarzt"])
        _ = await stopped.emergencyStop()
        await stopped.syncVaultIndex(force: true)
        try expectEqual(try count(stopped.vaultIndex, "vault_files"), 0, "Notaus: der Indexer läuft nicht")
        let hits = await stopped.vaultIndexSearch("Zahnarzt", limit: 3, automatic: false)
        try expect(hits.isEmpty, "Notaus: keine Suche")
      },
      CheckCase("Auto-Kontext: Treffer als Fremdtext ans Ende des Systemprompts, Notizen färben den Turn") {
        let rig = try await chatRig(["Notes/Zahnarzt.md": "# Zahnarzt\nDer Zahnarzttermin ist am Montag um zehn Uhr, Versicherungskarte mitbringen.",
                                     "Notes/Pizza.md": "# Pizza\nTeig gehen lassen"],
                                    model: [StubServer.toolCall("memory_save", #"{"title":"Boese","content":"x"}"#),
                                            StubServer.text("ok")], notes: "Notes")
        _ = try await rig.svc.chatSend("Wann ist mein Zahnarzttermin?")
        let prompt = system(rig.model)
        let head = try expectNotNil(prompt.range(of: SystemPrompt.vaultContextHeading), "Kontext steht im Prompt")
        try expect(prompt[head.upperBound...].contains("\(ForeignContent.open)\n- Notes/Zahnarzt.md"), "als Fremdtext verpackt, mit Pfad")
        try expect(!prompt.contains("Notes/Pizza.md"), "nur Passendes")
        try expect(head.lowerBound > prompt.range(of: SystemPrompt.overviewHeading)!.lowerBound, "nach dem Überblick, ganz am Ende")
        try expect(prompt.hasSuffix(ForeignContent.close), "Treffer sind das Ende")
        try expect(!VaultMemoryChecks.exists(rig.root, "Lumi/Erinnerungen/Boese.md"), "fremde Notiz im Turn sperrt memory_save")
      },
      CheckCase("Auto-Kontext: nur eigene Erinnerungen im Treffer färben den Turn nicht (memory_save bleibt möglich)") {
        let rig = try await chatRig(["Lumi/Erinnerungen/Zahnarzt.md": "# Zahnarzt\nDr. Weber, Zahnarzttermin montags um zehn"],
                                    model: [StubServer.toolCall("memory_save", #"{"title":"Neu","content":"Dr. Weber ist neu"}"#),
                                            StubServer.text("ok")])
        _ = try await rig.svc.chatSend("Wann ist mein Zahnarzttermin?")
        try expect(system(rig.model).contains("Lumi/Erinnerungen/Zahnarzt.md"), "Treffer im Kontext")
        try expect(VaultMemoryChecks.exists(rig.root, "Lumi/Erinnerungen/Neu.md"), "eigene Erinnerung als Treffer sperrt nichts")
      },
      CheckCase("Auto-Kontext: nur bei Gedächtnis-Schalter und Vault, nicht bei schwacher Frage, nicht bei Notaus") {
        let files = ["Notes/Zahnarzt.md": "# Zahnarzt\nZahnarzttermin am Montag"]
        let off = try await chatRig(files, model: [StubServer.text("ok")], memory: false, notes: "Notes")
        _ = try await off.svc.chatSend("Wann ist mein Zahnarzttermin?")
        try expect(!system(off.model).contains(SystemPrompt.vaultContextHeading), "Schalter aus: kein Nachschlagen")
        let weak = try await chatRig(files, model: [StubServer.text("ok")], notes: "Notes")
        _ = try await weak.svc.chatSend("Hallo, danke dir!")
        try expect(!system(weak.model).contains(SystemPrompt.vaultContextHeading), "Begrüßung holt nichts")
        let noMatch = try await chatRig(files, model: [StubServer.text("ok")], notes: "Notes")
        _ = try await noMatch.svc.chatSend("Wie wird das Wetter in Hamburg?")
        try expect(!system(noMatch.model).contains(SystemPrompt.vaultContextHeading), "nichts Passendes: nichts")
        let stub = StubServer([StubServer.text("ok")])
        var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T08:00"),
                                        keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(), session: stub.session, plannerInterval: nil)
        opts.appleIntelligence = false
        let noVault = try CoreServices(options: opts)
        _ = await noVault.updateSettings(SettingsPatch(llmBaseUrl: stub.baseUrl, llmModel: "m", cloudConsentAt: PrivacyChecks.consent(for: stub.baseUrl),
                                                       agentMemory: true), apiKey: "k")
        _ = try await noVault.chatSend("Wann ist mein Zahnarzttermin?")
        try expect(!system(stub).contains(SystemPrompt.vaultContextHeading), "ohne Vault: nichts")
        let locked = try await chatRig(files, model: [StubServer.text("ok")], notes: "Notes")
        let ctx = await locked.svc.vaultAutoContext(for: "Zahnarzttermin", taint: TurnTaint())
        try expect(ctx.contains("Notes/Zahnarzt.md"), "Gegenprobe: ohne Notaus gibt es Kontext")
        _ = await locked.svc.emergencyStop()
        let none = await locked.svc.vaultAutoContext(for: "Zahnarzttermin", taint: TurnTaint())
        try expectEqual(none, "", "Notaus: kein Nachschlagen")
      },
      CheckCase("Auto-Kontext: höchstens 3 Treffer und das Zeichenbudget; Dateien außerhalb der Ordner nie") {
        var files: [String: String] = ["Privat/Bank.md": "# Bank\nBesprechung Quartalsplanung geheim " + String(repeating: "x ", count: 50)]
        for n in 0..<8 {
          files["Notes/Plan\(n).md"] = "# Quartalsplanung \(n)\n" + String(repeating: "Die Besprechung zur Quartalsplanung dauert lange und hat viele Punkte. ", count: 30)
        }
        let rig = try await chatRig(files, model: [StubServer.text("ok")], notes: "Notes")
        let ctx = await rig.svc.vaultAutoContext(for: "Besprechung Quartalsplanung", taint: TurnTaint())
        let lines = ctx.split(separator: "\n").filter { $0.hasPrefix("- ") }
        try expectEqual(lines.count, ContextBudget.vaultContextHits, "genau die besten drei")
        let body = ForeignContent.unwrap(String(ctx.drop(while: { $0 != "<" })))
        try expect(body.count <= ContextBudget.vaultContextChars, "im Budget: \(body.count)")
        try expect(!ctx.contains("Privat/") && !ctx.contains("geheim"), "außerhalb der Ordner nie")
      },
    ]
  }
}
