// Prüfungen für Hermes verbinden und den MCP-Dienste-Katalog.
import Foundation

enum ConnectionHubChecks {
  static let cmd = "/Applications/Lumi.app/Contents/MacOS/lumi-mcp"

  static let cases: [CheckCase] = [
    CheckCase("Hermes: leere Datei bekommt mcp_servers mit lumi") {
      let out = try HermesConnector.connect("", command: cmd, readOnly: false)
      try expectEqual(out, "mcp_servers:\n  lumi:\n    command: \"\(cmd)\"\n    args: []\n    enabled: true\n    timeout: 60\n")
      try expect(HermesConnector.isConnected(out))
      try expectEqual(HermesConnector.disconnect(out), "mcp_servers:\n")
    },
    CheckCase("Hermes: ohne mcp_servers wird angehängt, Rest und Kommentare bleiben") {
      let yaml = "# meine Einstellungen\nmodel: x\n\n# Ende\n"
      let out = try HermesConnector.connect(yaml, command: cmd, readOnly: false)
      try expect(out.hasPrefix(yaml.trimmingCharacters(in: .newlines) + "\n\nmcp_servers:\n  lumi:"), out)
      try expectEqual(HermesConnector.disconnect(out), yaml.trimmingCharacters(in: .newlines) + "\n\nmcp_servers:\n")
    },
    CheckCase("Hermes: andere Server bleiben, lumi kommt ans Ende des Abschnitts") {
      let yaml = "model: x\nmcp_servers:\n  # Dateien\n  fs:\n    command: npx\n    args: [\"-y\", \"fs\"]\n\n# danach\nlogging: debug\n"
      let out = try HermesConnector.connect(yaml, command: cmd, readOnly: false)
      let expected = "model: x\nmcp_servers:\n  # Dateien\n  fs:\n    command: npx\n    args: [\"-y\", \"fs\"]\n  lumi:\n    command: \"\(cmd)\"\n    args: []\n    enabled: true\n    timeout: 60\n\n# danach\nlogging: debug\n"
      try expectEqual(out, expected)
      try expectEqual(HermesConnector.disconnect(out), yaml, "Entfernen stellt den Rest unverändert her")
    },
    CheckCase("Hermes: vorhandener lumi-Block wird ersetzt, Nachbarn bleiben") {
      let yaml = "mcp_servers:\n  lumi:\n    command: \"/alt\"\n    args: [\"x\"]\n    env:\n      A: b\n  # zwischen\n  other:\n    command: foo\nnext: 1\n"
      let out = try HermesConnector.connect(yaml, command: cmd, readOnly: true)
      try expect(out.contains("command: \"\(cmd)\""))
      try expect(!out.contains("/alt") && !out.contains("env:"))
      try expect(out.contains("  # zwischen\n  other:\n    command: foo\nnext: 1\n"))
      try expect(out.contains("include: [") && HermesConnector.isReadOnly(out))
      try expectEqual(out.components(separatedBy: "lumi:").count, 2, "genau ein lumi-Block")
      let again = try HermesConnector.connect(out, command: cmd, readOnly: true)
      try expectEqual(again, out, "zweites Verbinden ändert nichts")
    },
    CheckCase("Hermes: Einrückung mit vier Leerzeichen und mcp_servers: {}") {
      let four = "mcp_servers:\n    a:\n        command: x\n"
      let out = try HermesConnector.connect(four, command: cmd, readOnly: false)
      try expect(out.contains("\n    lumi:\n        command:"), out)
      let empty = try HermesConnector.connect("mcp_servers: {}\nx: 1\n", command: cmd, readOnly: false)
      try expect(empty.hasPrefix("mcp_servers:\n  lumi:") && empty.hasSuffix("x: 1\n"), empty)
      do {
        _ = try HermesConnector.connect("mcp_servers: {a: 1}\n", command: cmd, readOnly: false)
        try expect(false, "Inline-Liste hätte abgelehnt werden müssen")
      } catch let e as HermesConnector.Failure { try expectEqual(e, .inlineMcpServers) }
    },
    CheckCase("Hermes: {} mit Kommentar, Kommentar im Block, CRLF, Anführungszeichen") {
      let c = try HermesConnector.connect("mcp_servers: {}  # meine\nx: 1\n", command: cmd, readOnly: false)
      try expect(c.hasPrefix("mcp_servers:  # meine\n  lumi:") && !c.contains("{}"), c)
      let withComment = "mcp_servers:\n  lumi:\n    command: \"/alt\"\n# Kommentar\n    args: []\n  other:\n    command: x\n"
      let r = try HermesConnector.connect(withComment, command: cmd, readOnly: false)
      try expect(!r.contains("/alt") && !r.contains("args: []\n    args") && r.contains("  other:\n    command: x\n"), r)
      let crlf = "model: x\r\nmcp_servers:\r\n  a:\r\n    command: y\r\n"
      let out = try HermesConnector.connect(crlf, command: cmd, readOnly: false)
      try expect(out.contains("\r\n") && !out.replacingOccurrences(of: "\r\n", with: "").contains("\n"), "nur CRLF")
      try expect(HermesConnector.isConnected(out))
      try expectEqual(HermesConnector.disconnect(out), crlf)
      try expect(HermesConnector.isConnected("mcp_servers:\n  \"lumi\":\n    command: x\n"), "in Anführungszeichen")
    },
    CheckCase("Hermes: Sicherung bleibt das Original, Rechte werden übernommen, Symlink wird durchgeschrieben") {
      let dir = NSTemporaryDirectory() + "lumi-hermes-" + UUID().uuidString
      try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(atPath: dir) }
      let real = dir + "/real.yaml", link = dir + "/config.yaml"
      try "model: x\n".write(toFile: real, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: real)
      try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: real)
      try HermesConnector.connect(configPath: link, command: cmd, readOnly: false)
      try HermesConnector.disconnect(configPath: link)
      try HermesConnector.connect(configPath: link, command: cmd, readOnly: true)
      try expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link)) == real, "Link bleibt")
      try expect(HermesConnector.status(configPath: real).connected, "Ziel beschrieben")
      try expectEqual(try String(contentsOfFile: real + ".lumi-bak", encoding: .utf8), "model: x\n", "Sicherung = Original")
      let perm = { (p: String) in (try FileManager.default.attributesOfItem(atPath: p)[.posixPermissions] as? NSNumber)?.intValue }
      try expectEqual(try perm(real), 0o600, "Rechte Datei")
      try expectEqual(try perm(real + ".lumi-bak"), 0o600, "Rechte Sicherung")
    },
    CheckCase("MCP-Geheimnisse: fremde Konten werden nicht gelesen oder gelöscht, mehr Namen gelten als geheim") {
      let c = MCPServerConfig(id: "s1", name: "S", command: "/bin/echo", args: [], secretEnv: ["X": "llm-api-key"])
      do { _ = try MCPSecrets.resolve(c); try expect(false, "fremdes Konto gelesen") } catch is MCPClientError {}
      try expect(!MCPSecrets.owns(c, "llm-api-key") && MCPSecrets.owns(c, "mcp-s1-X") && !MCPSecrets.owns(c, "mcp-s10-X"))
      for n in ["DB_PASSWORD", "PASS", "AUTH_HEADER", "CREDENTIALS", "SESSION_COOKIE", "api_key"] { try expect(MCPSecrets.looksSecret(n), n) }
      try expect(!MCPSecrets.looksSecret("HA_URL"))
    },
    CheckCase("Hermes: Entfernen ohne lumi lässt alles gleich; nur-lesen-Liste ist nicht leer") {
      let yaml = "a: 1\nmcp_servers:\n  x:\n    command: y\n"
      try expectEqual(HermesConnector.disconnect(yaml), yaml)
      try expect(!HermesConnector.isConnected(yaml))
      try expect(HermesConnector.readOnlyTools.contains("list_tasks"), "\(HermesConnector.readOnlyTools)")
      try expect(!HermesConnector.readOnlyTools.contains("add_task"))
    },
    CheckCase("Hermes: Datei mit Sicherung, atomar; erkennt HERMES_HOME und PATH") {
      let dir = NSTemporaryDirectory() + "lumi-hermes-" + UUID().uuidString
      try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(atPath: dir) }
      let path = dir + "/config.yaml"
      try "model: x\n".write(toFile: path, atomically: true, encoding: .utf8)
      try HermesConnector.connect(configPath: path, command: cmd, readOnly: false)
      try expectEqual(try String(contentsOfFile: HermesConnector.backupPath(path), encoding: .utf8), "model: x\n")
      try expect(HermesConnector.status(configPath: path).connected)
      try HermesConnector.disconnect(configPath: path)
      try expect(!HermesConnector.status(configPath: path).connected)
      let d = HermesConnector.detect(env: ["HERMES_HOME": dir, "PATH": "/usr/bin"], home: "/h", exists: { $0 == path || $0 == "/usr/bin/hermes" })
      try expectEqual(d, HermesConnector.Detection(configPath: path, configExists: true, binaryPath: "/usr/bin/hermes"))
      let none = HermesConnector.detect(env: [:], home: "/h", exists: { _ in false })
      try expect(!none.found)
      let bin = HermesConnector.detect(env: [:], home: "/h", exists: { $0 == "/h/.local/bin/hermes" })
      try expectEqual(bin.configPath, "/h/.hermes/config.yaml")
    },
    CheckCase("Hermes: Test mit Zeitlimit zeigt Ausgabe und Exit-Code") {
      let dir = NSTemporaryDirectory() + "lumi-hermes-" + UUID().uuidString
      try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(atPath: dir) }
      let ok = dir + "/hermes"
      try "#!/bin/sh\necho \"args: $@\"\nexit 3\n".write(toFile: ok, atomically: true, encoding: .utf8)
      let slow = dir + "/slow"
      try "#!/bin/sh\nexec sleep 30\n".write(toFile: slow, atomically: true, encoding: .utf8)
      for p in [ok, slow] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p) }
      let r = await HermesConnector.test(binary: ok, timeout: 5)
      try expectEqual(r, HermesConnector.TestResult(output: "args: mcp test lumi", exitCode: 3))
      let t = await HermesConnector.test(binary: slow, timeout: 0.5)
      try expectEqual(t.exitCode, nil, t.output)
    },
    CheckCase("Katalog: eindeutige IDs, Befehle ohne Leerzeichen, Token über Umgebung") {
      let ids = MCPCatalog.entries.map(\.id)
      try expectEqual(Set(ids).count, ids.count, "doppelte ID")
      for e in MCPCatalog.entries {
        let parts = [e.command] + e.args + e.readOnlyArgs
        try expect(parts.allSatisfy { !$0.isEmpty && $0.rangeOfCharacter(from: .whitespacesAndNewlines) == nil && !$0.contains(";") && !$0.contains("|") },
                   "\(e.id): Leerzeichen oder Shell-Zeichen")
        try expect(!e.command.contains("/"), "\(e.id): nur der Programmname")
        try expect(!e.installHint.isEmpty && !e.summary.isEmpty)
        for v in e.env { try expect(v.name == v.name.uppercased() && !v.name.contains(" ")) }
      }
      try expectEqual(Set(ids), ["github", "gitea", "todoist", "homeassistant", "linear"])
    },
    CheckCase("Katalog: Konfiguration nur lesen, mit Werten, Linear ohne Token") {
      let gh = MCPCatalog.config(MCPCatalog.entry("github")!, values: ["GITHUB_PERSONAL_ACCESS_TOKEN": " abc "])
      try expectEqual(gh.command, "/usr/bin/env")
      try expectEqual(gh.args, ["github-mcp-server", "stdio", "--read-only"])
      try expectEqual(gh.secretEnv, ["GITHUB_PERSONAL_ACCESS_TOKEN": "mcp-catalog-github-GITHUB_PERSONAL_ACCESS_TOKEN"])
      try expect(!gh.allowWrite && MCPCatalog.isReadOnly(gh) && gh.id == "catalog-github")
      let rw = MCPCatalog.config(MCPCatalog.entry("github")!, readOnly: false)
      try expect(rw.allowWrite && !rw.args.contains("--read-only"))
      let lin = MCPCatalog.config(MCPCatalog.entry("linear")!)
      try expectEqual(lin.args, ["npx", "-y", "mcp-remote@0.16.7", "https://mcp.linear.app/sse"])
      try expect(MCPCatalog.isInstalled(MCPCatalog.entry("linear")!, home: "/h", exists: { $0 == "/opt/homebrew/bin/npx" }))
      try expect(!MCPCatalog.isInstalled(MCPCatalog.entry("linear")!, home: "/h", exists: { _ in false }))
    },
    CheckCase("MCP-Geheimnisse: Katalog legt nie ein Geheimnis in args, Start gibt den Wert in die Umgebung") {
      let gitea = MCPCatalog.entry("gitea")!
      let values = ["GITEA_HOST": "https://git.example", "GITEA_ACCESS_TOKEN": "tok-SECRET-123"]
      try MCPCatalog.storeSecrets(gitea, values: values)
      let c = MCPCatalog.config(gitea, values: values)
      try expect(!c.args.joined().contains("tok-SECRET-123"), "Geheimnis in args")
      try expect(c.args.contains("GITEA_HOST=https://git.example"), "offener Wert bleibt")
      for e in MCPCatalog.entries {
        let cfg = MCPCatalog.config(e, values: Dictionary(uniqueKeysWithValues: e.env.map { ($0.name, "wert-xyz") }))
        for v in e.env where v.secret { try expect(!cfg.args.contains { $0.contains(v.name + "=") }, "\(e.id): \(v.name) in args") }
      }
      let env = try MCPSecrets.resolve(c)
      try expectEqual(env, ["GITEA_ACCESS_TOKEN": "tok-SECRET-123"])
      // Echter Kurzprozess: die Umgebung des Kindes enthält den Wert.
      let p = Process(), out = Pipe()
      p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.standardOutput = out
      p.environment = MCPProcessTransport.environment.merging(env) { _, n in n }
      try p.run(); p.waitUntilExit()
      try expect(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).contains("GITEA_ACCESS_TOKEN=tok-SECRET-123"))
    },
    CheckCase("MCP-Geheimnisse: fehlender Wert verhindert den Start mit deutscher Meldung") {
      let c = MCPServerConfig(id: "x1", name: "GitHub", command: "/usr/bin/env", secretEnv: ["T": "mcp-x1-T-fehlt"])
      do { _ = try MCPSecrets.resolve(c); try expect(false, "kein Fehler") } catch let e as MCPClientError {
        try expectEqual(e.errorDescription, "Zugangscode für GitHub fehlt – in Verbindungen neu eintragen")
      }
      let manager = MCPManager(clock: ControllableClock("2026-10-16T10:00"))
      let routes = await manager.offeredTools(for: [c])
      try expect(routes.isEmpty && manager.launchCount == 0, "kein Prozess gestartet")
    },
    CheckCase("MCP-Geheimnisse: Migration räumt args auf, Entfernen löscht den Eintrag") {
      let old = MCPServerConfig(id: "m1", name: "Alt", command: "/usr/bin/env",
                                args: ["HA_URL=http://h:8123", "HA_TOKEN=geheim-1", "uvx", "hass-mcp"])
      let m = MCPSecrets.migrate([old, MCPServerConfig(id: "m2", name: "Plain", command: "/bin/echo", args: ["A_KEY=1"])])
      try expect(m.changed)
      try expectEqual(m.servers[0].args, ["HA_URL=http://h:8123", "uvx", "hass-mcp"])
      try expectEqual(m.servers[0].secretEnv, ["HA_TOKEN": "mcp-m1-HA_TOKEN"])
      try expectEqual(m.servers[1].args, ["A_KEY=1"], "kein /usr/bin/env: unverändert")
      try expectEqual(try MCPSecrets.resolve(m.servers[0]), ["HA_TOKEN": "geheim-1"])
      try expect(!MCPSecrets.migrate(m.servers).changed, "zweiter Lauf ändert nichts")
      let store = try Store.inMemory(clock: ControllableClock("2026-10-16T10:00"))
      var patch = SettingsPatch(); patch.mcpServers = m.servers
      try store.settings.update(patch)
      patch.mcpServers = [m.servers[1]]
      try store.settings.update(patch)
      do { _ = try MCPSecrets.resolve(m.servers[0]); try expect(false, "Eintrag blieb") } catch is MCPClientError {}
    },
  ]
}
