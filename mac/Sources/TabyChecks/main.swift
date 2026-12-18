// Prüfprogramm (ersetzt XCTest ohne Xcode).
//   swift run TabyChecks                 alle Prüfungen
//   swift run TabyChecks Store Planner   nur Suiten, deren Name passt
//   swift run TabyChecks --case Chats:   nur Prüfungen, deren Name den Text enthält
//   swift run TabyChecks --perf [ORDNER]   Zeitmessung (besser: swift run -c release PerfBench)
//   swift run TabyChecks --snapshots DIR [FILTER]   UI als PNG rendern
//   swift run TabyChecks --write-handbook DATEI     Handbuch als Text schreiben (docs/HANDBUCH.txt)
import AppKit
import Foundation
import TabyCore
import TabyUI

// Hermes-Zeichen: außerhalb des App-Pakets liegt die SVG-Datei in mac/Resources (relativ zu dieser Quelldatei).
HermesMark.resourceDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")

@MainActor
func runChecks(filters: [String], caseFilter: String? = nil) async -> Int32 {
  let suites = CoreChecks.all + UIChecks.all
  var passed = 0
  var failed: [(String, String)] = []
  for suite in suites where filters.isEmpty || filters.contains(where: { suite.name.localizedCaseInsensitiveContains($0) }) {
    let cases = suite.cases.filter { caseFilter == nil || $0.name.localizedCaseInsensitiveContains(caseFilter!) }
    if cases.isEmpty { continue }
    print("▸ \(suite.name) (\(cases.count))")
    for c in cases {
      do {
        try await c.body()
        passed += 1
        print("  ✓ \(c.name)")
      } catch {
        failed.append(("\(suite.name) › \(c.name)", "\(error)"))
        print("  ✗ \(c.name)\n      \(error)")
      }
    }
  }
  print("")
  print("\(passed) bestanden, \(failed.count) fehlgeschlagen")
  for (name, err) in failed { print("FEHLER \(name): \(err)") }
  return failed.isEmpty ? 0 : 1
}

// Prüfungen dürfen nie den echten Schlüsselbund anfassen (Passwort-Dialoge, Test-Einträge).
KeychainApiKeyStore.memoryOnly = true
let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--write-handbook" {
  guard args.count >= 2 else {
    print("Aufruf: TabyChecks --write-handbook DATEI")
    exit(2)
  }
  try HandbookContent.text.write(toFile: args[1], atomically: true, encoding: .utf8)
  exit(0)
}
if args.first == "--perf" {
  try await PerfBench.run(dir: args.count >= 2 ? args[1] : NSTemporaryDirectory() + "perf-data")
  exit(0)
}
if args.first == "--snapshots" {
  guard args.count >= 2 else {
    print("Aufruf: TabyChecks --snapshots DIR [FILTER]")
    exit(2)
  }
  _ = NSApplication.shared
  let dir = URL(fileURLWithPath: args[1])
  let filter = args.count >= 3 ? args[2] : nil
  let urls = try await MainActor.run { try UISnapshots.renderAll(to: dir, filter: filter) }
  for u in urls { print(u.path) }
  exit(0)
}
let code: Int32
if args.first == "--case", args.count >= 2 { code = await runChecks(filters: [], caseFilter: args[1]) } else { code = await runChecks(filters: args) }
exit(code)
