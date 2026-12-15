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
  /// Verlauf wie ein Chat (Auftrag, Antworten, Schritte, Freigaben, Fehler), höchstens `maxMessages`.
  public var messages: [AgentMessage]
  /// Sitzung von Claude Code (aus stream-json), damit eine Antwort den Lauf fortsetzen kann (`--resume`).
  public var sessionId: String?
  /// Geänderte Dateien (Edit/Write), für das Kontrollfeld.
  public var changedFiles: [String]
  /// Aufgabe, die dieser Lauf erledigen soll (Übergabe aus der Aufgabenliste); nil = freier Auftrag.
  public var taskId: String?
  /// Lokale Zeit des Sicherungspunkts vor dem letzten Start; nil = kein Sicherungspunkt.
  public var checkpointAt: String?

  public static let maxSteps = 6
  public static let maxMessages = 200

  public init(id: String, prompt: String, directory: String, startedAt: String, status: Status = .running,
              steps: [String] = [], result: String? = nil, error: String? = nil,
              messages: [AgentMessage] = [], sessionId: String? = nil, changedFiles: [String] = [], taskId: String? = nil, checkpointAt: String? = nil) {
    self.id = id; self.prompt = prompt; self.directory = directory; self.startedAt = startedAt
    self.status = status; self.steps = steps; self.result = result; self.error = error
    self.messages = messages; self.sessionId = sessionId; self.changedFiles = changedFiles; self.taskId = taskId; self.checkpointAt = checkpointAt
  }

  public var isRunning: Bool { status == .running }
}

/// Eine Zeile im Agenten-Verlauf.
public struct AgentMessage: Equatable, Identifiable, Sendable {
  public enum Kind: String, Sendable {
    /// Auftrag oder Antwort des Nutzers (Blase).
    case user
    /// Text des Agenten.
    case text
    /// Werkzeug-Schritt („Read IslandView.swift“), leise Zeile.
    case tool
    /// Freigabe-Entscheidung („Erlaubt: …“ / „Abgelehnt: …“).
    case approval
    /// Ergebnis am Ende eines Laufs.
    case result
    case error
  }
  public var id: Int
  public var kind: Kind
  public var text: String
  /// Zusatz, z. B. Dateiname oder „+86 −12“.
  public var detail: String?
  public init(id: Int, kind: Kind, text: String, detail: String? = nil) {
    self.id = id; self.kind = kind; self.text = text; self.detail = detail
  }
}
