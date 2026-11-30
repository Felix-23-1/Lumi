// Harness im Agenten-Reiter: Projektwahl im Lumi-Ordner für neue Aufgaben und Hilfen rund um die Läufe.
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

  /// Gewähltes Projekt, solange es im Lumi-Ordner liegt und existiert; sonst der Lumi-Ordner selbst
  /// (alte Werte von der freien Ordnerwahl fallen so still auf den Lumi-Ordner zurück).
  static func currentFolder(_ stored: String, workspace: AgentWorkspace = .live) -> String {
    var isDir: ObjCBool = false
    let ok = !stored.isEmpty && workspace.contains(stored)
      && FileManager.default.fileExists(atPath: stored, isDirectory: &isDir) && isDir.boolValue
    return ok ? stored : workspace.root
  }
}

/// Lumi-Ordner und Projektwahl für neue Aufgaben (gemeinsam mit dem Kontrollfeld über „lumi.agent.directory“).
/// Eine freie Ordnerwahl gibt es nicht: Agenten arbeiten nur in `~/Lumi Agenten` oder einem Projekt darin.
struct AgentWorkspaceBar: View {
  @AppStorage("lumi.agent.directory") private var directory = ""
  @Environment(\.tabySnapshot) private var snapshot
  @State private var projects: [String] = []
  @State private var creating = false
  @State private var name = ""
  @State private var problem: String?
  private let workspace = AgentWorkspace.live

  var body: some View {
    let current = AgentRunLogic.currentFolder(directory)
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Text("Ordner: \(AgentWorkspace.folderName)").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        Button("Im Finder zeigen") { reveal() }.buttonStyle(RuhigLinkStyle(muted: true))
      }
      HStack(spacing: 8) {
        if snapshot {
          picker(AgentRunLogic.folderName(current))
        } else {
          Menu {
            Button(AgentWorkspace.folderName) { directory = "" }
            ForEach(projects, id: \.self) { p in Button(p) { directory = workspace.root + "/" + p } }
            Divider()
            Button("Projektordner anlegen …") { creating = true }
          } label: { picker(AgentRunLogic.folderName(current)) }
          .menuStyle(.borderlessButton)
          .fixedSize()
          .help("Projekt im Lumi-Ordner, in dem der Agent arbeitet")
          .onAppear { projects = workspace.projects() }
        }
        Button("Projektordner anlegen") { creating = true }.buttonStyle(RuhigLinkStyle())
      }
      if creating {
        RuhigField(placeholder: "Name des Projektordners", text: $name, icon: "folder.badge.plus", onSubmit: create) {
          Button("Abbrechen") { creating = false; name = ""; problem = nil }.buttonStyle(RuhigLinkStyle(muted: true))
        }
        .frame(maxWidth: 360)
      }
      if let problem {
        Text(problem).font(.system(size: 12)).foregroundStyle(Theme.warn)
      }
    }
  }

  private func picker(_ title: String) -> some View {
    Label(title, systemImage: "folder")
      .font(.system(size: 12))
      .foregroundStyle(Theme.text)
      .lineLimit(1)
  }

  private func reveal() {
    do { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: try workspace.ensure())]) }
    catch { problem = "Der Lumi-Ordner ließ sich nicht anlegen." }
  }

  private func create() {
    do {
      directory = try workspace.createProject(name)
      projects = workspace.projects()
      creating = false; name = ""; problem = nil
    } catch let e as AgentWorkspace.ProjectProblem {
      problem = e.message
    } catch {
      problem = "Der Projektordner ließ sich nicht anlegen."
    }
  }
}
