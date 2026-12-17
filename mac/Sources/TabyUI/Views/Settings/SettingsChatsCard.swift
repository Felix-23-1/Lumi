// Einstellungen → Allgemein → „Chats“ (Bauplan O, Paket 5): Verlauf speichern (Aus/7/30/90/Immer), Verlauf im Chat zeigen,
// Gesprächs-Zusammenfassungen im Vault und „Alle Chats löschen“ mit demselben ehrlichen Dialog wie im Chat.
import SwiftUI
import TabyCore

extension SettingsView {
  var chatsSection: some View {
    let threads = model.state?.chatThreads ?? []
    let messages = threads.reduce(0) { $0 + $1.messageCount }
    return VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "bubble.left.and.bubble.right", title: "Chats")
      FieldRow(label: "Chatverlauf speichern", info: ChatHistoryLogic.retentionHint(form.chatHistoryDays)) {
        RuhigSeg(items: ChatHistoryLogic.retention.map { (id: $0.id, title: $0.title) }, selected: form.chatHistoryDays) {
          form.chatHistoryDays = $0
        }
      }
      Text(ChatHistoryLogic.retentionHint(form.chatHistoryDays))
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      PillToggle(title: "Verlauf im Chat zeigen", isOn: $form.chatHistorySidebar)
      Text("Liste links beim Öffnen des Chats. Umschalten mit ⌘⇧H.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      PillToggle(title: "Gesprächs-Zusammenfassungen im Vault", isOn: $form.vaultMemory)
      Text("Kurze Stichpunkte je Chat unter Lumi/Gespräche (Gedächtnis). Gelöschte Chats werden dort mit entfernt.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      RuhigCap(text: "Ablegen im Vault").padding(.top, 8)
      FieldRow(label: "Gesicherte Chats", info: ChatSaveLogic.chatFolderInfo(lumi: ChatSaveLogic.lumiFolder(form))) {
        RuhigField(placeholder: "Chats", text: $form.chatSaveFolder, icon: "folder", showsReturn: false)
      }
      FieldRow(label: "Dokumente aus dem Chat", info: ChatSaveLogic.documentFolderInfo(lumi: ChatSaveLogic.lumiFolder(form))) {
        RuhigField(placeholder: "Dokumente", text: $form.documentFolder, icon: "folder", showsReturn: false)
      }
      Text(ChatSaveLogic.writeNote)
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      RuhigCap(text: "Alle Chats löschen").padding(.top, 8)
      Text(ChatHistoryLogic.deleteAllHint(chats: max(1, threads.count), messages: messages))
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      Button("Alle löschen …") { ChatHistoryUI.shared.askDelete(.all(chats: max(1, threads.count), messages: messages)) }
        .buttonStyle(PillButtonStyle(kind: .danger, compact: true))
        .accessibilityLabel("Alle Chats löschen")
    }
    .tabyCard()
  }

  /// Dialog „Alle Chats löschen“ über der Einstellungsseite (derselbe wie im Chat).
  @ViewBuilder var chatDeleteOverlay: some View {
    ChatSettingsDialogs(ui: ChatHistoryUI.shared, state: model.state ?? AppState())
  }
}

struct ChatSettingsDialogs: View {
  @ObservedObject var ui: ChatHistoryUI
  let state: AppState
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ZStack {
      if case .all(let chats, let messages)? = ui.delete {
        ChatScrim { ui.cancelDelete() }
        ChatDeleteDialog(text: ChatHistoryLogic.deleteAllText(count: chats, messages: messages, backupDays: state.settings.backupRetentionDays,
                                                                vaultOn: !state.settings.markdownVaultPath.isEmpty), ui: ui) {
          Task { await ui.confirmDelete(model: model) }
        }
        .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 48)
      }
      if let r = ui.result {
        ChatScrim { ui.result = nil }
        ChatResultDialog(result: r) { ui.result = nil }
          .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 48)
      }
    }
  }
}
