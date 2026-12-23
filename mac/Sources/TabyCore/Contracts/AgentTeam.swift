// Agententeam-Dashboard (Plan Z2, Stufe 1): Aufträge an das Team, Rückmeldungen zurück. Verträge ändert nur der Orchestrator.
import Foundation

public enum TeamJobStatus: String, Codable, Sendable, CaseIterable {
  /// An das Dashboard übergeben, noch keine Rückmeldung.
  case sent
  /// Das Team braucht eine Auskunft (Rückfrage steht im Dashboard).
  case waiting
  case done
  case rejected
}

/// Ein Auftrag an das Agententeam. `text` ist, was Lumi gesendet hat; `answer` und `question` sind Text der Agenten (fremd).
public struct TeamJob: Codable, Equatable, Identifiable, Sendable {
  /// Kennung im Dashboard.
  public var id: String
  /// Lumi-Aufgabe, aus der der Auftrag entstand (nil = aus dem Chat).
  public var taskId: String?
  public var text: String
  /// Agent, falls gewählt; sonst das Team.
  public var agent: String?
  public var status: TeamJobStatus
  /// Antwort der Agenten (Fremdtext), leer solange offen.
  public var answer: String
  /// Offene Rückfrage der Agenten (Fremdtext), leer wenn keine.
  public var question: String
  /// Lokale zonenlose ISO-Zeit der letzten Änderung.
  public var updatedAt: String
  public init(id: String, taskId: String? = nil, text: String, agent: String? = nil, status: TeamJobStatus = .sent,
              answer: String = "", question: String = "", updatedAt: String = "") {
    self.id = id; self.taskId = taskId; self.text = text; self.agent = agent; self.status = status
    self.answer = answer; self.question = question; self.updatedAt = updatedAt
  }
}
