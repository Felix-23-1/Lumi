// lumi-mcp: MCP-Server über stdio für Hermes und Claude Code.
// Startet der MCP-Client ihn, liest er JSON-RPC-Zeilen von stdin und antwortet
// auf stdout (nur Protokoll). Logs gehen nach stderr. Beendet sich bei EOF.
// Keine Datenbank: Werkzeuge kommen über den Socket aus der laufenden Lumi-App.
// In der App-Bundle ist lumi-mcp ein Verweis auf Taby (siehe MCPStdioServer); dieses Programm bleibt für `swift run`.
//
//   lumi-mcp [--socket PFAD]
import Foundation
import TabyCore

MCPStdioServer.run(arguments: CommandLine.arguments)
