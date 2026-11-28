// Harness im Agenten-Reiter: Auftrag und Ordner wählen, Agent starten, laufende und beendete Läufe sehen und stoppen.
import AppKit
import SwiftUI
import TabyCore

enum AgentRunLogic {
  /// Zustand der Figur eines Laufs; wartet Lumi gerade auf eine Freigabe, wartet der laufende Agent.
  static func botState(_ run: AgentRun, approvalPending: Bool) -> AgentBotState {
    switch run.status {
    case .running: approvalPending ? .waiting : .working
    case .done: .done
    case .failed: .error
    case .stopped: .idle
    }
  }

  static func title(_ run: AgentRun) -> String {
    run.prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? run.prompt
  }

  static func folderName(_ path: String) -> String { URL(fileURLWithPath: path).lastPathComponent }
}

/// Karte „Agent starten“.
struct AgentLauncherCard: View {
  @EnvironmentObject private var model: AppModel
  @AppStorage("lumi.agent.directory") private var directory = ""
  @State private var prompt = ""
  @State private var starting = false
  @State private var error: String?

  private var canStart: Bool { !starting && !directory.isEmpty && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "play.circle", title: "Agent starten",
                    info: "Lumi startet Claude Code in dem Ordner und zeigt dir den Lauf. Aktionen, die eine Freigabe brauchen, fragt Claude Code wie gewohnt hier im Reiter bei dir ab (dafür oben „Einrichten“ wählen). Lumi schaltet diese Rückfragen nie ab. Auftrag und Ordner gehen nur an dein Claude Code, nicht an ein Modell von Lumi.")
      HStack(spacing: 8) {
        Button { chooseFolder() } label: {
          Label(directory.isEmpty ? "Ordner wählen …" : AgentRunLogic.folderName(directory), systemImage: "folder")
            .lineLimit(1)
        }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        .help(directory.isEmpty ? "Projektordner, in dem der Agent arbeitet" : directory)
        Spacer(minLength: 0)
      }
      TextArea(placeholder: "Was soll der Agent tun? z. B. „Lass die Tests laufen und behebe, was fehlschlägt.“", text: $prompt, minHeight: 56)
        .frame(maxHeight: 90)
      HStack(spacing: 8) {
        Button { start() } label: {
          if starting { ProgressView().controlSize(.mini) } else { Label("Starten", systemImage: "play.fill") }
        }
        .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        .disabled(!canStart)
        Spacer(minLength: 0)
      }
      if let error { Banner(symbol: "exclamationmark.triangle.fill", text: error, tint: Theme.red) }
    }
    .tabyCard()
  }

  private func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Wählen"
    if !directory.isEmpty { panel.directoryURL = URL(fileURLWithPath: directory) }
    if panel.runModal() == .OK, let url = panel.url { directory = url.path }
  }

  private func start() {
    starting = true
    error = nil
    let text = prompt, dir = directory
    Task {
      let r = await model.services.startAgentRun(prompt: text, directory: dir)
      await model.refresh()
      withAnimation(Theme.spring) {
        starting = false
        if r.isOk { prompt = "" } else { error = r.errorMessage ?? "Der Agent konnte nicht gestartet werden." }
      }
    }
  }
}

/// Ein Lauf: Figur mit Zustand, Auftrag, letzter Schritt, Stopp bzw. Ergebnis.
struct AgentRunRow: View {
  let run: AgentRun
  let approvalPending: Bool
  let onStop: () -> Void

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      AgentBot(kind: .code, state: AgentRunLogic.botState(run, approvalPending: approvalPending), size: 34)
      VStack(alignment: .leading, spacing: 3) {
        Text(AgentRunLogic.title(run)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(2)
        Text("\(AgentRunLogic.folderName(run.directory)) · seit \(String(run.startedAt.suffix(5))) Uhr")
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
        if run.isRunning {
          Text(approvalPending ? "Wartet auf deine Freigabe" : (run.steps.last ?? "Startet …"))
            .font(.system(size: 12)).foregroundStyle(approvalPending ? Theme.amber : Theme.secondary).lineLimit(1)
        } else if let error = run.error {
          Text(error).font(.system(size: 12)).foregroundStyle(Theme.red).lineLimit(3).textSelection(.enabled)
        } else if run.status == .stopped {
          Text("Gestoppt").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        } else if let result = run.result {
          Text(result).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(6)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
      }
      Spacer(minLength: 4)
      if run.isRunning {
        Button("Stopp", action: onStop).buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
      }
    }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised))
  }
}
