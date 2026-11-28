// Harness: ein Agent (Claude Code), den Lumi auf diesem Rechner startet. Hier nur die Datentypen;
// der Ablauf steht in Harness/ und Integration/CoreServices+Harness.swift.
import Foundation

/// Ein gestarteter Agentenlauf (für die Anzeige).
public struct AgentRun: Equatable, Identifiable, Sendable {
  public enum Status: String, Sendable { case running, done, failed, stopped }
  public var id: String
  public var prompt: String
  public var directory: String
  /// Lokale Zeit des Starts.
  public var startedAt: String
  public var status: Status
  /// Letzte Schritte (neueste zuletzt), höchstens `AgentRun.maxSteps`.
  public var steps: [String]
  public var result: String?
  public var error: String?

  public static let maxSteps = 6

  public init(id: String, prompt: String, directory: String, startedAt: String, status: Status = .running,
              steps: [String] = [], result: String? = nil, error: String? = nil) {
    self.id = id; self.prompt = prompt; self.directory = directory; self.startedAt = startedAt
    self.status = status; self.steps = steps; self.result = result; self.error = error
  }

  public var isRunning: Bool { status == .running }
}
