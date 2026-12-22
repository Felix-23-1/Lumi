// Skills importieren, installieren und sichern (Plan V, Abschnitt 7). Nur auf Klick des Nutzers: es gibt kein
// Modell-Werkzeug und keinen Webhook-/Telegram-/MCP-Weg dafür (T12).
//
// Ablauf: `previewSkillImport` liest nur die SKILL.md (Ordner, Datei, GitHub), hält genau diese Bytes samt
// SHA-256 unter einer Zufalls-ID im Speicher; `installImportedSkill` benutzt genau diese Bytes (kein erneuter
// Abruf). Der Skill kommt AUS und ungeprüft an; `origin` und `source` setzt nur dieser Code (nie die Datei).
import CryptoKit
import Foundation

/// Vorschauen im Speicher: höchstens 3, je 15 Minuten (Uhr kommt von außen).
final class SkillPreviewStore: @unchecked Sendable {
  struct Entry {
    var id: String
    var data: Data
    var sha256: String
    var package: SkillPackage
    var label: String
    var createdAt: Date
  }
  static let maxEntries = 3
  static let lifetime: TimeInterval = 15 * 60
  private let lock = NSLock()
  private var entries: [Entry] = []

  func put(_ e: Entry, now: Date) {
    lock.withLock {
      entries.removeAll { now.timeIntervalSince($0.createdAt) > Self.lifetime }
      entries.append(e)
      if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries) }
    }
  }

  func get(_ id: String, now: Date) -> Entry? {
    lock.withLock {
      entries.removeAll { now.timeIntervalSince($0.createdAt) > Self.lifetime }
      return entries.first { $0.id == id }
    }
  }

  func remove(_ id: String) { lock.withLock { entries.removeAll { $0.id == id } } }
  var count: Int { lock.withLock { entries.count } }
}

enum SkillImport {
  /// Werkzeuge, die ein installierter Skill höchstens nutzen darf: nur Lesen, nichts mit Netz, nichts aus den Verbindungen.
  static var allowedTools: [String] { SkillCreation.allowedTools.sorted() }

  static func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  static func failure<T>(_ e: SkillImportError) -> ToolResult<T> { .failure(code: e.code, error: e.message) }
}

extension CoreServices {
  // MARK: Vorschau

  public func previewSkillImport(_ source: SkillImportSource) async -> ToolResult<SkillImportPreview> {
    if isEmergencyStopped { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    do {
      let raw: SkillSourceReader.Raw
      switch source {
      case .folder(let path):
        raw = try await Blocking.run { try SkillSourceReader.readFolder(path) }
      case .file(let path):
        raw = try await Blocking.run { try SkillSourceReader.readFile(path) }
      case .github(let address):
        // Adresse zuerst prüfen: eine falsche Adresse kostet keine Anfrage. Dann Sperren, dann erst das Netz.
        let ref = try SkillGitHub.parse(address)
        guard !settings.localOnly else {
          throw SkillImportError("LOCAL_ONLY", "Im Nur-lokal-Modus ruft Lumi nichts aus dem Netz ab. Wähle den Skill als Ordner oder Datei.")
        }
        let session = urlSession
        let got = try await stoppable { try await SkillGitHub.fetch(ref, session: session) }
        raw = SkillSourceReader.Raw(skillMd: got.skillMd, folderName: got.folderName, skipped: got.skipped, label: got.label)
      }
      let pkg = try SkillParser.parse(raw.skillMd, fallbackName: raw.folderName)
      let id = UUID().uuidString.lowercased()
      let sha = SkillImport.sha256(raw.skillMd)
      skillPreviews.put(.init(id: id, data: raw.skillMd, sha256: sha, package: pkg, label: raw.label, createdAt: clock.now()), now: clock.now())
      var skipped = Array(raw.skipped.prefix(SkillSourceReader.maxSkippedListed))
      if raw.skipped.count > skipped.count { skipped.append("… und \(raw.skipped.count - skipped.count) weitere") }
      let tools = SkillImport.allowedTools
      return .ok(SkillImportPreview(id: id, name: pkg.name, command: pkg.command, description: pkg.description,
                                    bodyText: pkg.body, sourceLabel: raw.label, byteCount: raw.skillMd.count,
                                    ignored: pkg.ignored, skippedFiles: skipped, suspicious: pkg.suspicious,
                                    suggestedTools: tools, allowedTools: tools))
    } catch let e as SkillImportError {
      return SkillImport.failure(e)
    } catch is CancellationError {
      return isEmergencyStopped ? .failure(code: "LOCKED", error: ToolRegistry.lockedMessage)
                                : .failure(code: "CANCELLED", error: "Abgebrochen.")
    } catch {
      return .failure(code: "ERROR", error: "Der Skill konnte nicht gelesen werden.")
    }
  }

  // MARK: Installieren

  public func installImportedSkill(previewId: String, command: String, tools: [String]) async -> ToolResult<ModInfo> {
    if isEmergencyStopped { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard let entry = skillPreviews.get(previewId, now: clock.now()) else {
      return .failure(code: "PREVIEW_EXPIRED", error: "Die Vorschau ist abgelaufen. Lade den Skill bitte noch einmal.")
    }
    // Die Bytes dürfen sich seit der Vorschau nicht geändert haben.
    guard SkillImport.sha256(entry.data) == entry.sha256 else {
      skillPreviews.remove(previewId)
      return .failure(code: "INTEGRITY", error: "Die Vorschau stimmt nicht mehr mit dem Skill überein. Lade ihn bitte noch einmal.")
    }
    let cmd = command.trimmedText.lowercased()
    guard cmd.range(of: "^[a-z0-9-]{2,30}$", options: .regularExpression) != nil else {
      return .failure(code: "INVALID_MOD", error: "Der Befehl darf nur Kleinbuchstaben, Ziffern und „-“ enthalten (2 bis 30 Zeichen).")
    }
    guard !SkillLimits.reservedCommands.contains(cmd) else {
      return .failure(code: "INVALID_MOD", error: "Der Befehl /\(cmd) ist für Lumi reserviert. Wähle einen anderen.")
    }
    let existing = (try? mods.all()) ?? []
    guard !existing.contains(where: { $0.manifest.kind == .skill && ($0.manifest.command ?? $0.id) == cmd }) else {
      return .failure(code: "INVALID_MOD", error: "Der Befehl /\(cmd) ist schon belegt.")
    }
    let allowed = Set(SkillImport.allowedTools)
    let bad = tools.filter { !allowed.contains($0) }
    guard bad.isEmpty else {
      return .failure(code: "TOOL_NOT_ALLOWED", error: "Nicht erlaubt für installierte Skills: \(bad.joined(separator: ", ")). Erlaubt sind nur lesende Werkzeuge.")
    }
    let pkg = entry.package
    guard pkg.body.count <= SkillLimits.maxBodyChars, pkg.description.count <= SkillLimits.maxDescriptionChars,
          pkg.name.count <= SkillLimits.maxNameChars else {
      return .failure(code: "TOO_LARGE", error: "Der Skill ist zu lang.")
    }
    let taken = Set(existing.map(\.id))
    var id = "skill-" + cmd
    var n = 2
    while taken.contains(id) { id = String("skill-\(cmd)-\(n)".prefix(40)); n += 1 }
    let m = ModManifest(id: id, name: pkg.name, description: pkg.description, kind: .skill, prompt: pkg.body,
                        tools: tools, command: cmd, origin: .installed, source: entry.label)
    let problems = ModValidation.validate(m)
    guard problems.isEmpty else { return .failure(code: "INVALID_MOD", error: problems.joined(separator: " ")) }
    do {
      var info = try mods.install(m, code: nil)
      if pkg.modelInvocationDisabled { info = try mods.setModelMayChoose(id, false) }
      skillPreviews.remove(previewId)
      audit(actor: AuditActor.user, tool: "install_skill", confirmed: true, ok: true,
            summary: "Skill installiert: /\(cmd) · \(entry.label) · SHA-256 \(entry.sha256.prefix(12))")
      emit(.stateChanged)
      return .ok(info)
    } catch {
      audit(actor: AuditActor.user, tool: "install_skill", confirmed: true, ok: false, summary: "Skill installiert: /\(cmd)")
      return .failure(code: "INSTALL", error: (error as? LocalizedError)?.errorDescription ?? "Installieren fehlgeschlagen.")
    }
  }

  // MARK: Schalter und Export

  public func setSkillModelMayChoose(_ id: String, _ on: Bool) async -> ToolResult<ModInfo> {
    guard ModValidation.isValidID(id), let m = (try? mods.manifest(id)) ?? nil, m.kind == .skill else {
      return .failure(code: "NOT_FOUND", error: "Skill nicht gefunden.")
    }
    do {
      let info = try mods.setModelMayChoose(id, on)
      audit(actor: AuditActor.user, tool: "skill_model_choice", confirmed: true, ok: true,
            summary: "Skill /\(m.command ?? id): Lumi darf selbst wählen – \(on ? "an" : "aus")")
      emit(.stateChanged)
      return .ok(info)
    } catch {
      return .failure(code: "ERROR", error: "Schalter konnte nicht gespeichert werden.")
    }
  }

  /// Schreibt `<folder>/<befehl>/SKILL.md` (Kopfzeile `name`, `description`, danach der Text); liefert den Ordnerpfad.
  public func exportSkillAsSkillMd(_ id: String, to folder: String) async -> ToolResult<String> {
    guard ModValidation.isValidID(id), let m = (try? mods.manifest(id)) ?? nil, m.kind == .skill else {
      return .failure(code: "NOT_FOUND", error: "Skill nicht gefunden.")
    }
    let cmd = m.command ?? m.id
    let parent = folder
    let dir = (folder as NSString).appendingPathComponent(cmd)
    guard let p = SkillSourceReader.lstatInfo(parent), p.isDir, !p.isLink else {
      return .failure(code: "EXPORT", error: "Der Zielordner ist nicht erreichbar oder ein Verweis.")
    }
    if let d = SkillSourceReader.lstatInfo(dir), d.isLink || !d.isDir {
      return .failure(code: "EXPORT", error: "Im Zielordner liegt schon etwas namens „\(cmd)“.")
    }
    let text = Self.skillMdText(name: cmd, description: m.description, body: m.prompt ?? "")
    do {
      try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
      let file = dir + "/SKILL.md"
      if SkillSourceReader.lstatInfo(file)?.isLink == true { return .failure(code: "EXPORT", error: "SKILL.md im Ziel ist ein Verweis.") }
      try Data(text.utf8).write(to: URL(fileURLWithPath: file), options: .atomic)
      audit(actor: AuditActor.user, tool: "export_skill", confirmed: true, ok: true, summary: "Skill gesichert: /\(cmd)")
      return .ok(dir)
    } catch {
      return .failure(code: "EXPORT", error: "Der Skill konnte nicht gesichert werden.")
    }
  }

  /// SKILL.md-Text: Kopfzeile mit `name` und `description` (in Anführungszeichen, eine Zeile), dann der Text.
  static func skillMdText(name: String, description: String, body: String) -> String {
    let d = description.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
      .replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: "\\t")
    return "---\nname: \(name)\ndescription: \"\(d)\"\n---\n\n\(body.trimmedText)\n"
  }
}
