// Paket „Dateien“ im Integrator: Spotlight-Suche (ohne Modell) und Zusammenfassung
// (nur Apple Intelligence). Die Logik steht in Files/FileSearch.swift.
import Foundation

extension CoreServices {
  static let findFilesToolDef = ToolDef(
    name: "find_files",
    description: "Sucht Dateien auf diesem Mac nach Name und Inhalt und auf verbundenen Netzlaufwerken nach Name (höchstens 20, neueste zuerst). Läuft lokal.",
    parameters: ToolSchema.object(["query": ToolSchema.string("Suchbegriff")], required: ["query"]))

  /// Dateiwerkzeug für den Chat: nur, wenn Apple Intelligence das aktive Modell ist.
  var filesToolsAllowed: Bool {
    FileSearch.chatToolAllowed(model: settings.llmModel, available: appleIntelligenceAvailable)
  }

  func filesToolDefs() -> [ToolDef] { filesToolsAllowed ? [Self.findFilesToolDef] : [] }

  /// Führt `find_files` aus; nil, wenn der Name nicht zu diesem Paket gehört.
  func filesTool(_ name: String, _ argsJson: String) async -> JSONValue? {
    guard name == Self.findFilesToolDef.name else { return nil }
    guard filesToolsAllowed else {
      return ToolJSON.failure(code: "FILES_OFF", error: "Dateisuche gibt es nur mit Apple Intelligence.")
    }
    let args = JSONValue.parse(argsJson.isEmpty ? "{}" : argsJson) ?? .object([:])
    let hits = await findFiles(args["query"]?.stringValue ?? "")
    return ToolJSON.ok(["files": ToolJSON.encode(hits)])
  }

  public func findFiles(_ query: String) async -> [FileHit] {
    let home = options.fileSearchHome ?? NSHomeDirectory()
    let run = options.fileSearchRunner ?? FileSearch.defaultRunner
    let roots = Self.secretRoots(shares: settings.networkShares, volumes: options.shares.mountedVolumes())
    let clock = self.clock
    async let local = Task.detached { FileSearch.find(query, home: home, run: run) }.value
    async let shared = Task.detached { ShareFileSearch.search(query, roots: roots, clock: clock) }.value
    let merged = ShareFileSearch.merge(await local, await shared)
    foundFilePaths.formUnion(merged.map(\.path))
    return merged
  }

  public func summarizeFile(_ path: String) async -> ToolResult<String> {
    let model = settings.llmModel
    guard model == TabySettings.appleIntelligenceModel else {
      return .failure(code: "APPLE_ONLY", error: FileSearch.summaryOnlyMessage)
    }
    guard appleIntelligenceAvailable else {
      return .failure(code: "APPLE_OFF", error: "Apple Intelligence ist auf diesem Mac nicht verfügbar oder ausgeschaltet.")
    }
    let url = URL(fileURLWithPath: path)
    guard FileSearch.summaryTypes.contains(url.pathExtension.lowercased()) else {
      return .failure(code: "UNSUPPORTED", error: "Diesen Dateityp kann Lumi nicht zusammenfassen (txt, md, rtf, pdf, docx).")
    }
    let text: String
    do {
      text = try await Task.detached { try FileTextExtractor.extract(url, maxChars: FileSearch.summaryTextLimit) }.value
    } catch {
      let message = (error as? FileTextError)?.errorDescription ?? "Die Datei kann nicht gelesen werden."
      return .failure(code: "READ", error: message)
    }
    do {
      let reply = try await AppleIntelligenceClient().chat(
        messages: FileSearch.summaryMessages(text: text, name: url.lastPathComponent), tools: nil)
      let summary = (reply.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      return summary.isEmpty ? .failure(code: "EMPTY", error: "Keine Zusammenfassung erhalten.") : .ok(summary)
    } catch let e as LlmError {
      return .failure(code: "APPLE", error: e.message)
    } catch {
      return .failure(code: "APPLE", error: "Apple Intelligence konnte nicht antworten.")
    }
  }

  // MARK: Netzlaufwerke

  public func networkDrives() async -> [NetworkDrive] {
    let volumes = options.mountedVolumes ?? NetworkDrives.mountedVolumes
    return await Task.detached { NetworkDrives.drives(volumes()) }.value
  }

  public func listDriveFolder(_ path: String) async -> [DriveEntry] {
    let drives = await networkDrives()
    guard NetworkDrives.isInside(path, drives: drives) else { return [] }
    return await Task.detached { NetworkDrives.list(path) }.value
  }

  public func searchDrive(_ root: String, query: String) async -> [DriveEntry] {
    let drives = await networkDrives()
    guard NetworkDrives.isInside(root, drives: drives) else { return [] }
    return await Task.detached { NetworkDrives.search(root, query: query) }.value
  }
}
