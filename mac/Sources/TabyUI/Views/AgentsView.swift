// Reiter "Agenten": Chat mit Claude Code. Links der Verlauf des gewählten Laufs mit Eingabe,
// rechts ein kleines Kontrollfeld. Claude-Code-Hook einrichten/entfernen; offene Freigaben erscheinen im Verlauf.
// docs/decisions/0005-agents-hooks.md
import SwiftUI
import TabyCore

struct AgentsView: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject private var chat: AgentChatState
  @State private var installed: Bool?
  @State private var busy = false
  @State private var error: String?
  @State private var showDisconnect = false
  @State private var showMore = false
  /// Kontrollfeld liegt in der Seitenspalte der Insel; dann bleibt im Reiter nur der Chat.
  @Environment(\.agentControlsInSidePane) private var controlsInSidePane

  /// Nur für Snapshots: feste Läufe statt dem Zustand der App.
  private let previewRuns: [AgentRun]?

  init(installed: Bool? = nil, runs: [AgentRun]? = nil, chat: AgentChatState = .shared) {
    _installed = State(initialValue: installed)
    previewRuns = runs
    _chat = ObservedObject(wrappedValue: chat)
  }

  private var runs: [AgentRun] { previewRuns ?? model.state?.agentRuns ?? [] }
  private var selected: AgentRun? { AgentChatLogic.selected(runs, chat: chat) }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      PageHeader(title: "Agenten", subtitle: "Claude Code") {
        HStack(spacing: 6) {
          Button {
            withAnimation(Theme.spring) { showMore.toggle() }
          } label: {
            Image(systemName: "ellipsis")
          }
          .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
          .help("Meldungen aus Claude Code und Hinweise zum Einrichten")
          installButton
            .help("Hier bestätigst du Aktionen deiner KI-Programmierer (z. B. Claude Code), ohne das Terminal zu öffnen.")
        }
      }
      if showMore { noticeCard.transition(.opacity) }
      if installed == false {
        Text("Noch nicht eingerichtet. Freigaben fragt Claude Code erst hier, wenn du oben „Einrichten“ wählst.")
          .font(.system(size: 11))
          .foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
      }
      if runs.count > 1 {
        AgentRunChips(runs: runs, selectedId: selected?.id) { id in chat.select(id) }
      }
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 8) {
          AgentTranscript(run: selected)
          AgentInputBar(chat: chat, run: selected)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        if !controlsInSidePane {
          AgentControlPanel(chat: chat, run: selected).frame(width: 130)
        }
      }
      if let error { Banner(symbol: "exclamationmark.triangle.fill", text: error, tint: Theme.red) }
    }
    .animation(Theme.spring, value: installed)
    .animation(Theme.spring, value: showMore)
    .task {
      if installed == nil { installed = await model.services.agentsInstalled() }
    }
    .confirmationDialog("Verbindung zu Claude Code trennen?", isPresented: $showDisconnect, titleVisibility: .visible) {
      Button("Verbindung trennen", role: .destructive) { toggle() }
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Lumi entfernt seine Zeile aus den Einstellungen von Claude Code. Freigaben fragt Claude Code dann wieder im Terminal.")
    }
  }

  private var installButton: some View {
    Button {
      if installed == true { showDisconnect = true } else { toggle() }
    } label: {
      if installed == true {
        Label("Verbindung trennen", systemImage: "minus.circle")
      } else {
        Label("Einrichten", systemImage: "plus.circle.fill")
      }
    }
    .buttonStyle(PillButtonStyle(kind: installed == true ? .ghost : .primary, compact: true))
    .fixedSize()
    .disabled(busy || installed == nil)
  }

  /// Meldungen und Hinweise zum Einrichten (über den „···“-Knopf).
  private var noticeCard: some View {
    VStack(alignment: .leading, spacing: 6) {
      PillToggle(title: "Meldungen aus Claude Code", isOn: noticeBinding)
      Text("Lumi poppt auf, wenn Claude auf dich wartet oder fertig ist.")
        .font(.system(size: 11))
        .foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
      Text("Einrichten ergänzt eine Zeile in ~/.claude/settings.json. Du kannst sie jederzeit wieder entfernen.")
        .font(.system(size: 11))
        .foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .tabyCard()
  }

  private var noticeBinding: Binding<Bool> {
    Binding(
      get: { model.state?.settings.claudeNotify ?? true },
      set: { value in
        Task {
          _ = await model.services.updateSettings(SettingsPatch(claudeNotify: value), apiKey: nil)
          await model.refresh()
        }
      }
    )
  }

  private func toggle() {
    busy = true
    error = nil
    Task {
      if installed == true {
        await model.services.agentsUninstall()
        installed = false
      } else {
        let r = await model.services.agentsInstall()
        if r.isOk {
          installed = true
          model.react(.celebrate)
        } else {
          error = r.errorMessage
          model.react(.failed(r.errorMessage ?? ""))
        }
      }
      busy = false
    }
  }
}

/// Freigabe-Karte im Stil der Insel: Status-Punkt, Werkzeug, Befehl in
/// Mono-Kapsel, Arbeitsordner, graues "Ablehnen" und weißes "Erlauben".
struct AgentRequestCard: View {
  let request: AgentPermissionRequest
  let onDecide: (AgentPermissionDecision) -> Void

  var body: some View {
    let preview = AgentLogic.preview(request.toolInput)
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 7) {
        AgentBot(kind: .code, state: .waiting, size: 30)
        Text(request.toolName).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.text)
        Text(AgentLogic.headline(request.toolName)).font(.system(size: 13)).foregroundStyle(Theme.secondary)
          .lineLimit(1)
      }
      HStack(alignment: .top, spacing: 6) {
        if preview.isCommand {
          Text("$").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.tertiary)
        }
        Text(preview.text)
          .font(.system(size: 12, design: .monospaced))
          .foregroundStyle(Theme.text)
          .lineLimit(4)
          .textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 7)
      .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.capsule))
      .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
      if let cwd = AgentLogic.shortPath(request.cwd) {
        Label(cwd, systemImage: "folder")
          .font(.system(size: 11))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      HStack(spacing: 8) {
        Button {
          onDecide(AgentPermissionDecision(behavior: .deny, message: AgentLogic.denyMessage))
        } label: {
          HStack(spacing: 6) { Text("Ablehnen"); shortcutHint("⌘.") }
        }
        .buttonStyle(PillButtonStyle(kind: .secondary))
        // Mit ⌘: einzelne Buchstaben lösten beim Tippen in anderen Apps versehentlich aus.
        .keyboardShortcut(".", modifiers: [.command])
        Button {
          onDecide(AgentPermissionDecision(behavior: .allow))
        } label: {
          HStack(spacing: 6) { Text("Erlauben"); shortcutHint("⌘⏎", dark: true) }
        }
        .buttonStyle(PillButtonStyle(kind: .primary))
        .keyboardShortcut(.return, modifiers: [.command])
        Spacer()
      }
    }
    .tabyCard(tint: Theme.amber, padding: 14)
  }

  /// Tastenkürzel als lesbare Kapsel (größer als die KeyCap-Vorlage).
  private func shortcutHint(_ key: String, dark: Bool = false) -> some View {
    Text(key)
      .font(.system(size: 11, weight: .semibold, design: .rounded))
      .foregroundStyle(dark ? Color.black.opacity(0.7) : Theme.text.opacity(0.85))
      .padding(.horizontal, 4)
      .frame(minWidth: 18, minHeight: 16)
      .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(dark ? Color.black.opacity(0.3) : Color.white.opacity(0.3), lineWidth: 1))
  }
}
