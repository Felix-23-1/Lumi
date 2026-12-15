// Vault-Suche im Dienst: Index abgleichen (beim Start, nach Schreibzugriffen, vor Suchen), `search_vault` über den
// Index und das automatische Nachschlagen vor jedem Chat-Turn. Treffer sind Fremdtext (siehe ForeignContent) und
// gehen nur als kurze Ausschnitte aus den freigegebenen Ordnern ans Modell.
import Foundation

extension CoreServices {
  /// Auto-Nachschlagen nur mit dem Gedächtnis-Schalter `agentMemory` und gesetztem Vault.
  var vaultAutoLookupActive: Bool { settings.agentMemory && !settings.markdownVaultPath.isEmpty }

  var vaultIndexFolders: [String] { VaultIndex.scope(notes: settings.vaultNotesFolder, lumi: lumiFolderName) }

  /// Gleicht den Index ab (Hintergrund, Notaus beachtet). `force` ignoriert die Frische.
  func syncVaultIndex(force: Bool) async {
    let root = settings.markdownVaultPath, folders = vaultIndexFolders, now = clock.now()
    let index = vaultIndex, book = agentBook
    if root.isEmpty { await Blocking.run { _ = index.sync(root: "", folders: [], now: now) }; return }  // Vault getrennt: Index verwerfen
    if isEmergencyStopped || (!force && index.isFresh(root: root, folders: folders, now: now)) { return }
    await Blocking.run { _ = index.sync(root: root, folders: folders, now: now, isStopped: { book.isLocked }) }
  }

  /// Treffer aus dem Index (frisch abgeglichen); leer ohne Vault oder bei Notaus.
  func vaultIndexSearch(_ query: String, limit: Int, automatic: Bool) async -> [VaultHit] {
    let root = settings.markdownVaultPath, folders = vaultIndexFolders
    guard !root.isEmpty, !isEmergencyStopped else { return [] }
    if automatic {
      // Nie auf einen Abgleich warten: ein veralteter Index ist besser als ein langsamer Chat; der Abgleich läuft nebenher.
      if !vaultIndex.isFresh(root: root, folders: folders, now: clock.now()) {
        Task { @MainActor [weak self] in await self?.syncVaultIndex(force: false) }
      }
    } else {
      await syncVaultIndex(force: false)
    }
    let index = vaultIndex
    return await Blocking.run { index.search(query: query, limit: limit, root: root, folders: folders, automatic: automatic) }
  }

  /// `search_vault` über den Index, Antwort wie bisher (path, title, snippet; Fremdtext verpackt).
  /// nil: kein Treffer im Index – die Teilstring-Suche in `vaultTool` antwortet dann.
  func vaultIndexTool(_ name: String, _ argsJson: String) async -> JSONValue? {
    guard name == "search_vault", !settings.markdownVaultPath.isEmpty else { return nil }
    let args = JSONValue.parse(argsJson.isEmpty ? "{}" : argsJson) ?? .object([:])
    let query = (args["query"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return nil }
    let hits = await vaultIndexSearch(query, limit: MarkdownVault.maxHits, automatic: false).filter { modelMayReadVaultPath($0.path) }
    guard !hits.isEmpty else { return nil }
    let results: [JSONValue] = hits.map {
      .object(["path": .string(ForeignContent.wrap($0.path)), "title": .string(ForeignContent.wrap($0.title)),
               "snippet": .string(ForeignContent.wrap($0.snippet))])
    }
    return ToolJSON.ok(["results": .array(results), "note": .string(ForeignContent.note)])
  }

  /// Kleiner Kontext aus den besten Treffern zur Nutzerfrage, als Fremdtext verpackt und im Budget
  /// (`ContextBudget.vaultContextChars`). Leer, wenn der Schalter aus ist, nichts Passendes da ist oder Notaus gilt.
  /// Treffer außerhalb von Lumi/Skills und Lumi/Erinnerungen färben den Turn (wie fremde Notizen).
  func vaultAutoContext(for text: String, taint: TurnTaint) async -> String {
    guard vaultAutoLookupActive else { return "" }
    let hits = await vaultIndexSearch(text, limit: ContextBudget.vaultContextHits, automatic: true).filter { modelMayReadVaultPath($0.path) }
    guard !hits.isEmpty else { return "" }
    let lumi = lumiFolderName
    let own = [lumi + "/" + VaultMemory.skillsFolder + "/", lumi + "/" + VaultMemory.memoriesFolder + "/"]
    if hits.contains(where: { h in !own.contains { h.path.hasPrefix($0) } }) { taint.mark() }
    var lines: [String] = []
    var size = 0
    for h in hits {
      let line = "- \(h.path) · \(h.title): \(h.snippet)"
      if size + line.count > ContextBudget.vaultContextChars, !lines.isEmpty { break }
      lines.append(String(line.prefix(ContextBudget.vaultContextChars))); size += line.count + 1
    }
    return SystemPrompt.vaultContextHeading + "\n" + ForeignContent.wrap(lines.joined(separator: "\n"))
  }
}
