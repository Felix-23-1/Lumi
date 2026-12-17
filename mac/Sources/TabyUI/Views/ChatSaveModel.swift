// Zustand und Aktionen für „In den Vault sichern“ und die Dokument-Karte (Bauplan O, Pakete 6 und 7).
// Dünn: Prüfen, Schreiben, Rücklesen und Löschen macht der Kern. Hier steht nur, was gerade gefragt wird.
import AppKit
import Foundation
import SwiftUI
import TabyCore
import UniformTypeIdentifiers

@MainActor
final class ChatSaveUI: ObservableObject {
  static let shared = ChatSaveUI()

  struct Request: Equatable {
    var threadId: String
    var title: String
    var isMain: Bool
  }

  /// Wohin die Ordnerwahl ihr Ergebnis gibt.
  /// `settingChat` und `settingDocument`: Standardordner in den Einstellungen (nur unterhalb des Lumi-Ordners).
  enum Target: Equatable {
    case chat, document(String), settingChat, settingDocument
    var isSetting: Bool { self == .settingChat || self == .settingDocument }
    var purpose: VaultFolderPurpose {
      switch self {
      case .chat, .settingChat: return .chat
      case .document, .settingDocument: return .document
      }
    }
  }

  /// Was gefragt wird, wenn die Datei oder Notiz schon da ist.
  struct Conflict: Equatable {
    enum Kind: Equatable { case chat, documentVault(id: String, folder: String?), documentNote(String) }
    var kind: Kind
    var title: String
    var detail: String
    var fileName: String
    var allowAppend: Bool
    var selected: WriteConflict = .newFile
    /// Für „Unterschiede“: die vorhandene Datei (Größe, Stand, erste Zeilen als Fremdtext) und die ersten Zeilen der neuen Fassung.
    var existing: ExistingFileInfo?
    var newBytes: Int?
    var newLines: [String] = []
    var showDiff = false
  }

  struct Toast: Equatable {
    var text: String
    /// Absoluter Pfad der Datei (für „Öffnen“ und „Im Finder zeigen“); nil bei Notizen.
    var path: String?
    var noteId: String?
    /// Nur wenn Lumi die Datei neu angelegt hat und der Chat noch da ist; sonst bietet der Toast kein „Rückgängig“ an.
    var undo: ChatSaveLogic.UndoStamp?
  }

  @Published var request: Request?
  @Published var folder = ""
  @Published var fileName = ""
  @Published var includeTools = false
  @Published var deleteAfter = false
  @Published private(set) var preview: (lines: [String], more: Int) = ([], 0)
  @Published var choosing: Target?
  @Published private(set) var choices: [VaultFolderChoice] = []
  @Published var picked = ""
  @Published private(set) var busy = false
  @Published var error: String?
  @Published var conflict: Conflict?
  @Published var toast: Toast?
  /// Löschbericht nach „Sichern und löschen“ (nur wenn es etwas zu sagen gibt), im selben Dialog wie beim Löschen.
  @Published var deleteResult: ChatDeleteResult?
  @Published var newFolderOpen = false
  @Published var newFolderName = ""
  @Published var folderError: String?
  private var toastTask: Task<Void, Never>?

  init(request: Request? = nil, folder: String = "", fileName: String = "", includeTools: Bool = false, deleteAfter: Bool = false,
       preview: (lines: [String], more: Int) = ([], 0), choosing: Target? = nil, choices: [VaultFolderChoice] = [], picked: String = "",
       error: String? = nil, conflict: Conflict? = nil, toast: Toast? = nil, newFolderOpen: Bool = false, newFolderName: String = "",
       folderError: String? = nil, deleteResult: ChatDeleteResult? = nil) {
    self.newFolderOpen = newFolderOpen; self.newFolderName = newFolderName; self.folderError = folderError; self.deleteResult = deleteResult
    self.request = request; self.folder = folder; self.fileName = fileName; self.includeTools = includeTools; self.deleteAfter = deleteAfter
    self.preview = preview; self.choosing = choosing; self.choices = choices; self.picked = picked; self.error = error
    self.conflict = conflict; self.toast = toast
  }

  // MARK: Sichern-Dialog

  func open(_ t: ChatThread, model: AppModel) {
    guard let s = model.state?.settings else { return }
    request = Request(threadId: t.id, title: t.title, isMain: t.kind == .main)
    folder = ChatSaveLogic.chatFolder(s)
    fileName = ChatSaveLogic.defaultFileName(t.title)
    includeTools = false; deleteAfter = false; error = nil; conflict = nil
    preview = ([], 0)
    Task { await refreshPreview(model: model) }
  }

  func close() { guard !busy else { return }; request = nil; error = nil; conflict = nil; choosing = nil }

  func refreshPreview(model: AppModel) async {
    guard let id = request?.threadId else { return }
    if case .ok(let md) = await model.services.chatMarkdown(id, includeTools: includeTools) {
      preview = ChatSaveLogic.previewLines(md)
    }
  }

  func save(model: AppModel, chat: ChatController = .shared, mode: WriteConflict = .ask) async {
    guard let req = request, !busy else { return }
    busy = true; error = nil
    let r = await model.services.chatSaveToVaultResult(req.threadId, folder: folder, fileName: fileName, includeTools: includeTools,
                                                       deleteAfter: deleteAfter && !req.isMain, onConflict: mode)
    busy = false
    switch r {
    case .ok(let result):
      let hit = result.file
      let deleted = deleteAfter && !req.isMain
      let vault = model.state?.settings.markdownVaultPath ?? ""
      let abs = hit.path.hasPrefix("/") ? hit.path : ChatSaveLogic.absolute(vault: vault, relative: hit.path)
      request = nil; conflict = nil
      if deleted { await afterDelete(req.threadId, model: model, chat: chat) }
      await model.refresh()
      if deleted {
        // Der Chat ist weg: nichts mehr zurückzunehmen, und der Toast sagt das ehrlich.
        show(Toast(text: ChatSaveLogic.deletedNoUndo, path: abs))
        let lines = result.deleted.map(ChatHistoryLogic.resultLines) ?? []
        if !lines.isEmpty { deleteResult = ChatDeleteResult(title: ChatSaveLogic.deletedResultTitle(req.title), lines: lines) }
      } else {
        // Rückgängig nur für eine neu angelegte Datei: bei Ersetzen und Anhängen gäbe es kein „vorher“, das der Papierkorb zurückbringt.
        let fresh = mode == .ask || mode == .newFile
        show(Toast(text: ChatSaveLogic.savedToast(deleted: false), path: abs, undo: fresh ? ChatSaveLogic.undoStamp(path: abs) : nil))
      }
    case .failure(let code, let msg):
      if code == "EXISTS" {
        let name = ChatSaveLogic.withMd(fileName)
        var md: String?
        if case .ok(let t) = await model.services.chatMarkdown(req.threadId, includeTools: includeTools) { md = t }
        let info = await model.services.vaultFileInfo(folder: folder, fileName: fileName)
        conflict = Conflict(kind: .chat, title: ChatSaveLogic.conflictTitle(name: name, folder: folder, note: false),
                            detail: msg, fileName: name, allowAppend: false, existing: info, newBytes: md?.utf8.count,
                            newLines: ChatSaveLogic.differenceLines(md.map { $0.split(separator: "\n", omittingEmptySubsequences: true).map(String.init) } ?? preview.lines))
      } else {
        error = msg
        if code == "SAVED_NOT_DELETED" { request = nil; await model.refresh(); model.showFlash(TabyNotification(title: "Gesichert, nicht gelöscht", body: msg)) }
      }
    }
  }

  /// „Rückgängig“ im Toast: die eben geschriebene Datei, falls unverändert, in den Papierkorb (nie löschen).
  func undoSave(model: AppModel) {
    guard let u = toast?.undo else { return }
    let outcome = ChatSaveLogic.undoSave(u, vault: model.state?.settings.markdownVaultPath ?? "")
    show(Toast(text: ChatSaveLogic.undoText(outcome)))
  }

  /// Wie nach „Löschen“: Entwürfe und Meeting-Sitzung des Chats vergessen, in den Hauptchat wechseln, wenn man darin war.
  private func afterDelete(_ id: String, model: AppModel, chat: ChatController) async {
    let activeBefore = ChatController.activeThread(model)
    chat.forget(thread: id, model); MeetingChatSession.shared.forget(thread: id)
    if activeBefore == id {
      _ = await model.services.chatSwitch("main")
      chat.input = ""
    }
    await model.refresh()
    chat.swapDraft(from: activeBefore, to: ChatController.activeThread(model))
  }

  func resolveConflict(model: AppModel, chat: ChatController = .shared) async {
    guard let c = conflict else { return }
    let mode = c.selected
    conflict = nil
    switch c.kind {
    case .chat: await save(model: model, chat: chat, mode: mode)
    case .documentVault(let id, let f): await saveDocumentToVault(id, folder: f, mode: mode, model: model)
    case .documentNote(let id): await saveDocumentToNotes(id, mode: mode, model: model)
    }
  }

  // MARK: Ordnerwahl

  func chooseFolder(_ target: Target, current: String, model: AppModel) async {
    choices = await loadChoices(target, model: model)
    picked = choices.contains { $0.path == current } ? current : (choices.first { $0.isDefault }?.path ?? choices.first?.path ?? current)
    newFolderOpen = false; newFolderName = ""; folderError = nil
    choosing = target
  }

  /// Einstellungen: nur unterhalb des Lumi-Ordners (die Standardordner sind relativ dazu), nie der Lumi-Ordner selbst.
  private func loadChoices(_ target: Target, model: AppModel) async -> [VaultFolderChoice] {
    let all = await model.services.vaultFolderChoices(purpose: target.purpose)
    guard target.isSetting else { return all }
    let lumi = ChatSaveLogic.lumiFolder(model.state?.settings ?? TabySettings.defaults)
    return all.filter { $0.group == .memory && $0.path.hasPrefix(lumi + "/") }
  }

  func openNewFolder() { newFolderName = ""; folderError = nil; newFolderOpen = true }

  /// „Neuer Ordner“ unter dem gewählten Ordner; nur auf Klick. Der Kern bereinigt den Namen und lehnt Ausbrüche ab.
  func createFolder(model: AppModel) async {
    let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let target = choosing, !busy, !name.isEmpty, !picked.isEmpty else { return }
    busy = true; folderError = nil
    let r = await model.services.vaultCreateFolder(parent: picked, name: name)
    busy = false
    switch r {
    case .ok(let made):
      var list = await loadChoices(target, model: model)
      if !list.contains(where: { $0.path == made.path }) { list.append(made) }
      choices = list
      picked = made.path
      newFolderOpen = false; newFolderName = ""
    case .failure(_, let msg):
      folderError = msg
    }
  }

  func applyFolder(model: AppModel) async {
    guard let target = choosing else { return }
    choosing = nil
    switch target {
    case .chat: folder = picked
    case .document(let id): await saveDocumentToVault(id, folder: picked, mode: .ask, model: model)
    case .settingChat, .settingDocument: break   // die Einstellungsseite übernimmt `picked` selbst
    }
  }

  // MARK: Dokumente

  func saveDocumentToVault(_ id: String, folder: String?, mode: WriteConflict, model: AppModel) async {
    guard !busy else { return }
    busy = true
    let r = await model.services.saveDocumentToVault(id, folder: folder, onConflict: mode)
    busy = false
    let vault = model.state?.settings.markdownVaultPath ?? ""
    switch r {
    case .ok(let hit):
      await model.refresh()
      show(Toast(text: "Im Vault abgelegt", path: hit.path.hasPrefix("/") ? hit.path : ChatSaveLogic.absolute(vault: vault, relative: hit.path)))
    case .failure(let code, let msg):
      if code == "EXISTS" {
        let doc = model.state?.chatDocuments.first { $0.id == id }
        let base = ChatSaveLogic.defaultFileName(doc?.title ?? "Dokument")
        let name = ChatSaveLogic.withMd(base)
        let target = folder ?? ChatSaveLogic.documentFolder(model.state?.settings ?? TabySettings.defaults)
        let info = await model.services.vaultFileInfo(folder: target, fileName: base)
        conflict = Conflict(kind: .documentVault(id: id, folder: folder), title: ChatSaveLogic.conflictTitle(name: name, folder: target, note: false),
                            detail: msg, fileName: name, allowAppend: true, existing: info, newBytes: doc.map { $0.content.utf8.count },
                            newLines: ChatSaveLogic.differenceLines((doc?.content ?? "").split(separator: "\n", omittingEmptySubsequences: true).map(String.init)))
      } else {
        model.showFlash(TabyNotification(title: "Nicht abgelegt", body: msg))
      }
    }
  }

  func saveDocumentToNotes(_ id: String, mode: WriteConflict, model: AppModel) async {
    guard !busy else { return }
    busy = true
    let r = await model.services.saveDocumentToNotes(id, onConflict: mode)
    busy = false
    switch r {
    case .ok(let note):
      await model.refresh()
      show(Toast(text: "In Notizen gespeichert", path: nil, noteId: note.id))
    case .failure(let code, let msg):
      if code == "EXISTS" {
        let doc = model.state?.chatDocuments.first { $0.id == id }
        conflict = Conflict(kind: .documentNote(id), title: ChatSaveLogic.conflictTitle(name: doc?.title ?? "Dokument", folder: nil, note: true),
                            detail: msg, fileName: doc?.title ?? "", allowAppend: false)
      } else {
        model.showFlash(TabyNotification(title: "Nicht gespeichert", body: msg))
      }
    }
  }

  func copyDocument(_ id: String, model: AppModel) async {
    guard case .ok(let text) = await model.services.documentMarkdown(id) else { return }
    Self.copy(text)
    show(Toast(text: "Kopiert"))
  }

  func copyChat(_ id: String, model: AppModel) async {
    guard case .ok(let text) = await model.services.chatMarkdown(id, includeTools: false) else { return }
    Self.copy(text)
    show(Toast(text: "Chat als Markdown kopiert"))
  }

  func saveChatAsFile(_ t: ChatThread, model: AppModel) async {
    guard case .ok(let text) = await model.services.chatMarkdown(t.id, includeTools: false) else { return }
    Self.askFile(name: ChatSaveLogic.defaultFileName(t.title), text: text)
  }

  func saveDocumentAsFile(_ id: String, title: String, model: AppModel) async {
    guard case .ok(let text) = await model.services.documentMarkdown(id) else { return }
    Self.askFile(name: ChatSaveLogic.defaultFileName(title), text: text)
  }

  // MARK: Hilfen

  static func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }

  /// Der Nutzer wählt Ort und Name selbst im Systemdialog; Lumi bekommt nur das Ergebnis.
  static func askFile(name: String, text: String) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = ChatSaveLogic.withMd(name)
    panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
    panel.canCreateDirectories = true
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try? Data(text.utf8).write(to: url, options: .atomic)
  }

  static func reveal(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
  static func openFile(_ path: String) { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }

  func show(_ t: Toast) {
    toast = t
    toastTask?.cancel()
    toastTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 8_000_000_000)
      guard !Task.isCancelled else { return }
      self?.toast = nil
    }
  }

  func dismissToast() { toastTask?.cancel(); toast = nil }
}
