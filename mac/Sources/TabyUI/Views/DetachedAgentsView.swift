// Agenten im eigenen Fenster (ToolWindow): links alle Läufe, in der Mitte Kopf, Verlauf über die
// volle Höhe (Lesebreite 720) und Eingabe (⏎ sendet, ⇧⏎ neue Zeile), rechts das Kontrollfeld.
// Unter 820 pt Fensterbreite blendet sich das Kontrollfeld aus und ist über den Kopf einblendbar.
import SwiftUI
import TabyCore

public struct DetachedAgentsView: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject private var chat: AgentChatState
  @AppStorage("lumi.agent.directory") private var directory = ""
  @Environment(\.tabySnapshot) private var snapshot
  @State private var showPanel = false

  /// Ab dieser Breite steht das Kontrollfeld immer rechts.
  static let panelMinWidth: CGFloat = 820

  /// Nur für Snapshots: feste Läufe statt dem Zustand der App.
  private let previewRuns: [AgentRun]?

  public init() {
    self.init(runs: nil, chat: .shared)
  }

  init(runs: [AgentRun]?, chat: AgentChatState) {
    previewRuns = runs
    _chat = ObservedObject(wrappedValue: chat)
  }

  private var runs: [AgentRun] { previewRuns ?? model.state?.agentRuns ?? [] }
  private var selected: AgentRun? { AgentChatLogic.selected(runs, chat: chat) }
  private var agentConfig: AgentConfig { model.state?.settings.agent ?? AgentConfig() }

  public var body: some View {
    GeometryReader { geo in
      let wide = geo.size.width >= Self.panelMinWidth
      HStack(spacing: 0) {
        sidebar
          .frame(width: 170)
          .frame(maxHeight: .infinity, alignment: .top)
          .background(Color.white.opacity(0.02))
        Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1)
        column(wide: wide)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        if wide || showPanel {
          Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1)
          AgentControlPanel(chat: chat, run: selected)
            .frame(width: 180)
            .padding(14)
            .frame(maxHeight: .infinity, alignment: .top)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .environment(\.tabyDetached, true)
    .environment(\.tabyFillHeight, true)
  }

  // MARK: Leiste mit allen Läufen

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 8) {
      Button { chat.startNew() } label: {
        Label("Neue Aufgabe", systemImage: "plus")
          .font(.system(size: 12, weight: .medium))
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      runList
    }
    .padding(12)
  }

  @ViewBuilder private var runList: some View {
    let list = Array(runs.reversed())
    if snapshot {
      VStack(alignment: .leading, spacing: 2) { ForEach(list) { row($0) } }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    } else {
      ScrollView(.vertical, showsIndicators: true) {
        VStack(alignment: .leading, spacing: 2) { ForEach(list) { row($0) } }
          .frame(maxWidth: .infinity, alignment: .topLeading)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
  }

  private func row(_ run: AgentRun) -> some View {
    let isSelected = !chat.newMode && run.id == selected?.id
    return Button { chat.select(run.id) } label: {
      HStack(spacing: 7) {
        Circle().fill(Self.statusColor(run.status)).frame(width: 7, height: 7)
        Text(AgentRunLogic.title(run))
          .font(.system(size: 12))
          .foregroundStyle(isSelected ? Theme.text : Color.white.opacity(0.6))
          .lineLimit(2)
          .multilineTextAlignment(.leading)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 6)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Color.white.opacity(0.10) : Color.clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(AgentRunLogic.title(run))
  }

  private static func statusColor(_ status: AgentRun.Status) -> Color {
    switch status {
    case .running: Theme.amber
    case .done: Theme.green
    case .failed: Theme.red
    case .stopped: Theme.tertiary
    }
  }

  // MARK: Mitte: Kopf, Verlauf, Eingabe

  private func column(wide: Bool) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      header(wide: wide)
      AgentTranscript(run: selected)
        .frame(maxHeight: .infinity)
      input
    }
    .frame(maxWidth: 720, maxHeight: .infinity)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(16)
  }

  private func header(wide: Bool) -> some View {
    HStack(alignment: .top, spacing: 8) {
      VStack(alignment: .leading, spacing: 3) {
        Text(selected.map(AgentRunLogic.title) ?? "Neue Aufgabe")
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(Theme.text)
          .lineLimit(1)
        Text(meta)
          .font(.system(size: 11.5))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      Spacer(minLength: 0)
      if !wide {
        Button { withAnimation(Theme.spring) { showPanel.toggle() } } label: {
          Image(systemName: "sidebar.trailing")
        }
        .buttonStyle(RoundIconButtonStyle(size: 26))
        .help(showPanel ? "Kontrollfeld ausblenden" : "Kontrollfeld einblenden")
        .accessibilityLabel(showPanel ? "Kontrollfeld ausblenden" : "Kontrollfeld einblenden")
      }
    }
  }

  /// Ordner, Agent und Modus aus den Einstellungen.
  private var meta: String {
    let folder = selected?.directory ?? directory
    let place = folder.isEmpty ? "kein Ordner" : AgentRunLogic.folderName(folder)
    let agent = agentConfig.kind == .codex ? "Codex" : "Claude Code"
    return "\(place) · \(agent) · \(agentConfig.mode.windowLabel)"
  }

  private var input: some View {
    let reply = AgentChatLogic.canReply(selected)
    let running = selected?.isRunning ?? false
    let folder = AgentChatLogic.newTaskFolder(selected, global: directory)
    return VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .bottom, spacing: 8) {
        if snapshot {
          Text(chat.draft.isEmpty ? (reply ? "Antwort an Claude …" : "Neue Aufgabe …") : chat.draft)
            .font(.system(size: 13))
            .foregroundStyle(chat.draft.isEmpty ? Theme.tertiary : Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        } else {
          TextField(reply ? "Antwort an Claude …" : "Neue Aufgabe …", text: $chat.draft, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(Theme.text)
            .lineLimit(1...6)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onKeyPress(keys: [.return]) { press in
              // ⇧⏎ fügt eine Zeile ein; ⏎ allein sendet.
              if press.modifiers.contains(.shift) { return .ignored }
              AgentSend.send(selected, folder: folder, chat: chat, model: model)
              return .handled
            }
        }
        if running {
          Button { AgentSend.stop(selected, model: model) } label: {
            Image(systemName: "stop.fill")
              .font(.system(size: 10, weight: .bold))
              .foregroundStyle(Theme.red)
              .frame(width: 26, height: 26)
              .background(Circle().fill(Theme.red.opacity(0.14)))
          }
          .buttonStyle(.plain)
          .padding(.bottom, 3)
          .help("Lauf stoppen")
        } else {
          let canSend = AgentSend.canSend(selected, chat: chat)
          Button { AgentSend.send(selected, folder: folder, chat: chat, model: model) } label: {
            Image(systemName: "arrow.up")
              .font(.system(size: 12, weight: .bold))
              .foregroundStyle(canSend ? Color.black : Color.white.opacity(0.4))
              .frame(width: 26, height: 26)
              .background(Circle().fill(canSend ? Color.white.opacity(0.9) : Color.white.opacity(0.12)))
          }
          .buttonStyle(.plain)
          .disabled(!canSend)
          .padding(.bottom, 3)
          .help("Senden")
          .accessibilityLabel("Senden")
        }
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 4)
      .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.07)))
      if selected != nil, !reply, !running, chat.error == nil, !folder.isEmpty {
        Text("Startet eine neue Aufgabe in \(AgentRunLogic.folderName(folder))")
          .font(.system(size: 11))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
          .padding(.horizontal, 6)
      }
      if let error = chat.error {
        Text(error)
          .font(.system(size: 11))
          .foregroundStyle(Theme.red.opacity(0.8))
          .lineLimit(3)
          .padding(.horizontal, 6)
      }
    }
  }
}

private extension AgentConfig.Mode {
  /// Gleiche Namen wie in den Einstellungen (Seite „Agenten“).
  var windowLabel: String {
    switch self {
    case .ask: "Fragen"
    case .edits: "Ordner frei"
    case .plan: "Nur planen"
    case .auto: "Auto"
    }
  }
}
