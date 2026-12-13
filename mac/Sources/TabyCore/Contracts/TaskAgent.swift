// Aufgabe an den Agenten abgeben (additiv): der Kern startet einen Lauf mit `taskId`, hängt das Ergebnis an die Aufgabe
// und fragt danach einmal „Aufgabe abhaken?“. Eigener Vertrag, damit `Services.swift` unberührt bleibt.
import Foundation

public protocol TaskAgentServices: AnyObject {
  /// Startet einen Agentenlauf für die Aufgabe (Titel und Notizen als Auftrag) im Projektordner `directory`.
  func handOverTask(_ id: String, directory: String) async -> ToolResult<AgentRun>
}
