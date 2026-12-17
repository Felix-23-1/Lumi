// Zustand und Aktionen der Verlaufsleiste (Bauplan O, Paket 5): Suche, Menü, Umbenennen, Löschen mit ehrlichem Ergebnis.
// Die Aktionen sind dünn: Entscheidungen (Löschen, Sortieren, Titel) liegen im Kern bzw. in ChatHistoryLogic.
import Foundation
import SwiftUI
import TabyCore

/// Wechseln, Neuer Chat, Umbenennen – ohne eine Antwort abzubrechen.
@MainActor
enum ChatThreadActions {
  /// Wechselt in einen anderen Chat. Eine laufende Antwort läuft weiter, eine eingereihte Nachricht geht vorher in die Schlange des Kerns.
  static func switchTo(_ id: String, model: AppModel, chat: ChatController = .shared) async {
    let from = ChatController.activeThread(model)
    guard id != from else { return }
    await chat.flushQueued(model)
    let r = await model.services.chatSwitch(id)
    guard r.isOk else {
      model.showFlash(TabyNotification(title: "Chat nicht geöffnet", body: r.errorMessage ?? "Diesen Chat gibt es nicht mehr."))
      return
    }
    await model.refresh()
    chat.swapDraft(from: from, to: ChatController.activeThread(model))
  }

  /// „Neuer Chat“: legt nichts an; der Chat entsteht mit der ersten Nachricht.
  static func newChat(model: AppModel, chat: ChatController = .shared) async {
    let from = ChatController.activeThread(model)
    await chat.flushQueued(model)
    await model.services.chatNewThread()
    await model.refresh()
    chat.swapDraft(from: from, to: ChatController.activeThread(model))
  }

  static func rename(_ id: String, to title: String, model: AppModel) async {
    let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return }   // leer = alter Name
    let r = await model.services.chatRename(id, title: clean)
    if !r.isOk { model.showFlash(TabyNotification(title: "Umbenennen ging nicht", body: r.errorMessage ?? "")) }
    await model.refresh()
  }

  static func setSidebar(_ on: Bool, model: AppModel) async {
    _ = await model.services.updateSettings(SettingsPatch(chatHistorySidebar: on), apiKey: nil)
    await model.refresh()
  }
}

/// Was der Löschdialog gerade fragt.
enum ChatDeleteRequest: Equatable {
  case one(ChatThread)
  case all(chats: Int, messages: Int)
}

/// Gelöscht, aber es gibt noch etwas zu sagen (Sicherungen, alte Dateien, Vault-Problem).
struct ChatDeleteResult: Equatable {
  var title: String
  var lines: [String]
}

@MainActor
final class ChatHistoryUI: ObservableObject {
  static let shared = ChatHistoryUI()

  @Published var query = ""
  @Published private(set) var hits: [ChatThreadHit] = []
  @Published private(set) var searched = ""
  /// Menü zu einem Chat; `anchor` = linke untere Ecke der Zeile (oder des „…“ im Kopf) in der Chat-Ansicht, das Menü hängt darunter.
  struct MenuTarget: Equatable { var id: String; var anchor: CGPoint }
  @Published var menu: MenuTarget?
  @Published var renaming: String?
  @Published var renameText = ""
  @Published var delete: ChatDeleteRequest?
  @Published var typedWord = ""
  @Published private(set) var deleting = false
  @Published var result: ChatDeleteResult?
  /// Zahl der Hauptchat-Nachrichten, die du zuletzt dort gesehen hast (für den leisen Punkt).
  @Published private(set) var seenMain: Int?
  /// Schmale Ansicht: die Liste steht statt des Chats.
  @Published var narrowListOpen = false
  /// Chat, der eben von „Hermes-Chat“ zu einem normalen Chat wurde (Toast mit „Rückgängig“, 3,4 s).
  @Published var backToast: String?
  private var backToastTask: Task<Void, Never>?

  init(query: String = "", hits: [ChatThreadHit] = [], menu: MenuTarget? = nil, renaming: String? = nil, renameText: String = "",
       delete: ChatDeleteRequest? = nil, typedWord: String = "", result: ChatDeleteResult? = nil, seenMain: Int? = nil,
       backToast: String? = nil) {
    self.backToast = backToast
    self.query = query; self.hits = hits; self.searched = query; self.menu = menu; self.renaming = renaming
    self.renameText = renameText; self.delete = delete; self.typedWord = typedWord; self.result = result; self.seenMain = seenMain
  }

  /// Sieht man den Hauptchat, gilt alles darin als gelesen.
  func noteVisible(_ threads: [ChatThread], active: String) {
    guard let main = threads.first(where: { $0.id == "main" }) else { return }
    if active == "main" || seenMain == nil { if seenMain != main.messageCount { seenMain = main.messageCount } }
  }

  /// „Als normalen Chat weiterführen“: nichts geht verloren, ein Toast fängt Fehlklicks ab.
  func continueNormal(_ t: ChatThread, model: AppModel) async {
    menu = nil
    let r = await model.services.chatSetHermes(t.id, on: false)
    guard r.isOk else { model.showFlash(TabyNotification(title: "Chat nicht geändert", body: r.errorMessage ?? "")); return }
    await model.refresh()
    backToast = t.id
    backToastTask?.cancel()
    backToastTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 3_400_000_000)
      guard !Task.isCancelled else { return }
      self?.backToast = nil
    }
  }

  func undoContinueNormal(model: AppModel) async {
    guard let id = backToast else { return }
    dismissBackToast()
    let r = await model.services.chatSetHermes(id, on: true)
    if !r.isOk { model.showFlash(TabyNotification(title: "Chat nicht geändert", body: r.errorMessage ?? "")) }
    await model.refresh()
  }

  func dismissBackToast() { backToastTask?.cancel(); backToast = nil }

  func startRename(_ t: ChatThread) { menu = nil; renameText = t.title; renaming = t.id }
  func cancelRename() { renaming = nil; renameText = "" }

  func commitRename(model: AppModel) {
    guard let id = renaming else { return }
    let text = renameText
    renaming = nil
    Task { await ChatThreadActions.rename(id, to: text, model: model) }
  }

  func search(model: AppModel) async {
    let q = query.trimmingCharacters(in: .whitespaces)
    guard !q.isEmpty else { hits = []; searched = ""; return }
    // Verzögerung: tippt man weiter, wird diese Aufgabe abgebrochen und nicht gesucht.
    try? await Task.sleep(nanoseconds: ViewSupportLogic.debounceNanos)
    guard !Task.isCancelled else { return }
    let found = await model.services.chatSearchThreads(q, limit: 30)
    guard !Task.isCancelled else { return }
    hits = found; searched = q
  }

  func clearSearch() { query = ""; hits = []; searched = "" }

  /// Der Dialog wird nur mit allen Angaben gezeigt; „alle löschen“ braucht das getippte Wort.
  var canConfirm: Bool {
    guard let delete, !deleting else { return false }
    if case .all = delete { return typedWord.trimmingCharacters(in: .whitespaces).lowercased() == ChatHistoryLogic.confirmWord }
    return true
  }

  func askDelete(_ req: ChatDeleteRequest) { menu = nil; typedWord = ""; delete = req }
  func cancelDelete() { guard !deleting else { return }; delete = nil; typedWord = "" }

  /// Löscht für immer. Danach: im aktiven (gelöschten) Chat → Hauptchat. Ein kurzer Hinweis, oder ein Dialog, wenn es mehr zu sagen gibt.
  func confirmDelete(model: AppModel, chat: ChatController = .shared) async {
    guard let req = delete, canConfirm else { return }
    deleting = true
    let activeBefore = ChatController.activeThread(model)
    let r: ToolResult<ChatDeleteReport>
    let title: String
    let ids: [String]
    switch req {
    case .one(let t):
      r = await model.services.chatDelete(t.id); title = t.title; ids = [t.id]
    case .all:
      ids = (model.state?.chatThreads ?? []).map(\.id).filter { $0 != "main" }
      r = await model.services.chatDeleteAll(); title = "Alle Chats"
    }
    deleting = false
    delete = nil; typedWord = ""
    switch r {
    case .failure(_, let msg):
      model.showFlash(TabyNotification(title: "Löschen ging nicht", body: msg))
    case .ok(let report):
      for id in ids { chat.forget(thread: id, model); MeetingChatSession.shared.forget(thread: id) }
      if case .all = req { chat.forget(thread: "main", model) }
      let isAll: Bool = { if case .all = req { return true }; return false }()
      let deletedActive = isAll || ids.contains(activeBefore)
      if deletedActive {
        _ = await model.services.chatSwitch("main")
        chat.input = ""   // was du im gelöschten Chat getippt hast, geht mit
      }
      await model.refresh()
      chat.swapDraft(from: activeBefore, to: ChatController.activeThread(model))
      let lines = ChatHistoryLogic.resultLines(report)
      if lines.isEmpty {
        model.showFlash(TabyNotification(title: { if case .all = req { return "Alle Chats gelöscht" }; return ChatHistoryLogic.deletedToast(title: title) }(), body: ""))
      } else {
        result = ChatDeleteResult(title: { if case .all = req { return "Alle Chats sind gelöscht" }; return "„\(ChatHistoryLogic.shortTitle(title, limit: 40))“ ist gelöscht" }(), lines: lines)
      }
    }
  }
}
