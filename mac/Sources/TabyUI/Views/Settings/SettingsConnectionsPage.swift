// Seite „Verbindungen“: zentrale Übersicht aller Dienste (Gruppen, Suche) mit der Einrichtung unter der Zeile.
import AppKit
import SwiftUI
import TabyCore

extension SettingsView {
  /// Zentrale Übersicht: Suchfeld, Gruppen, Zeilen mit Status. Ein Klick auf eine Zeile öffnet die Einrichtung darunter
  /// oder die passende Seite.
  var connectionsSection: some View {
    let state = privacyState ?? model.state ?? AppState()
    let groups = ConnectionHubLogic.filtered(ConnectionHubLogic.hub(state, hermes: hermesInfo), query: hubQuery)
    return VStack(alignment: .leading, spacing: 0) {
      RuhigField(placeholder: "Dienst suchen …", text: $hubQuery, icon: "magnifyingglass", showsReturn: false) { EmptyView() }
        .padding(.bottom, 4)
      if groups.isEmpty {
        Text("Kein Dienst gefunden.").font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.top, 16)
      }
      ForEach(groups) { group in
        hubTitle(group.title)
        ForEach(group.cards) { card in
          ConnectionRow(card: card, onOpen: { p in openFromHub(card.id, p) },
                        onObsidian: { chooseVaultFolder() }, flat: true,
                        onPanel: { id in withAnimation(Theme.spring) { hubOpen = hubOpen == id ? nil : id } })
          if hubOpen == card.id {
            hubPanel(card.id, state: state).padding(.bottom, 8).transition(.opacity)
          }
          Rectangle().fill(Theme.hairline).frame(height: 1)
        }
      }
    }
    .calm(Theme.spring, value: hubOpen)
    .task {
      guard hubPreview == nil else { hermesInfo = HermesInfo(found: hubPreview!.found, connected: hubPreview!.connected); return }
      let d = HermesConnector.detect()
      hermesInfo = HermesInfo(found: d.found, connected: HermesConnector.status(configPath: d.configPath).connected)
    }
  }

  /// Eine Zeile will eine andere Seite öffnen. In den Einstellungen wechselt die Seite. Eingebettet (Erweiterungen) klappen die
  /// MCP-Zeilen ihre Einrichtung unter der Zeile auf; alles andere öffnet die Einstellungen auf der Seite.
  func openFromHub(_ cardId: String, _ p: SettingsPage) {
    guard layout == .embedded else { withAnimation(Theme.spring) { page = p }; return }
    if p == .connect, cardId == "mcp" || cardId == "mcp-servers" {
      withAnimation(Theme.spring) { hubOpen = hubOpen == cardId ? nil : cardId }
    } else {
      SettingsPage.requested = p
      model.onOpenTab?(.settings)
    }
  }

  /// Die Serverliste zeigen: eingebettet unter der Zeile, sonst die Seite „Export & Schnittstellen“.
  func showServers() {
    withAnimation(Theme.spring) { if layout == .embedded { hubOpen = "mcp-servers" } else { page = .connect } }
  }

  private func hubTitle(_ text: String) -> some View {
    RuhigCap(text: text)
      .padding(.top, 22).padding(.bottom, 4)
  }

  @ViewBuilder
  private func hubPanel(_ id: String, state: AppState) -> some View {
    switch id {
    case "obsidian":
      ObsidianCard(form: $form, noteCount: state.vaultNoteCount, onChoose: { chooseVaultFolder() }, onSave: { commit() })
    case "shares":
      ShareCard(shares: form.networkShares, states: state.shareStates, onToggle: { id, mounted in await toggleShare(id, mounted: mounted) },
                onSave: { saveShare($0) }, onDelete: { id in await deleteShare(id) })
    case "cal-apple", "cal-caldav", "cal-ics":
      sourcesSection
    case "reminders":
      remindersSection
    case "music":
      MusicSettingsView(mode: .setup)
    case "mail-apple", "mail-imap":
      mailSection
    case "notion":
      VStack(alignment: .leading, spacing: 10) {
        notionTasksSection
        notionStatusMapSection
      }
    case "microsoft":
      SettingsMicrosoftCard(form: $form, account: state.settings.microsoftAccount)
    case "hermes":
      HermesPanel(preview: hubPreview, remote: $form.connections.remoteMCPEnabled, remoteWrite: $form.connections.remoteMCPWrite,
                  viaRelay: $form.connections.hermesViaRelay,
                  relayReady: form.connections.relayEnabled && form.connections.relayAssistant && !form.connections.relayURL.trimmingCharacters(in: .whitespaces).isEmpty,
                  apiURL: $form.connections.hermesApiURL, confirmMode: $form.connections.hermesConfirm, answerForeign: $form.connections.hermesAnswerForeign, onChange: { hermesInfo = $0 })
    case "agentteam":
      AgentTeamPanel(url: $form.connections.agentTeamURL, decideAll: $form.connections.agentTeamDecideAll, mailFull: $form.connections.agentTeamMailFull,
                     connections: form.connections, previewNote: hubPreview?.testOutput,
                     previewIP: hubPreview == nil ? nil : "100.101.102.103", previewToken: hubPreview == nil ? nil : "demo-token-nicht-echt", previewTokenShown: false)
    case "webhooks":
      WebhooksPanel(webhooks: $form.connections.webhooks, incoming: $form.connections.incomingWebhook,
                    tailnet: $form.connections.incomingWebhookTailscale)
    case "telegram":
      TelegramPanel(enabled: $form.connections.telegramEnabled, allowedChats: $form.connections.telegramAllowedChats,
                    access: $form.connections.telegramAccess, reminders: $form.connections.telegramReminders,
                    reminderLead: $form.connections.telegramReminderLead, pinEnabled: $form.connections.telegramPinEnabled,
                    relayEnabled: $form.connections.relayEnabled, relayURL: $form.connections.relayURL,
                    relayAssistant: $form.connections.relayAssistant, relayAssistantModel: $form.connections.relayAssistantModel)
    case "mcp":
      mcpSection
    case "mcp-servers":
      externalServersSection
    case "applenotes":
      HubTogglePanel(title: "Apple Notizen", hint: "Lumi darf Notizen lesen und neue anlegen.",
                     note: "macOS fragt beim ersten Zugriff nach der Freigabe.", isOn: $form.connections.appleNotesEnabled)
    case "shortcuts":
      HubTogglePanel(title: "Kurzbefehle im Chat", hint: "Lumi darf Apple-Kurzbefehle starten. Jeder Start braucht deine Bestätigung.",
                     note: nil, isOn: $form.connections.shortcutsInChat)
    default:
      if id.hasPrefix("catalog-"), let entry = MCPCatalog.entry(String(id.dropFirst("catalog-".count))) {
        CatalogPanel(entry: entry, existing: form.mcpServers.first { $0.id == MCPCatalog.serverId(entry) },
                     onAdd: { server in
                       form.mcpServers.removeAll { $0.id == server.id }
                       form.mcpServers.append(server)
                       showServers()
                     },
                     onRemove: { form.mcpServers.removeAll { $0.id == MCPCatalog.serverId(entry) } },
                     onOpenForm: { showServers() })
      }
    }
  }

  func chooseVaultFolder() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Wählen"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    form.markdownVaultPath = url.path
    commit()
  }
}

/// Obsidian: verbunden = Vault-Ordner gewählt. Lumi schreibt nur in den Unterordner `vaultWriteFolder`.
struct ObsidianCard: View {
  @Binding var form: TabySettings
  let noteCount: Int
  let onChoose: () -> Void
  let onSave: () -> Void
  @State private var folderError: String?
  @State private var folderDone: String?
  @State private var confirmDisconnect = false

  private var connected: Bool { ObsidianLogic.isConnected(path: form.markdownVaultPath) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "book.closed", title: "Obsidian")
      if connected {
        connectedContent
      } else {
        Text("Verbinde deinen Obsidian-Ordner (Vault). Lumi kann dann in deinen Notizen suchen und auf Wunsch Notizen dort ablegen.")
          .font(.system(size: 12)).foregroundStyle(Theme.secondary)
          .fixedSize(horizontal: false, vertical: true)
        HStack {
          Button("Ordner wählen…", action: onChoose)
            .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        }
      }
    }
    .tabyCard()
    .confirmationDialog("Obsidian trennen?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
      Button("Trennen", role: .destructive) {
        form.markdownVaultPath = ""
        onSave()
      }
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Lumi vergisst den Ordner. Deine Notizen in Obsidian bleiben unverändert.")
    }
  }

  private var connectedContent: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "folder").foregroundStyle(Theme.secondary)
        Text((form.markdownVaultPath as NSString).lastPathComponent)
          .font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
        Spacer(minLength: 4)
        Text(ObsidianLogic.noteCountText(noteCount))
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
      Text(form.markdownVaultPath)
        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.tertiary)
        .lineLimit(1).truncationMode(.middle)
      RuhigCap(text: "Ordner im Vault").padding(.top, 8)
      folderRow(title: "Notizen-Ordner",
                detail: ChatSaveLogic.notesFolderDetail(form.vaultNotesFolder),
                action: chooseNotesFolder)
      folderRow(title: "Lumi-Gedächtnis-Ordner",
                detail: "\(form.vaultWriteFolder) · hier schreibt nur Lumi: Erinnerungen, Skills, Gespräche",
                action: chooseMemoryFolder)
      Text("Nur Unterordner dieses Vaults. Ordner außerhalb und Verknüpfungen nach außen werden abgelehnt.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      if let folderError { Banner(symbol: "exclamationmark.triangle.fill", text: folderError, tint: Theme.warn) }
      if let folderDone { Banner(symbol: "checkmark.circle", text: folderDone, tint: Theme.accent) }
      RuhigCap(text: "Gedächtnis und Ablegen").padding(.top, 8)
      PillToggle(title: "Gedächtnis nutzen", isOn: $form.vaultMemory)
      caption("Lumi merkt sich Fakten und Abläufe aus euren Gesprächen und liest sie beim nächsten Mal wieder ein. Gilt für Chat und Agenten. Erinnerungen und Skills legt Lumi ohne Nachfrage an, du kannst jede löschen.")
      PillToggle(title: "Lumi darf Notizen ohne Nachfrage ablegen", isOn: $form.vaultAutoSave)
      caption("Gilt nur für den Lumi-Ordner. Aus: Lumi fragt vor „Neue Notiz“ und „Anhängen“.")
      caption("Nur diese beiden Ordner gehen an deinen Modell-Anbieter: der Notizen-Ordner lesend, wenn Lumi darin sucht, und das Lumi-Gedächtnis. Der Rest deines Vaults verlässt den Mac nicht. Mit Apple Intelligence bleibt alles auf dem Gerät.")
      HStack(spacing: 8) {
        Button("Ordner ändern", action: onChoose)
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Spacer(minLength: 0)
        Button("Trennen") { confirmDisconnect = true }
          .buttonStyle(PillButtonStyle(kind: .danger, compact: true))
      }
    }
  }

  private func caption(_ text: String) -> some View {
    Text(text).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func folderRow(title: String, detail: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
        Text(detail).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(2)
      }
      Spacer(minLength: 4)
      Button("Ordner wählen…", action: action).buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
    }
  }

  private func chooseNotesFolder() {
    guard let url = VaultFolderPanel.pick(vault: form.markdownVaultPath, prompt: "Als Notizen-Ordner") else { return }
    if let e = VaultFolderLogic.notesFolderError(chosen: url.path, vault: form.markdownVaultPath) { folderError = e; folderDone = nil; return }
    folderError = nil
    form.vaultNotesFolder = VaultFolderLogic.relativePath(chosen: url.path, vault: form.markdownVaultPath) ?? ""
    folderDone = "Notizen-Ordner: \(VaultFolderLogic.notesFolderLabel(form.vaultNotesFolder))"
    onSave()
  }

  private func chooseMemoryFolder() {
    guard let url = VaultFolderPanel.pick(vault: form.markdownVaultPath, prompt: "Als Lumi-Ordner") else { return }
    if let e = VaultFolderLogic.memoryFolderError(chosen: url.path, vault: form.markdownVaultPath) { folderError = e; folderDone = nil; return }
    folderError = nil
    form.vaultWriteFolder = VaultFolderLogic.relativePath(chosen: url.path, vault: form.markdownVaultPath) ?? form.vaultWriteFolder
    folderDone = "Lumi-Gedächtnis-Ordner: \(form.vaultWriteFolder)"
    onSave()
  }
}

/// Ordnerwahl-Dialog, der im Vault beginnt.
@MainActor
enum VaultFolderPanel {
  static func pick(vault: String, prompt: String) -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.directoryURL = URL(fileURLWithPath: vault, isDirectory: true)
    panel.prompt = prompt
    return panel.runModal() == .OK ? panel.url : nil
  }
}
