// Harness im Agenten-Reiter: Ordnerwahl für neue Aufgaben und Hilfen rund um die Läufe.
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

/// Ordnerwahl für neue Aufgaben (gemeinsam mit dem Kontrollfeld über „lumi.agent.directory“).
struct AgentFolderButton: View {
  @AppStorage("lumi.agent.directory") private var directory = ""

  var body: some View {
    Button { chooseFolder() } label: {
      Label(directory.isEmpty ? "Ordner wählen …" : AgentRunLogic.folderName(directory), systemImage: "folder")
        .lineLimit(1)
    }
    .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
    .help(directory.isEmpty ? "Projektordner, in dem der Agent arbeitet" : directory)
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
}
