// Prüfungen und Bild für die Agenten-Familie: Silhouetten bleiben im Zeichenraum, die Augen im Körper,
// jede Art hat einen eigenen Namen und eine eigene Farbe.
import Foundation
import SwiftUI
import TabyCore

enum AgentBotChecks {
  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Agentenlauf: Figur wartet bei offener Freigabe, arbeitet sonst; fertig, Fehler und Stopp haben eigene Zustände") {
        var run = AgentRun(id: "1", prompt: "Erste Zeile\nzweite", directory: "/Users/ich/Projekte/lumi", startedAt: "2026-10-12T09:41")
        try expectEqual(AgentRunLogic.botState(run, approvalPending: false), .working)
        try expectEqual(AgentRunLogic.botState(run, approvalPending: true), .waiting)
        run.status = .done; try expectEqual(AgentRunLogic.botState(run, approvalPending: true), .done, "fertig wartet nicht")
        run.status = .failed; try expectEqual(AgentRunLogic.botState(run, approvalPending: false), .error)
        run.status = .stopped; try expectEqual(AgentRunLogic.botState(run, approvalPending: false), .idle)
        try expectEqual(AgentRunLogic.title(run), "Erste Zeile")
        try expectEqual(AgentRunLogic.folderName(run.directory), "lumi")
      },
      CheckCase("Agenten-Zustand: Mail wartet bei Ungelesenem, Fehler gewinnt; Aufgaben warten bei Überfälligem") {
        try expectEqual(AgentBotLogic.mail(unread: 0, error: nil), .idle)
        try expectEqual(AgentBotLogic.mail(unread: 3, error: nil), .waiting)
        try expectEqual(AgentBotLogic.mail(unread: 3, error: "Server"), .error)
        try expectEqual(AgentBotLogic.tasks(overdue: 0), .idle)
        try expectEqual(AgentBotLogic.tasks(overdue: 2), .waiting)
      },
      CheckCase("Agenten-Familie: Silhouetten liegen im Zeichenraum, die Augen im Körper, jede Art ist eigen") {
        for kind in AgentKind.allCases {
          let (path, eyeY) = kind.shape
          let box = path.boundingRect
          try expect(box.minX >= 0 && box.maxX <= 100 && box.minY >= 0 && box.maxY <= 100, "\(kind): \(box)")
          try expect(path.contains(CGPoint(x: 39, y: eyeY)) && path.contains(CGPoint(x: 61, y: eyeY)), "\(kind): Augen im Körper")
        }
        try expectEqual(Set(AgentKind.allCases.map(\.title)).count, AgentKind.allCases.count, "Namen eindeutig")
        try expectEqual(Set(AgentKind.allCases.map { "\($0.color)" }).count, AgentKind.allCases.count, "Farben eindeutig")
      },
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    [
      SnapshotSpec("view-agent-bots", size: CGSize(width: 520, height: 330)) {
        let states: [(String, AgentBotState)] = [("ruhig", .idle), ("arbeitet", .working), ("wartet", .waiting), ("fertig", .done), ("Fehler", .error)]
        return AnyView(
          VStack(alignment: .leading, spacing: 14) {
            ForEach(AgentKind.allCases, id: \.self) { kind in
              HStack(spacing: 18) {
                Text(kind.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).frame(width: 70, alignment: .leading)
                ForEach(states, id: \.0) { _, state in AgentBot(kind: kind, state: state, size: 44) }
              }
            }
            HStack(spacing: 18) {
              Text("").frame(width: 70)
              ForEach(states, id: \.0) { name, _ in
                Text(name).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).frame(width: 44)
              }
            }
          }
          .padding(20).background(Color(red: 0.05, green: 0.05, blue: 0.06)).environment(\.tabySnapshot, true))
      },
    ]
  }
}
