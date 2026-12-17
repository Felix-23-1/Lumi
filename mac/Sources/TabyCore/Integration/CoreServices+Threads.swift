// Mehrere Chats (Bauplan O, Paket 2): aktiver Chat, Warteschlange der Turns, Wechseln, Umbenennen, Titel, Aufbewahrung.
// Ein Turn rechnet zur Zeit für die ganze App (Kosten, Werkzeug-Nebenwirkungen); weitere warten FIFO. Wechseln bricht nichts ab.
import Foundation

/// Der Chat des gerade laufenden Zugs oder der Karte, die gerade ausgeführt wird (nil = kein Chat-Zusammenhang → `main`).
enum ChatTurnContext {
  @TaskLocal static var threadId: String?
}

/// Laufzeitzustand der Chats (nur im Speicher, nur Hauptakteur).
@MainActor
final class ChatRuntime {
  struct Waiter {
    let id: UUID
    let thread: String
    let cont: CheckedContinuation<Void, Error>
  }
  /// Der Chat, dessen Nachrichten die Oberfläche zeigt. Eine unbekannte Id ist ein neuer Chat ohne Zeile (entsteht mit der ersten Nachricht).
  var activeThread = ChatThreadRepository.mainId
  /// Chat des laufenden Turns (nil = frei).
  var runningThread: String?
  var waiters: [Waiter] = []
  /// Chats, deren Turn der Notaus beendet hat (bis zur nächsten Nachricht dort).
  var stopped: Set<String> = []
  /// Chats, deren Titel das Modell schon einmal versucht hat.
  var titleTried: Set<String> = []
  var titleTask: Task<Void, Never>?
  /// Bricht die Schleife des laufenden Turns je Chat ab (für „Chat löschen“).
  var turnCancel: [String: () -> Void] = [:]
  /// Id eines neuen Chats, dessen Zeile erst mit der ersten Nachricht entsteht.
  var pendingNew: String?
  /// Hermes-Chats, in denen gerade ein Auftrag läuft (nimmt keinen Platz in der Warteschlange, ein Auftrag darf 10 Minuten dauern).
  var hermesBusy: Set<String> = []
  var busy: Bool { runningThread != nil }
}

/// Wartender Turn, den der Notaus aus der Schlange nimmt.
struct ChatQueueCleared: Error {}

extension CoreServices {
  static let maxThreadTitle = 80

  /// Chat, in den Eingaben ohne Turn-Zusammenhang schreiben (Hermes-Befehl, Dateien): der sichtbare Chat; eine Zeile gibt es dann sicher.
  func typedChatThread() -> String {
    let t = chatRuntime.activeThread
    ensureThreadRow(t, firstText: nil)
    return t
  }

  /// Chat des Zugs oder der Karte, sonst `main`.
  var turnThread: String { ChatTurnContext.threadId ?? ChatThreadRepository.mainId }

  /// Legt die Zeile eines neuen Chats an (Titel aus den ersten Worten).
  @discardableResult
  func ensureThreadRow(_ id: String, firstText: String?) -> Bool {
    guard !store.chatThreads.exists(id) else { return false }
    store.chatThreads.create(id: id, title: firstText.map { ChatThreadRepository.codeTitle(from: $0) } ?? "Neuer Chat")
    if chatRuntime.pendingNew == id { chatRuntime.pendingNew = nil }
    return true
  }

  /// Ein neuer Chat, in dem der Turn nichts gespeichert hat (abgebrochen, ohne Einwilligung), bleibt ein neuer Chat ohne Zeile.
  func dropEmptyNewThread(_ id: String, created: Bool) {
    guard created, id != ChatThreadRepository.mainId, store.messages.count(thread: id) == 0 else { return }
    store.chatThreads.deleteRows(id)
    chatRuntime.pendingNew = id
  }

  // MARK: - Warteschlange

  /// Wartet, bis dieser Turn an der Reihe ist. Wirft bei Abbruch (`CancellationError`) oder Notaus (`ChatQueueCleared`).
  func acquireChatSlot(thread: String) async throws {
    let rt = chatRuntime
    if rt.runningThread == nil && rt.waiters.isEmpty { rt.runningThread = thread; return }
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
        if Task.isCancelled { c.resume(throwing: CancellationError()); return }
        rt.waiters.append(.init(id: id, thread: thread, cont: c))
        emit(.stateChanged)
      }
    } onCancel: {
      Task { @MainActor [weak self] in self?.cancelWaiter(id) }
    }
  }

  private func cancelWaiter(_ id: UUID) {
    guard let i = chatRuntime.waiters.firstIndex(where: { $0.id == id }) else { return }
    chatRuntime.waiters.remove(at: i).cont.resume(throwing: CancellationError())
    emit(.stateChanged)
  }

  /// Gibt den Platz frei; der nächste wartende Turn (FIFO) rechnet los.
  func releaseChatSlot() {
    let rt = chatRuntime
    if rt.waiters.isEmpty {
      rt.runningThread = nil
    } else {
      let next = rt.waiters.removeFirst()
      rt.runningThread = next.thread
      next.cont.resume()
    }
    emit(.stateChanged)
  }

  /// Notaus: wartende Turns fliegen aus der Schlange (ihre Nachricht war noch nirgends gespeichert; die Oberfläche behält sie als Entwurf).
  func clearChatQueue() {
    let rt = chatRuntime
    let gone = rt.waiters
    rt.waiters = []
    if let running = rt.runningThread { rt.stopped.insert(running) }
    for w in gone { rt.stopped.insert(w.thread); w.cont.resume(throwing: ChatQueueCleared()) }
  }

  // MARK: - Tätigkeit je Chat

  func chatActivity(_ id: String) -> ChatThreadActivity {
    let rt = chatRuntime
    let hasCard = pending.contains { confirmations.cardThread[$0.confirmation.id] == id }
    if chatRuntime.hermesBusy.contains(id) { return .answering }
    if rt.runningThread == id {
      return confirmations.waiters.keys.contains { confirmations.cardThread[$0] == id } ? .waitingForYou : .answering
    }
    if rt.waiters.contains(where: { $0.thread == id }) { return .queued }
    if hasCard { return .waitingForYou }
    if rt.stopped.contains(id) { return .stopped }
    return .idle
  }

  /// Alle Chats mit Laufzeitzustand, neueste zuerst.
  func threadsWithActivity() -> [ChatThread] {
    store.chatThreads.list().map { var t = $0; t.activity = chatActivity(t.id); return t }
  }

  // MARK: - TabyServices

  public func chatNewThread() async {
    let id = StoreIds.make()
    chatRuntime.pendingNew = id
    chatRuntime.activeThread = id
    resolveCardWaitsOutside(id)
    emit(.stateChanged)
  }

  public func chatSwitch(_ id: String) async -> ToolResult<Empty> {
    guard store.chatThreads.exists(id) else { return .failure(code: "NOT_FOUND", error: "Diesen Chat gibt es nicht mehr.") }
    chatRuntime.activeThread = id
    if chatRuntime.pendingNew != id { chatRuntime.pendingNew = nil }
    resolveCardWaitsOutside(id)
    emit(.stateChanged)
    return .ok(Empty())
  }

  /// Eine Schleife, die auf eine Karte eines anderen Chats wartet, bekommt „wartet auf Bestätigung“ und endet (die Karte bleibt gültig).
  func resolveCardWaitsOutside(_ active: String) {
    for (cardId, c) in confirmations.waiters where confirmations.cardThread[cardId] != active {
      confirmations.waiters.removeValue(forKey: cardId)
      let summary = pending.first { $0.confirmation.id == cardId }?.confirmation.summary ?? ""
      c.resume(returning: Self.needsConfirmation(summary, id: cardId).jsonString())
    }
  }

  public func chatRename(_ id: String, title: String) async -> ToolResult<ChatThread> {
    guard id != ChatThreadRepository.mainId else { return .failure(code: "MAIN", error: "Der Hauptchat behält seinen Namen.") }
    let clean = title.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    guard !clean.isEmpty else { return .failure(code: "VALIDATION", error: "Der Name darf nicht leer sein.") }
    guard store.chatThreads.exists(id) else { return .failure(code: "NOT_FOUND", error: "Diesen Chat gibt es nicht mehr.") }
    store.chatThreads.setTitle(id, String(clean.prefix(Self.maxThreadTitle)), source: "user")
    emit(.stateChanged)
    guard var t = store.chatThreads.get(id) else { return .failure(code: "NOT_FOUND", error: "Diesen Chat gibt es nicht mehr.") }
    t.activity = chatActivity(id)
    return .ok(t)
  }

  // MARK: - Titel vom Modell

  /// Nach dem ersten Turn höchstens einmal: ein kurzer Titel vom günstigen Modell. Ohne Einwilligung, Modell oder Budget bleibt der Code-Titel;
  /// ein Nutzer-Titel wird nie überschrieben.
  func scheduleModelTitle(thread: String, text: String, reply: String?) {
    let rt = chatRuntime
    guard thread != ChatThreadRepository.mainId, !rt.titleTried.contains(thread),
          store.chatThreads.get(thread)?.kind == .normal, store.chatThreads.titleSource(thread) == "auto",
          store.messages.userCount(thread: thread) == 1 else { return }
    rt.titleTried.insert(thread)
    guard !limitReached, let llm = cheapLlmClient() else { return }
    rt.titleTask = Task { @MainActor [weak self] in
      let request = [ChatMessage(role: .system, content: "Gib dem Gespräch einen kurzen Titel (höchstens 5 Wörter, deutsch, ohne Anführungszeichen und ohne Satzzeichen am Ende). Antworte nur mit dem Titel."),
                     ChatMessage(role: .user, content: "Nutzer: \(text.prefix(400))\nLumi: \((reply ?? "").prefix(400))")]
      guard let raw = (try? await llm.chat(messages: request, tools: nil))?.content else { return }
      let line = raw.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? ""
      let title = line.trimmingCharacters(in: CharacterSet(charactersIn: "\"„“”'«» .").union(.whitespacesAndNewlines))
      guard let self, !title.isEmpty else { return }
      if self.store.chatThreads.setTitle(thread, String(title.prefix(Self.maxThreadTitle)), source: "model") { self.emit(.stateChanged) }
    }
  }

  // MARK: - Meeting-Chat

  /// Der Chat zu einem Meeting: ein Chat je Meeting (`meeting_key`), beim ersten Mal angelegt.
  func meetingThread(key: String, title: String) -> String {
    if let id = store.chatThreads.meetingThread(key: key) { return id }
    let id = StoreIds.make()
    store.chatThreads.create(id: id, title: "Meeting: \(title)", kind: .meeting, meetingKey: key, titleSource: "user")
    return id
  }

  // MARK: - Aufbewahrung

  /// `chatHistoryDays == -1` („Aus“): beim Start (falls Lumi abgestürzt ist) und beim Beenden alle Chats außer `main` löschen und `main` leeren.
  func purgeChatsIfOff() {
    guard settings.chatHistoryDays == -1 else { return }
    store.chatThreads.deleteAllExceptMain()
    try? store.messages.clear(thread: ChatThreadRepository.mainId)
    try? store.db.execute("PRAGMA wal_checkpoint(TRUNCATE);")
    chatRuntime.activeThread = ChatThreadRepository.mainId
    confirmations.remembered = [:]
  }

  /// Nach dem Löschen alter Chats: zeigt die Oberfläche einen Chat, den es nicht mehr gibt, geht sie zum Hauptchat.
  func reconcileActiveThread() {
    let rt = chatRuntime
    guard rt.activeThread != ChatThreadRepository.mainId, rt.activeThread != rt.pendingNew,
          !store.chatThreads.exists(rt.activeThread) else { return }
    rt.activeThread = ChatThreadRepository.mainId
  }
}
