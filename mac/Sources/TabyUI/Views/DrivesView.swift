// Reiter „Laufwerke“: verbundene Netzlaufwerke durchsehen, nach Namen suchen, Schnellzugriffe merken.
// Alles lokal: nichts geht an ein Modell. Zusammenfassen gibt es nur mit Apple Intelligence auf diesem Mac.
import AppKit
import SwiftUI
import TabyCore

/// Reine Regeln der Ansicht (ohne Dienst, testbar).
enum DrivesLogic {
  /// Schnellzugriffe stehen als JSON-Liste in den Einstellungen dieser Ansicht (nur Bequemlichkeit, pro Mac).
  static func shortcuts(_ json: String) -> [String] {
    (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
  }

  static func encode(_ paths: [String]) -> String {
    (try? String(data: JSONEncoder().encode(paths), encoding: .utf8)) ?? "[]"
  }

  /// Merkt den Ordner oder nimmt ihn wieder heraus.
  static func toggled(_ path: String, in paths: [String]) -> [String] {
    paths.contains(path) ? paths.filter { $0 != path } : paths + [path]
  }

  /// Das Laufwerk, in dem `path` liegt (das längste passende, falls eines in einem anderen eingehängt ist).
  static func drive(of path: String, in drives: [NetworkDrive]) -> NetworkDrive? {
    drives.filter { path == $0.path || path.hasPrefix($0.path.hasSuffix("/") ? $0.path : $0.path + "/") }
      .max { $0.path.count < $1.path.count }
  }

  /// Ordner darüber, aber nie über das Laufwerk hinaus; nil an der Wurzel.
  static func parent(of path: String, drive: NetworkDrive) -> String? {
    path == drive.path ? nil : String(URL(fileURLWithPath: path).deletingLastPathComponent().path)
  }

  /// Pfad innerhalb des Laufwerks, z. B. „Büro-NAS / Projekte / 2026“.
  static func crumb(_ path: String, drive: NetworkDrive) -> String {
    let rest = path.dropFirst(drive.path.count).split(separator: "/").map(String.init)
    return ([drive.name] + rest).joined(separator: " / ")
  }

  static func sizeText(_ bytes: Int?) -> String? {
    guard let bytes else { return nil }
    return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
  }

  static func canSummarize(_ entry: DriveEntry) -> Bool {
    !entry.isFolder && FileSearch.summaryTypes.contains(URL(fileURLWithPath: entry.path).pathExtension.lowercased())
  }
}

/// Reiter „Netzwerk“: Netzlaufwerke (immer da, nur lokal) und die optionalen Netzwerk-Werkzeuge.
struct NetworkTabView: View {
  let state: AppState
  @State private var tools = false
  @State private var reloadTick = 0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 4) {
        ChoiceChip(text: "Laufwerke", symbol: "externaldrive.connected.to.line.below", selected: !tools) {
          withAnimation(Theme.ease(0.32)) { tools = false }
        }
        ChoiceChip(text: "Werkzeuge", symbol: "network", selected: tools) { withAnimation(Theme.ease(0.32)) { tools = true } }
        Spacer(minLength: 0)
        if !tools {
          Button { reloadTick += 1 } label: { Image(systemName: "arrow.clockwise").font(.system(size: 11)) }
            .buttonStyle(RoundIconButtonStyle(size: 24))
            .help("Laufwerke neu einlesen")
            .accessibilityLabel("Laufwerke neu einlesen")
        }
      }
      if tools { NetworkView(network: state.network) } else { DrivesView(state: state, reloadTick: reloadTick) }
    }
  }
}

struct DrivesView: View {
  let state: AppState
  /// Zählt hoch, wenn der Kopf „Neu einlesen“ drückt.
  var reloadTick = 0
  @EnvironmentObject private var model: AppModel
  @AppStorage("lumi.drives.shortcuts") private var shortcutsJSON = "[]"
  @State private var drives: [NetworkDrive] = []
  @State private var loaded = false
  @State private var path: String?
  @State private var entries: [DriveEntry] = []
  @State private var query = ""
  @State private var hits: [DriveEntry] = []
  @State private var busy = false
  @State private var notes: [String: String] = [:]

  /// `preset` nur für Snapshots (dort läuft kein `.task`): Laufwerke, geöffneter Ordner und seine Einträge.
  init(state: AppState, reloadTick: Int = 0, preset: (drives: [NetworkDrive], path: String, entries: [DriveEntry])? = nil) {
    self.state = state
    self.reloadTick = reloadTick
    if let preset {
      _drives = State(initialValue: preset.drives)
      _loaded = State(initialValue: true)
      _path = State(initialValue: preset.path)
      _entries = State(initialValue: preset.entries)
    }
  }

  private var shortcuts: [String] { DrivesLogic.shortcuts(shortcutsJSON) }
  private var appleOn: Bool {
    FileSearch.appleActive(model: state.settings.llmModel, available: state.appleIntelligenceAvailable)
  }
  private var currentDrive: NetworkDrive? { path.flatMap { DrivesLogic.drive(of: $0, in: drives) } }
  private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if loaded && drives.isEmpty {
        EmptyState(symbol: "externaldrive.badge.xmark", title: "Kein Netzlaufwerk verbunden",
                   subtitle: "Unter Einstellungen → Verbindungen → „+ Netzlaufwerk“ oder im Finder mit ⌘K verbinden – dann erscheint es hier.")
          .frame(maxWidth: .infinity)
      } else if !drives.isEmpty {
        chips
        if let drive = currentDrive, let path { browser(drive, path) }
      }
      Text("Lumi liest Laufwerke nur auf diesem Mac. Nichts geht an ein Modell; Zusammenfassen läuft nur mit Apple Intelligence.")
        .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .task(id: reloadTick) { await reload() }
    .task(id: query) { await runSearch() }
  }

  /// Laufwerke und gemerkte Ordner als Schnellzugriffe.
  private var chips: some View {
    WrapLayout(spacing: 4) {
      ForEach(drives) { d in
        ChoiceChip(text: d.name, symbol: "externaldrive.connected.to.line.below", selected: path == d.path) { open(d.path) }
      }
      ForEach(shortcuts.filter { DrivesLogic.drive(of: $0, in: drives) != nil }, id: \.self) { p in
        ChoiceChip(text: URL(fileURLWithPath: p).lastPathComponent, symbol: "star.fill", selected: path == p) { open(p) }
      }
    }
  }

  @ViewBuilder private func browser(_ drive: NetworkDrive, _ path: String) -> some View {
    HStack(spacing: 6) {
      if let up = DrivesLogic.parent(of: path, drive: drive) {
        Button { open(up) } label: { Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold)) }
          .buttonStyle(RoundIconButtonStyle(size: 22))
          .help("Ordner darüber")
          .accessibilityLabel("Ordner darüber")
      }
      Text(DrivesLogic.crumb(path, drive: drive)).font(.system(size: 12, weight: .regular))
        .foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.head)
      Spacer(minLength: 4)
      if path != drive.path { starButton(path) }
    }
    InputCapsule(placeholder: "In \(drive.name) suchen…", text: $query)
    CappedScroll(maxHeight: 250) {
      VStack(alignment: .leading, spacing: 4) {
        if busy { ProgressView().controlSize(.small) }
        let rows = searching ? hits : entries
        if rows.isEmpty && !busy {
          Text(searching ? "Nichts gefunden." : "Der Ordner ist leer.")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.vertical, 6)
        }
        ForEach(rows) { entry in row(entry, drive: drive) }
        if searching && hits.count >= NetworkDrives.maxHits {
          Text("Nur die ersten \(NetworkDrives.maxHits) Treffer – Suchwort genauer machen.")
            .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
        }
      }
    }
  }

  private func starButton(_ p: String) -> some View {
    let on = shortcuts.contains(p)
    return Button { shortcutsJSON = DrivesLogic.encode(DrivesLogic.toggled(p, in: shortcuts)) } label: {
      Image(systemName: on ? "star.fill" : "star").font(.system(size: 10))
    }
    .buttonStyle(RoundIconButtonStyle(size: 22, filled: on))
    .help(on ? "Aus den Schnellzugriffen nehmen" : "Als Schnellzugriff merken")
    .accessibilityLabel(on ? "Schnellzugriff entfernen" : "Als Schnellzugriff merken")
  }

  private func row(_ entry: DriveEntry, drive: NetworkDrive) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 8) {
        Button { activate(entry) } label: {
          HStack(spacing: 8) {
            Image(systemName: entry.isFolder ? "folder.fill" : "doc").font(.system(size: 12))
              .foregroundStyle(entry.isFolder ? Theme.accent : Theme.secondary).frame(width: 18)
            Text(entry.name).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
            Spacer(minLength: 4)
            if searching {
              Text(DrivesLogic.crumb(URL(fileURLWithPath: entry.path).deletingLastPathComponent().path, drive: drive))
                .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary).lineLimit(1).truncationMode(.head)
            } else if let size = DrivesLogic.sizeText(entry.size), !entry.isFolder {
              Text(size).font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        if entry.isFolder { starButton(entry.path) }
        if appleOn, DrivesLogic.canSummarize(entry) {
          Button("Zusammenfassen") { summarize(entry) }
            .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        }
      }
      if let note = notes[entry.path] {
        Text(note).font(.system(size: 12)).foregroundStyle(Theme.secondary).padding(.leading, 26)
          .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      }
    }
    .padding(.vertical, 2)
  }

  // MARK: Aktionen

  private func reload() async {
    let found = await model.services.networkDrives()
    drives = found
    loaded = true
    if let p = path, DrivesLogic.drive(of: p, in: found) == nil { path = nil }
    if path == nil, let first = found.first { open(first.path) } else if let p = path { open(p) }
  }

  private func open(_ p: String) {
    query = ""
    path = p
    notes = [:]
    Task {
      busy = true
      let list = await model.services.listDriveFolder(p)
      if path == p { entries = list }
      busy = false
    }
  }

  private func activate(_ entry: DriveEntry) {
    if entry.isFolder { open(entry.path) } else { NSWorkspace.shared.open(URL(fileURLWithPath: entry.path)) }
  }

  private func runSearch() async {
    let q = query.trimmingCharacters(in: .whitespaces)
    guard !q.isEmpty, let root = currentDrive?.path else { hits = []; return }
    // Verzögerung: tippt man weiter, wird diese Aufgabe abgebrochen und nicht gesucht.
    try? await Task.sleep(nanoseconds: ViewSupportLogic.debounceNanos)
    guard !Task.isCancelled else { return }
    busy = true
    let found = await model.services.searchDrive(root, query: q)
    guard !Task.isCancelled else { return }
    hits = found
    busy = false
  }

  private func summarize(_ entry: DriveEntry) {
    notes[entry.path] = "Fasst zusammen…"
    Task {
      let r = await model.services.summarizeFile(entry.path)
      notes[entry.path] = r.value ?? r.errorMessage ?? "Zusammenfassung nicht möglich."
    }
  }
}
