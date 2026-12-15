// „Alles anhalten“: Zustand, Knopf, Leiste „Alles ist angehalten“, Toast, Rückfrage ohne Sicherungspunkt und die Zeile nach einem Lauf.
// Design: docs/design-team/mockups/alles-anhalten.html (nur Ruhig-Bausteine und Theme-Tokens).
import Combine
import SwiftUI
import TabyCore

// MARK: - Zustand

/// Einziger Einstieg für Anhalten und Freigeben. Liest den Sperrzustand des Kerns (`isEmergencyStopped`) bei jeder Änderung des
/// App-Zustands neu und merkt sich, was das Anhalten getroffen hat (nur Zahlen: mehr liefert der Kern nicht).
@MainActor
final class StopCenter: ObservableObject {
  struct Summary: Equatable { var runs: Int; var cards: Int; var at: String }

  let services: TabyServices
  private let clock: TabyCore.Clock
  private let refresh: @MainActor () async -> Void
  @Published private(set) var locked: Bool
  @Published private(set) var summary: Summary?
  @Published private(set) var toast: String?
  @Published private(set) var busy = false
  /// Wie lange der Toast steht (länger als die üblichen 3,4 s).
  var toastSeconds = 6.0
  private var toastTask: Task<Void, Never>?
  private var cancellable: AnyCancellable?
  private var relay: AnyCancellable?

  init(services: TabyServices, clock: TabyCore.Clock = SystemClock(), refresh: @escaping @MainActor () async -> Void = {}) {
    self.services = services
    self.clock = clock
    self.refresh = refresh
    locked = services.isEmergencyStopped
  }

  /// Folgt dem App-Zustand: Sperre von anderer Stelle (Menü, anderes Fenster) erscheint, Freigabe räumt auf.
  func follow(_ model: AppModel) {
    cancellable = model.$state.sink { [weak self] _ in self?.sync() }
    // Ansichten beobachten nur das AppModel: Änderungen hier melden wir dorthin weiter.
    relay = objectWillChange.sink { [weak model] _ in model?.objectWillChange.send() }
    // Die Freigabe ändert den App-Zustand oft nicht; das Ereignis des Kerns reicht dann zum Nachlesen.
    services.subscribe { [weak self] _ in self?.sync() }
  }

  func sync() {
    let now = services.isEmergencyStopped
    guard now != locked else { return }
    locked = now
    if !now { summary = nil; clearToast() }
  }

  /// Ein Klick, kein „Sicher?“: der Kern stoppt sofort, danach steht die Sperre.
  func press() async {
    guard !busy, !locked else { return }
    busy = true
    let report = await services.emergencyStop()
    let at = LocalTime.format(clock.now())
    summary = Summary(runs: report.runs, cards: report.cards, at: at)
    locked = services.isEmergencyStopped
    busy = false
    showToast(StopLogic.toast(runs: report.runs, cards: report.cards))
    await refresh()
  }

  /// „Freigeben“ hebt nur die Sperre auf. Gestoppte Läufe bleiben gestoppt (der Kern kann sie nicht fortsetzen).
  func release() async {
    services.releaseEmergencyStop()
    locked = services.isEmergencyStopped
    summary = nil
    clearToast()
    await refresh()
  }

  func toggle() async { if locked { await release() } else { await press() } }

  private func showToast(_ text: String) {
    toastTask?.cancel()
    withAnimation(Theme.ease(0.32)) { toast = text }
    toastTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(self?.toastSeconds ?? 6))
      guard !Task.isCancelled else { return }
      self?.clearToast()
    }
  }

  func clearToast() {
    toastTask?.cancel()
    withAnimation(Theme.ease(0.32)) { toast = nil }
  }

  /// Nur für Bilder und Prüfungen: Zustand direkt setzen.
  func preview(locked: Bool, summary: Summary? = nil, toast: String? = nil) {
    self.locked = locked; self.summary = summary; self.toast = toast
  }
}

/// Ein Zentrum je AppModel (Insel und eigene Fenster teilen es).
@MainActor
enum StopCenters {
  private struct Entry { weak var model: AppModel?; let center: StopCenter }
  private static var table: [ObjectIdentifier: Entry] = [:]

  static func center(for model: AppModel) -> StopCenter {
    let key = ObjectIdentifier(model)
    if let e = table[key], e.model === model { return e.center }
    let c = StopCenter(services: model.services, refresh: { [weak model] in await model?.refresh() })
    c.follow(model)
    table = table.filter { $0.value.model != nil }
    table[key] = Entry(model: model, center: c)
    return c
  }

  static func install(_ center: StopCenter, for model: AppModel) {
    table[ObjectIdentifier(model)] = Entry(model: model, center: center)
  }
}

extension AppModel {
  var stop: StopCenter { StopCenters.center(for: self) }
}

// MARK: - Knöpfe

/// Der Knopf: in Ruhe ein stilles Symbol in t3 (beim Überfahren erscheint das Wort), gedrückt die Pille „Angehalten“
/// (Klick = Freigeben). Keine Warnfarbe, solange nichts angehalten ist.
struct StopButton: View {
  @ObservedObject var center: StopCenter
  /// Das Kürzel ⌥⌘. gilt nur für den Knopf im Kopf der Insel (ein Kürzel, ein Ort).
  var hotkey = false
  /// Nur für Bilder: Zustand „überfahren“ zeigen.
  var previewHover = false
  @State private var hover = false
  @Environment(\.accessibilityReduceMotion) private var reduce

  var body: some View {
    let shown = hover || previewHover
    Button { Task { await center.toggle() } } label: {
      HStack(spacing: 6) {
        if center.locked {
          RuhigDot(kind: .warn)
          Text("Angehalten").font(.system(size: 12)).fixedSize()
        } else {
          Image(systemName: "stop.circle").font(.system(size: 14))
          if shown {
            Text("Alles anhalten").font(.system(size: 12)).fixedSize()
            if hotkey { RuhigKbd(key: "⌥⌘.").fixedSize() }
          }
        }
      }
      .foregroundStyle(center.locked ? Theme.text : (shown ? Theme.secondary : Theme.tertiary))
      .padding(.horizontal, center.locked || shown ? 12 : 0)
      .frame(minWidth: 28, minHeight: 28)
      .background(Capsule().fill(center.locked ? Theme.surface3 : (shown ? Theme.surface2 : Color.clear)))
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .onHover { h in withAnimation(reduce ? nil : Theme.snappy) { hover = h } }
    .modifier(StopHotkey(enabled: hotkey))
    .help(center.locked ? "Freigeben: Lumi arbeitet wieder" : "Alles anhalten: Läufe, Aufträge, Mod-Auslöser und offene Karten" + (hotkey ? "  ⌥⌘." : ""))
    .accessibilityLabel(center.locked ? "Angehalten, freigeben" : "Alles anhalten")
  }
}

private struct StopHotkey: ViewModifier {
  let enabled: Bool
  func body(content: Content) -> some View {
    if enabled { content.keyboardShortcut(".", modifiers: [.command, .option]) } else { content }
  }
}

/// Eintrag in der Seitenleiste über „Einstellungen“: eingeklappt nur Symbol, aufgeklappt mit Wort; gedrückt mit Warnpunkt.
struct StopSideItem: View {
  @ObservedObject var center: StopCenter
  let expanded: Bool
  var height: CGFloat = 36
  @State private var hover = false

  var body: some View {
    Button { Task { await center.toggle() } } label: {
      HStack(spacing: 12) {
        Image(systemName: "stop.circle").font(.system(size: 14))
          .foregroundStyle(center.locked ? Theme.text : Theme.tertiary)
          .frame(width: 28, height: 28)
          .overlay(alignment: .trailing) {
            if center.locked { RuhigDot(kind: .warn).shadow(color: Theme.warn, radius: 3).offset(x: 6) }
          }
        Text(center.locked ? "Angehalten" : "Alles anhalten").font(.system(size: 13))
          .foregroundStyle(center.locked ? Theme.text : Theme.secondary).lineLimit(1)
          .opacity(expanded ? 1 : 0)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 12)
      .frame(height: height)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.surface3 : Color.clear))
    .onHover { hover = $0 }
    .help(center.locked ? "Freigeben" : "Alles anhalten")
    .accessibilityLabel(center.locked ? "Angehalten, freigeben" : "Alles anhalten")
  }
}

// MARK: - Leiste und Toast

/// Ruhige Leiste oben auf jeder Seite (Haarlinie, Warnpunkt, kein Rahmen). „Freigeben“ hebt die Sperre auf.
struct StopBar: View {
  @ObservedObject var center: StopCenter

  var body: some View {
    if center.locked {
      VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .top, spacing: 10) {
          RuhigDot(kind: .warn).padding(.top, 5)
          VStack(alignment: .leading, spacing: 2) {
            Text(StopLogic.barTitle).font(.system(size: 13)).foregroundStyle(Theme.text)
              .fixedSize(horizontal: false, vertical: true)
            if let s = center.summary {
              Text(StopLogic.barDetail(runs: s.runs, cards: s.cards, at: s.at))
                .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            }
          }
          Spacer(minLength: 8)
          Button("Freigeben") { Task { await center.release() } }
            .buttonStyle(RuhigLinkStyle())
            .accessibilityLabel("Freigeben, Lumi arbeitet wieder")
        }
        .padding(.vertical, 10)
        Rectangle().fill(Theme.hairline).frame(height: 1)
      }
      .transition(.opacity)
      .accessibilityElement(children: .contain)
    }
  }
}

/// Toast (§5): s3, Radius 12, Schatten, mittig. Sagt, was gestoppt wurde; „Freigeben“ ist der Weg zurück.
struct StopToast: View {
  let text: String
  let onRelease: () -> Void
  var body: some View {
    HStack(spacing: 10) {
      Text(text).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
      Button("Freigeben", action: onRelease).buttonStyle(RuhigLinkStyle())
    }
    .padding(.horizontal, 14).frame(minHeight: 40)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface3))
    .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
  }
}

struct StopToastHost: View {
  @ObservedObject var center: StopCenter
  var body: some View {
    if let t = center.toast {
      StopToast(text: t) { Task { await center.release() } }.transition(.opacity)
    }
  }
}

// MARK: - Rückfrage ohne Sicherungspunkt

/// Karte vor dem Lauf: „Nicht starten“ ist die Standardwahl (⏎ und Esc), „Trotzdem starten“ der leise Knopf.
struct CheckpointQuestionCard: View {
  let question: StopLogic.CheckpointQuestion
  let onStart: () -> Void
  let onCancel: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(question.reason + ". Trotzdem starten?").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
      Text(StopLogic.checkpointNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        Button("Trotzdem starten", action: onStart).buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button(action: onCancel) {
          HStack(spacing: 6) { Text("Nicht starten"); RuhigKbd(key: "⏎") }
        }
        .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        .keyboardShortcut(.defaultAction)
        .background(Button("", action: onCancel).keyboardShortcut(.escape, modifiers: []).opacity(0).accessibilityHidden(true))
      }
    }
    .tabyCard()
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Kein Sicherungspunkt möglich")
  }
}

// MARK: - Zeile nach dem Lauf

/// „Sicherungspunkt von 14:02 · 3 Dateien geändert“ mit „Änderungen ansehen“ (Dateiliste). Ohne Sicherungspunkt ehrlich dazu.
/// „Zurücksetzen“ fehlt bewusst: der Dienst dafür ist noch nicht im Vertrag.
struct RunChangeRow: View {
  let run: AgentRun
  let line: StopLogic.ChangeLine
  @ObservedObject var chat: AgentChatState
  var workspace: AgentWorkspace = .live

  private var key: String { AgentChatState.stepKey(run.id, -1) }
  private var open: Bool { chat.expanded.contains(key) }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 10) {
        Text(line.text).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        Button(open ? "Änderungen ausblenden" : "Änderungen ansehen") {
          withAnimation(Theme.ease(0.32)) { if open { chat.expanded.remove(key) } else { chat.expanded.insert(key) } }
        }
        .buttonStyle(RuhigLinkStyle())
        Spacer(minLength: 0)
      }
      if open {
        let located = Dictionary(AgentOutputs.files(run, workspace: workspace).map { ($0.relative, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 0) {
          ForEach(line.files, id: \.self) { rel in
            RuhigRow(minHeight: 30) {
              Text(rel).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
              if let file = located[rel] {
                Button("Im Finder zeigen") { AgentOutputs.reveal(file.path, workspace: workspace) }.buttonStyle(RuhigLinkStyle(muted: true))
              }
            }
          }
        }
        .transition(.opacity)
      }
      if !line.hasCheckpoint {
        let why = StopLogic.missingReason(run).map { " (\($0))" } ?? ""
        Text("Zurücksetzen geht hier nicht, weil vor dem Lauf kein Sicherungspunkt möglich war\(why).")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.top, 2)
  }
}
