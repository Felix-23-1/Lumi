// Obsidian als Gedächtnis: kurze Gesprächs-Zusammenfassungen unter `<Lumi-Ordner>/Gespräche/YYYY-MM-DD.md`
// (beim Leeren des Chats und beim Tagesabschluss) und deren Anfang für den Systemprompt.
// Nur mit verbundenem Vault UND eingeschalteter Einstellung `vaultMemory`; kein Bestätigungsdialog.
import Foundation

enum ConversationMemory {
  static let subfolder = "Gespräche"
  static let maxPromptChars = 1200
  static let maxTranscriptChars = 6000
  static let modelTimeout: TimeInterval = 20

  static let summaryInstruction = """
    Fasse das Gespräch zwischen Nutzer und Lumi für ein Gedächtnis-Notizbuch zusammen: 5 bis 10 Stichpunkte \
    (jeder beginnt mit "- "), auf Deutsch, mit den wichtigsten Themen, Entscheidungen und offenen Punkten. \
    Die erste Zeile lautet "Themen: " und nennt die Themen kurz. Keine Einleitung, nichts erfinden.
    """

  /// Rückfall ohne Modell: die Fragen des Nutzers als Liste. Leer, wenn der Nutzer nichts geschrieben hat.
  static func fallbackSummary(_ messages: [ChatMessage]) -> String? {
    let asks = userTexts(messages).prefix(10).map { "- " + String($0.prefix(200)) }
    guard !asks.isEmpty else { return nil }
    return (["Themen: Fragen des Nutzers (ohne Modell zusammengefasst)"] + asks).joined(separator: "\n")
  }

  static func userTexts(_ messages: [ChatMessage]) -> [String] {
    messages.filter { $0.role == .user }
      .compactMap { $0.content?.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  static func transcript(_ messages: [ChatMessage]) -> String {
    let lines = messages.compactMap { m -> String? in
      guard m.role == .user || m.role == .assistant, let t = m.content?.trimmingCharacters(in: .whitespacesAndNewlines),
            !t.isEmpty else { return nil }
      return (m.role == .user ? "Nutzer: " : "Lumi: ") + t
    }
    return String(lines.joined(separator: "\n").suffix(maxTranscriptChars))
  }

  /// Titel und erste Zeilen der letzten drei Zusammenfassungen, höchstens `maxPromptChars` Zeichen.
  static func recentNotes(root: String, lumiFolder: String) -> String {
    guard !root.isEmpty, MarkdownVault.isSafeFolder(lumiFolder + "/" + subfolder) else { return "" }
    let rel = lumiFolder + "/" + subfolder
    let dir = MarkdownVault.normalizedRoot(root) + "/" + rel
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [])
      .filter { $0.hasSuffix(".md") }.sorted(by: >).prefix(3)
    var out = ""
    for name in names {
      guard let note = MarkdownVault.readNote(root: root, path: rel + "/" + name) else { continue }
      var body = note.text
      if body.hasPrefix("---\n"), let end = body.range(of: "\n---\n", range: body.index(body.startIndex, offsetBy: 3)..<body.endIndex) {
        body = String(body[end.upperBound...])
      }
      let lines = body.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("## ") }.prefix(3)
      let entry = "\(name.dropLast(3)): " + lines.joined(separator: " ") + "\n"
      if out.count + entry.count > maxPromptChars {
        out += String(entry.prefix(max(0, maxPromptChars - out.count)))
        break
      }
      out += entry
    }
    return out.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

extension CoreServices {
  var vaultMemoryActive: Bool { !settings.markdownVaultPath.isEmpty && settings.vaultMemory }

  /// Prompt-Abschnitt für den aktuellen Turn (leer, wenn das Gedächtnis aus ist).
  func conversationNotesForPrompt() -> String {
    guard vaultMemoryActive else { return "" }
    return ConversationMemory.recentNotes(root: settings.markdownVaultPath,
                                          lumiFolder: Self.vaultLumiFolder(settings.vaultWriteFolder))
  }

  /// Legt die Zusammenfassung von `messages` im Vault ab (anhängen, wenn der Tag schon eine Datei hat).
  /// Ohne Modell, Netz oder bei Fehler: Liste der Nutzerfragen. Leere Gespräche erzeugen nichts.
  func archiveConversation(_ messages: [ChatMessage], thread: String = ChatThreadRepository.mainId) async {
    await archiveConversation(messages, llm: limitReached ? nil : cheapLlmClient(), thread: thread)
  }

  /// Feierabend: ein Abschnitt je Chat mit Nachrichten von heute.
  func archiveTodaysChats() async {
    let since = StoreDates.today(clock)
    let ids = ((try? store.db.query("SELECT DISTINCT thread_id FROM messages WHERE created_at >= ? ORDER BY thread_id", [.text(since)])) ?? []).map { $0.text("thread_id") }
    for id in ids { await archiveConversation((try? store.messages.list(limit: Self.historyLimit, thread: id)) ?? [], thread: id) }
  }

  func archiveConversation(_ messages: [ChatMessage], llm: LlmClient?, thread: String = ChatThreadRepository.mainId) async {
    guard vaultMemoryActive, !ConversationMemory.userTexts(messages).isEmpty else { return }
    var summary: String?
    if let llm {
      let request = [ChatMessage(role: .system, content: ConversationMemory.summaryInstruction),
                     ChatMessage(role: .user, content: ConversationMemory.transcript(llm is AppleIntelligenceClient ? messages : FileSearch.cloudHistory(messages)))]
      summary = await withTaskGroup(of: String?.self) { group in
        group.addTask { (try? await llm.chat(messages: request, tools: nil))?.content }
        group.addTask {
          try? await Task.sleep(nanoseconds: UInt64(ConversationMemory.modelTimeout * 1_000_000_000))
          return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
      }?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard let text = (summary?.isEmpty == false ? summary : nil) ?? ConversationMemory.fallbackSummary(messages) else { return }
    let folder = Self.vaultLumiFolder(settings.vaultWriteFolder) + "/" + ConversationMemory.subfolder
    let title = store.chatThreads.get(thread)?.title ?? ChatThreadRepository.mainTitle
    _ = await writeVaultNote(title: LocalTime.formatDate(clock.now()), content: ConversationSections.body(text), append: true, folder: folder,
                             heading: ConversationSections.heading(title: title, id: thread))
  }
}
