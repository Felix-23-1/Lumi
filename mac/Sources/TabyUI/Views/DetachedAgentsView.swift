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
  private let workspace: AgentWorkspace

  public init() {
    self.init(runs: nil, chat: .shared)
  }

  init(runs: [AgentRun]?, chat: AgentChatState, workspace: AgentWorkspace = .live) {
    previewRuns = runs
    self.workspace = workspace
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
          .background(Theme.surface1)
        Rectangle().fill(Theme.hairline).frame(width: 1)
        column(wide: wide)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        if wide || showPanel {
          Rectangle().fill(Theme.hairline).frame(width: 1)
          AgentControlPanel(chat: chat, run: selected, workspace: workspace)
            .frame(width: 200)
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
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      RuhigCap(text: "Läufe", count: runs.count).padding(.top, 6)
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
      HStack(spacing: 8) {
        RuhigDot(kind: Self.statusKind(run.status))
        Text(AgentRunLogic.title(run))
          .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
          .foregroundStyle(isSelected ? Theme.text : Theme.secondary)
          .lineLimit(1)
          .truncationMode(.tail)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 6)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Theme.surface2 : Color.clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(AgentRunLogic.title(run))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private static func statusKind(_ status: AgentRun.Status) -> RuhigDot.Kind {
    switch status {
    case .running: .accent
    case .done: .off
    case .failed: .warn
    case .stopped: .off
    }
  }

  // MARK: Mitte: Kopf, Verlauf, Eingabe

  private func column(wide: Bool) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      header(wide: wide)
      StopBar(center: model.stop)
      AgentTranscript(chat: chat, run: selected)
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
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(Theme.text)
          .lineLimit(1)
        Text(meta)
          .font(.system(size: 12))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      Spacer(minLength: 0)
      StopButton(center: model.stop)
      if runs.contains(where: { !$0.isRunning }) {
        Button("Verlauf leeren") { Task { await model.services.clearFinishedAgentRuns(); chat.startNew(); await model.refresh() } }
          .buttonStyle(PillButtonStyle(kind: .link, compact: true))
      }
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
    let folder = selected?.directory ?? AgentRunLogic.currentFolder(directory)
    let place = folder.isEmpty ? "kein Ordner" : AgentRunLogic.folderName(folder)
    let agent = agentConfig.kind == .codex ? "Codex" : "Claude Code"
    return "\(place) · \(agent) · \(agentConfig.mode.windowLabel)"
  }

  private var input: some View {
    let reply = AgentChatLogic.canReply(selected)
    let running = selected?.isRunning ?? false
    let locked = model.stop.locked
    let hint = locked ? StopLogic.agentPlaceholder : (reply ? "Antwort an Claude …" : "Neue Aufgabe …")
    let folder = AgentChatLogic.newTaskFolder(selected, global: AgentRunLogic.currentFolder(directory))
    return VStack(alignment: .leading, spacing: 6) {
      if let q = chat.checkpointQuestion {
        CheckpointQuestionCard(question: q) { AgentSend.startAnyway(q, chat: chat, model: model) }
          onCancel: { AgentSend.cancelCheckpoint(q, chat: chat) }
      }
      HStack(spacing: 10) {
        if selected != nil {
          LumiFigure(mood: running ? .thinking : chat.error != nil ? .error : .idle, size: 32, time: snapshot ? 0 : nil)
        }
        if snapshot {
          Text(chat.draft.isEmpty ? hint : chat.draft)
            .font(.system(size: 14))
            .foregroundStyle(chat.draft.isEmpty ? Theme.tertiary : Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
          TextField("", text: $chat.draft, prompt: Text(hint).foregroundColor(Theme.tertiary), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .foregroundStyle(Theme.text)
            .lineLimit(1...6)
            .disabled(locked)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onKeyPress(keys: [.return]) { press in
              // ⇧⏎ fügt eine Zeile ein; ⏎ allein sendet.
              if press.modifiers.contains(.shift) { return .ignored }
              AgentSend.send(selected, folder: folder, chat: chat, model: model, locked: locked)
              return .handled
            }
        }
        if locked { Button("Freigeben") { Task { await model.stop.release() } }.buttonStyle(RuhigLinkStyle()) }
        else { RuhigKbd(key: "⏎").accessibilityHidden(true) }
        if running {
          Button { AgentSend.stop(selected, model: model) } label: { Image(systemName: "stop.fill") }
            .buttonStyle(RoundIconButtonStyle(size: 28))
            .help("Lauf stoppen")
            .accessibilityLabel("Lauf stoppen")
        } else {
          let canSend = AgentSend.canSend(selected, chat: chat, locked: locked)
          Button { AgentSend.send(selected, folder: folder, chat: chat, model: model, locked: locked) } label: { Image(systemName: locked ? "lock.fill" : "arrow.up") }
            .buttonStyle(RoundIconButtonStyle(size: 28, filled: true))
            .disabled(!canSend)
            .help(locked ? "Gesperrt: erst freigeben" : "Senden")
            .accessibilityLabel(locked ? "Gesperrt, erst freigeben" : "Senden")
        }
      }
      .padding(.leading, 11).padding(.trailing, 13)
      .frame(minHeight: 54)
      .modifier(AgentPillBackground())
      if selected != nil, !reply, !running, chat.error == nil, !folder.isEmpty {
        Text("Startet eine neue Aufgabe in \(AgentRunLogic.folderName(folder))")
          .font(.system(size: 12))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
          .padding(.horizontal, 14)
      }
      if let error = chat.error {
        Text(error)
          .font(.system(size: 12))
          .foregroundStyle(Theme.warn)
          .lineLimit(3)
          .padding(.horizontal, 14)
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
