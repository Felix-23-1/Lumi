// Chat im Agenten-Reiter: Verlauf des gewählten Laufs, Eingabe (Antwort oder neue Aufgabe)
// und das Kontrollfeld rechts. Der Zustand liegt in AgentChatState, damit er das Zuklappen der Notch überlebt.
import AppKit
import SwiftUI
import TabyCore

/// Eingabetext, gewählter Lauf und „Neu“-Modus; überdauert das Zu- und Aufklappen der Notch.
@MainActor
final class AgentChatState: ObservableObject {
  static let shared = AgentChatState()

  @Published var draft = ""
  @Published var selectedRunId: String?
  @Published var newMode = false
  @Published var sending = false
  @Published var error: String?
  /// Rückfrage „Trotzdem ohne Sicherungspunkt starten?“, solange der Kern `NO_CHECKPOINT` gemeldet hat.
  @Published var checkpointQuestion: StopLogic.CheckpointQuestion?
  /// Zurücksetzen läuft; Ergebnis bzw. Fehler je Lauf (Lauf-id), bis zum nächsten Versuch.
  @Published var restoring = false
  @Published var restoreNotice: [String: String] = [:]
  /// Läufe, deren letztes Zurücksetzen sich noch rücknehmen lässt.
  @Published var undoable: Set<String> = []
  @Published var restoreError: [String: String] = [:]
  /// Aufgeklappte Werkzeug-Schritte („Lauf-id#Nachricht-id“).
  @Published var expanded: Set<String> = []
  /// Nachricht, zu der der Verlauf springen soll (z. B. erste Änderung).
  @Published var jumpTo: Int?

  static func stepKey(_ runId: String, _ messageId: Int) -> String { "\(runId)#\(messageId)" }

  func expandedBinding(_ key: String) -> Binding<Bool> {
    Binding(get: { self.expanded.contains(key) },
            set: { if $0 { self.expanded.insert(key) } else { self.expanded.remove(key) } })
  }

  func startNew() {
    selectedRunId = nil
    newMode = true
    error = nil
  }

  func select(_ id: String) {
    selectedRunId = id
    newMode = false
    error = nil
  }
}

enum AgentChatLogic {
  /// Gewählter Lauf: die Auswahl, sonst der neueste (letzter in der Liste); im „Neu“-Modus keiner.
  @MainActor static func selected(_ runs: [AgentRun], chat: AgentChatState) -> AgentRun? {
    if chat.newMode { return nil }
    if let id = chat.selectedRunId, let run = runs.first(where: { $0.id == id }) { return run }
    return runs.last
  }

  /// Verlauf eines Laufs. Ältere Läufe ohne Nachrichten zeigen Auftrag, Schritte und Ergebnis.
  static func lines(_ run: AgentRun) -> [AgentMessage] {
    if !run.messages.isEmpty { return run.messages }
    var out = [AgentMessage(id: 0, kind: .user, text: run.prompt)]
    out += run.steps.enumerated().map { AgentMessage(id: $0.offset + 1, kind: .tool, text: $0.element) }
    if let error = run.error {
      out.append(AgentMessage(id: -1, kind: .error, text: error))
    } else if let result = run.result {
      out.append(AgentMessage(id: -1, kind: .result, text: result))
    }
    return out
  }

  /// Eine Antwort geht nur an einen fertigen Lauf mit Sitzung; sonst startet der Text eine neue Aufgabe.
  static func canReply(_ run: AgentRun?) -> Bool {
    guard let run else { return false }
    return !run.isRunning && run.sessionId != nil
  }

  /// Ordner einer neuen Aufgabe: der des gewählten Laufs, sonst der globale.
  static func newTaskFolder(_ run: AgentRun?, global: String) -> String { run?.directory ?? global }

  /// „4 Min“ bzw. „2 Std 5 Min“ seit dem Start; nil, wenn ein Zeitpunkt nicht lesbar ist.
  static func elapsed(startedAt: String, now: String) -> String? {
    guard let start = parse(startedAt), let end = parse(now) else { return nil }
    let minutes = max(0, Int(end.timeIntervalSince(start) / 60))
    if minutes < 60 { return "\(minutes) Min" }
    return "\(minutes / 60) Std \(minutes % 60) Min"
  }

  static func changedLabel(_ files: [String]) -> String {
    switch files.count {
    case 0: "keine"
    case 1: "1 Datei"
    default: "\(files.count) Dateien"
    }
  }

  static func isDenied(_ approval: AgentMessage) -> Bool { approval.text.hasPrefix("Abgelehnt") }

  private static let parseFormatters: [DateFormatter] = ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm"].map { format in
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = .current
    f.dateFormat = format
    return f
  }

  private static func parse(_ text: String) -> Date? {
    for f in parseFormatters { if let date = f.date(from: text) { return date } }
    return nil
  }
}

/// Auswahl der Läufe als Textknöpfe (die letzten vier).
struct AgentRunChips: View {
  let runs: [AgentRun]
  let selectedId: String?
  let onPick: (String) -> Void

  var body: some View {
    HStack(spacing: 6) {
      ForEach(runs.suffix(4), id: \.id) { run in
        let number = (runs.firstIndex(where: { $0.id == run.id }) ?? 0) + 1
        RuhigTab(text: "Lauf \(number)", selected: run.id == selectedId) { onPick(run.id) }
          .help(AgentRunLogic.title(run))
      }
      Spacer(minLength: 0)
    }
  }
}

/// Eingabe als Pille (§7): Kugel, Textfeld, ⏎-Kapsel und runder Knopf rechts (Senden bzw. Stopp).
struct AgentPillBackground: ViewModifier {
  @Environment(\.tabySnapshot) private var snapshot
  func body(content: Content) -> some View {
    content.background(
      // Material (Blur) zeichnet ImageRenderer als gelbe Fläche; in Snapshots nur die Farbe.
      Capsule().fill(snapshot ? AnyShapeStyle(Theme.palette.island) : AnyShapeStyle(.ultraThinMaterial))
        .overlay(Capsule().fill(Theme.pillFill))
    )
  }
}

/// Verlauf des gewählten Laufs. Scrollt in der Notch (bis zur Inhaltsgrenze) und im Fenster (volle Höhe),
/// folgt dem Ende, solange niemand nach oben scrollt, und zeigt dann „Nach unten ↓“.
/// `header` steht oben im selben Scrollbereich (die Notch-Seite legt dort Läufe und Kopf ab).
struct AgentTranscript<Header: View>: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject var chat: AgentChatState
  let run: AgentRun?
  /// Freigaben als Karte im Verlauf; die Agenten-Seite zeigt sie stattdessen als Zeilen „Wartet auf dich“.
  var showsRequests = true
  var maxHeight: CGFloat = 200
  /// Nur für Snapshots: so tun, als hätte jemand nach oben gescrollt.
  var previewScrolledUp = false
  @ViewBuilder var header: () -> Header

  @State private var follow = AgentFollow()
  @State private var viewport: CGFloat = 0
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.tabyContentCap) private var contentCap
  @Environment(\.tabyFillHeight) private var fillHeight
  private static var space: String { "agent-transcript" }

  var body: some View {
    let lines = run.map(AgentChatLogic.lines) ?? []
    let content = VStack(alignment: .leading, spacing: 8) {
      header()
      if lines.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          // Leer: die Figur begrüßt groß; sobald ein Lauf da ist, sitzt sie klein in der Eingabe.
          HStack(spacing: 12) {
            LumiFigure(size: 56, waving: !snapshot, time: snapshot ? 0 : nil)
            Text("Gib dem Agenten eine Aufgabe.")
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(Theme.text)
          }
          AgentWorkspaceBar()
        }
      } else {
        ForEach(lines) { line in
          AgentMessageRow(message: line, runId: run?.id ?? "", running: run?.isRunning ?? false, chat: chat)
            .id(line.id)
            .transition(.opacity.combined(with: .offset(y: 4)))
        }
        if let run, let change = StopLogic.changeLine(run) { RunChangeRow(run: run, line: change, chat: chat) }
        if let run { RunResumeRow(run: run, chat: chat) }
      }
      if showsRequests, let req = model.agentRequests.first {
        AgentRequestCard(request: req) { decision in
          Task { await model.resolveAgentRequest(req.id, decision) }
        }
        .id(req.id)
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
      }
      Color.clear.frame(height: 1).id("agent-bottom")
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .animation(.easeOut(duration: 0.18), value: lines.count)
    .animation(Theme.spring, value: model.agentRequests.first?.id)

    if snapshot { snapshotBody(content, hasLines: !lines.isEmpty) } else { liveBody(content, lines: lines) }
  }

  /// Bilder zeigen das Ende (wie beim Mitlaufen) bzw. den Anfang mit der Pille.
  @ViewBuilder private func snapshotBody(_ content: some View, hasLines: Bool) -> some View {
    let align: Alignment = previewScrolledUp ? .top : .bottom
    let pinned = content.fixedSize(horizontal: false, vertical: true).frame(minHeight: 0, maxHeight: .infinity, alignment: align)
    Group {
      if fillHeight { pinned } else { CappedHeight(maxHeight: CappedScroll<EmptyView>.limit(maxHeight, contentCap: contentCap)) { pinned } }
    }
    .clipShape(Rectangle())
    .overlay(alignment: .bottom) { if previewScrolledUp && hasLines { jumpPill {} } }
  }

  private func liveBody(_ content: some View, lines: [AgentMessage]) -> some View {
    // Ändert sich bei jeder neuen Zeile und bei jedem Stück Live-Text.
    let growth = lines.count &* 31 &+ (lines.last.map { $0.text.count &+ ($0.detail?.count ?? 0) } ?? 0)
    return ScrollViewReader { proxy in
      let scroll = ScrollView(.vertical, showsIndicators: fillHeight) {
        content.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Self.space)) }) { rect in
          follow.update(offset: -rect.minY, viewport: viewport, content: rect.height)
        }
      }
      .coordinateSpace(name: Self.space)
      .scrollBounceBehavior(.basedOnSize)
      .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { viewport = $0 }
      Group {
        if fillHeight { scroll.frame(maxHeight: .infinity) }
        else { CappedHeight(maxHeight: CappedScroll<EmptyView>.limit(maxHeight, contentCap: contentCap)) { scroll }.clipShape(Rectangle()) }
      }
      .overlay(alignment: .bottom) {
        if follow.showsJumpPill && !lines.isEmpty {
          jumpPill { follow.jumped(); proxy.scrollTo("agent-bottom", anchor: .bottom) }
            .transition(.opacity)
        }
      }
      .animation(Theme.ease(0.2), value: follow.showsJumpPill)
      .onChange(of: growth) { _, _ in if follow.following { proxy.scrollTo("agent-bottom", anchor: .bottom) } }
      .onChange(of: model.agentRequests.first?.id) { _, _ in if follow.following { proxy.scrollTo("agent-bottom", anchor: .bottom) } }
      .onChange(of: run?.id) { _, _ in follow.jumped(); proxy.scrollTo("agent-bottom", anchor: .bottom) }
      .onChange(of: chat.jumpTo) { _, target in
        guard let target, let runId = run?.id else { return }
        chat.expanded.insert(AgentChatState.stepKey(runId, target))
        follow.leave()
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(target, anchor: .top) }
        chat.jumpTo = nil
      }
      .onAppear { proxy.scrollTo("agent-bottom", anchor: .bottom) }
    }
  }

  private func jumpPill(_ action: @escaping () -> Void) -> some View {
    Button("Nach unten ↓", action: action)
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      .padding(.bottom, 6)
      .help("Zum Ende des Verlaufs springen")
  }
}

extension AgentTranscript where Header == EmptyView {
  init(chat: AgentChatState, run: AgentRun?, showsRequests: Bool = true, maxHeight: CGFloat = 200, previewScrolledUp: Bool = false) {
    self.init(chat: chat, run: run, showsRequests: showsRequests, maxHeight: maxHeight, previewScrolledUp: previewScrolledUp) { EmptyView() }
  }
}

/// Eine Zeile des Verlaufs: Auftrag als s2-Blase rechts, Antwort mit Kugel als Markdown, Schritte und Freigaben leise.
struct AgentMessageRow: View {
  /// Öffnet das Terminal mit `claude /login` (Datei im App-Support-Ordner, nur für den Nutzer ausführbar;
  /// Claude startet im leeren Ordner `~/Lumi Agenten/anmeldung`).
  static func openLogin() {
    let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("de.felix.taby", isDirectory: true)
    if let url = AgentSetupHelp.writeLoginScript(folder: folder) { NSWorkspace.shared.open(url) }
  }

  let message: AgentMessage
  var runId = ""
  /// Läuft der Lauf noch (Cursor im Live-Text, Spinner am Werkzeug)?
  var running = false
  var chat: AgentChatState?
  @Environment(\.tabyPageWidth) private var pageWidth

  var body: some View {
    switch message.kind {
    case .user:
      HStack(spacing: 0) {
        Spacer(minLength: 0)
        Text(message.text)
          .font(.system(size: 13))
          .foregroundStyle(Theme.text)
          .textSelection(.enabled)
          .padding(.horizontal, 14)
          .padding(.vertical, 8)
          .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface2))
          .frame(maxWidth: pageWidth * 0.7, alignment: .trailing)
      }
    case .text:
      // Antworten ohne Figur – sie sitzt nur in der Eingabe.
      HStack(alignment: .top, spacing: 0) {
        AgentMarkdownView(text: message.text, streaming: running && message.detail == AgentToolDetail.streamingMarker)
        Spacer(minLength: 0)
      }
      .frame(maxWidth: 560 + 32, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .leading)
    case .tool:
      if let detail = AgentToolDetail.decode(message.detail) {
        let key = AgentChatState.stepKey(runId, message.id)
        AgentStepRow(message: message, detail: detail, runRunning: running,
                     expanded: chat?.expandedBinding(key) ?? .constant(false))
      } else {
        legacyTool
      }
    case .approval:
      let denied = AgentChatLogic.isDenied(message)
      Text((denied ? "✕ " : "✓ ") + message.text)
        .font(.system(size: 12))
        .foregroundStyle(denied ? Theme.warn : Theme.tertiary)
        .lineLimit(2)
        .padding(.leading, 32)
    case .result:
      AgentMarkdownView(text: message.text, size: 12, color: Theme.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 32)
    case .error:
      VStack(alignment: .leading, spacing: 8) {
        Text(message.text)
          .font(.system(size: 12))
          .foregroundStyle(Theme.warn)
          .textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
        if message.text == AgentSetupHelp.loginNeeded {
          Button("Bei Claude anmelden …") { Self.openLogin() }
            .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
            .accessibilityHint("Öffnet das Terminal mit der Anmeldung für Claude Code")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.leading, 32)
    }
  }

  /// Schritte aus älteren Läufen (Detail ist nur Pfad oder Befehl).
  private var legacyTool: some View {
    HStack(spacing: 5) {
      Text("✓").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      Text(message.text).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
      if let detail = message.detail {
        Text(detail)
          .font(.system(size: 12, design: .monospaced))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      Spacer(minLength: 0)
    }
    .padding(.leading, 32)
  }
}

/// Eingabefeld unten: Antwort an einen fertigen Lauf, neue Aufgabe, oder Stopp während des Laufs.
struct AgentInputBar: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  @ObservedObject var chat: AgentChatState
  let run: AgentRun?
  @AppStorage("lumi.agent.directory") private var directory = ""

  private var reply: Bool { AgentChatLogic.canReply(run) }
  private var running: Bool { run?.isRunning ?? false }
  private var locked: Bool { model.stop.locked }
  private var placeholder: String { locked ? StopLogic.agentPlaceholder : reply ? "Antwort an Claude …" : "Neue Aufgabe …" }
  /// Neue Aufgaben starten im Ordner des gewählten Laufs, sonst im globalen Ordner.
  private var folder: String { AgentChatLogic.newTaskFolder(run, global: AgentRunLogic.currentFolder(directory)) }
  private var canSend: Bool { AgentSend.canSend(run, chat: chat, locked: locked) }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let q = chat.checkpointQuestion {
        CheckpointQuestionCard(question: q) { AgentSend.startAnyway(q, chat: chat, model: model) }
          onCancel: { AgentSend.cancelCheckpoint(q, chat: chat) }
          .transition(.opacity)
      }
      HStack(spacing: 10) {
        if run != nil {
          LumiFigure(mood: running ? .thinking : chat.error != nil ? .error : .idle, size: 24, time: snapshot ? 0 : nil)
        }
        if snapshot {
          // Bilder zeigen den Text statt des nativen Feldes (das der Renderer nicht zeichnet).
          Text(chat.draft.isEmpty ? placeholder : chat.draft)
            .font(.system(size: 14))
            .foregroundStyle(chat.draft.isEmpty ? Theme.tertiary : Theme.text)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
          TextField("", text: $chat.draft, prompt: Text(placeholder).foregroundColor(Theme.tertiary))
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .onSubmit { send() }
            .disabled(locked)
        }
        if locked { Button("Freigeben") { Task { await model.stop.release() } }.buttonStyle(RuhigLinkStyle()) }
        else { RuhigKbd(key: "⏎").accessibilityHidden(true) }
        if running {
          Button { stop() } label: { Image(systemName: "stop.fill") }
            .buttonStyle(RoundIconButtonStyle(size: 28))
            .help("Lauf stoppen")
            .accessibilityLabel("Lauf stoppen")
        } else {
          Button { send() } label: { Image(systemName: locked ? "lock.fill" : "arrow.up") }
            .buttonStyle(RoundIconButtonStyle(size: 28, filled: true))
            .disabled(!canSend)
            .help(locked ? "Gesperrt: erst freigeben" : "Senden")
            .accessibilityLabel(locked ? "Gesperrt, erst freigeben" : "Nachricht senden")
        }
      }
      .padding(.leading, 9).padding(.trailing, 10)
      .frame(minHeight: 40)
      .modifier(AgentPillBackground())
      if run != nil, !reply, !running, chat.error == nil, !folder.isEmpty {
        Text("Startet eine neue Aufgabe in \(AgentRunLogic.folderName(folder))")
          .font(.system(size: 12))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
          .padding(.horizontal, 14)
      }
      if let error = chat.error {
        Text(error)
          .font(.system(size: 12))
          .foregroundStyle(Theme.warn)
          .lineLimit(3)
          .padding(.horizontal, 14)
      }
    }
  }

  private func send() { AgentSend.send(run, folder: folder, chat: chat, model: model, locked: locked) }

  private func stop() { AgentSend.stop(run, model: model) }
}

/// Senden und Stopp für das Eingabefeld. Reiter und eigenes Fenster teilen diese Logik.
@MainActor
enum AgentSend {
  static func canSend(_ run: AgentRun?, chat: AgentChatState, locked: Bool = false) -> Bool {
    let text = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines)
    return !StopLogic.inputLocked(stopped: locked) && !(run?.isRunning ?? false) && !chat.sending && !text.isEmpty && chat.checkpointQuestion == nil
  }

  /// Antwort an einen fertigen Lauf (`continue`), sonst neue Aufgabe im Ordner `folder`.
  static func send(_ run: AgentRun?, folder: String, chat: AgentChatState, model: AppModel, locked: Bool = false) {
    guard canSend(run, chat: chat, locked: locked) else { return }
    let reply = AgentChatLogic.canReply(run)
    if !reply && folder.isEmpty {
      chat.error = "Wähle zuerst einen Ordner für den Agenten."
      return
    }
    chat.sending = true
    chat.error = nil
    let target = reply ? run?.id : nil
    let prompt = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines), dir = folder
    chat.draft = ""
    launch(.init(prompt: prompt, folder: dir, continuing: target, reason: ""), chat: chat, model: model, requireCheckpoint: true)
  }

  /// Startet bzw. setzt fort. Meldet der Kern `NO_CHECKPOINT`, kommt die Rückfrage statt eines Fehlers; der Text bleibt erhalten.
  private static func launch(_ q: StopLogic.CheckpointQuestion, chat: AgentChatState, model: AppModel, requireCheckpoint: Bool) {
    chat.sending = true
    Task {
      let result: ToolResult<AgentRun>
      if let target = q.continuing {
        result = await model.services.continueAgentRun(target, prompt: q.prompt, requireCheckpoint: requireCheckpoint)
      } else {
        result = await model.services.startAgentRun(prompt: q.prompt, directory: q.folder, requireCheckpoint: requireCheckpoint)
      }
      await model.refresh()
      chat.sending = false
      if let started = result.value {
        chat.select(started.id)
      } else if case .failure(let code, let message) = result, code == StopLogic.noCheckpointCode {
        chat.checkpointQuestion = .init(prompt: q.prompt, folder: q.folder, continuing: q.continuing, reason: StopLogic.checkpointReason(message))
      } else {
        if chat.draft.isEmpty, q.prompt != StopLogic.resumePrompt { chat.draft = q.prompt }
        chat.error = result.errorMessage.map { AgentSetupHelp.hint(for: $0) ?? $0 } ?? "Das hat nicht geklappt."
      }
    }
  }

  /// „Trotzdem starten“: derselbe Aufruf ohne Rückfrage.
  static func startAnyway(_ q: StopLogic.CheckpointQuestion, chat: AgentChatState, model: AppModel) {
    chat.checkpointQuestion = nil
    chat.error = nil
    launch(q, chat: chat, model: model, requireCheckpoint: false)
  }

  /// „Nicht starten“ (Standard, Esc): nichts startet, der Text steht wieder im Feld.
  static func cancelCheckpoint(_ q: StopLogic.CheckpointQuestion, chat: AgentChatState) {
    chat.checkpointQuestion = nil
    if chat.draft.isEmpty, q.prompt != StopLogic.resumePrompt { chat.draft = q.prompt }
  }

  /// „Fortsetzen“ eines gestoppten Laufs mit festem Satz; ohne Sicherungspunkt kommt dieselbe Rückfrage wie beim Start.
  static func resume(_ run: AgentRun, chat: AgentChatState, model: AppModel) {
    guard StopLogic.canResume(run), !model.stop.locked, !chat.sending else { return }
    chat.error = nil
    launch(.init(prompt: StopLogic.resumePrompt, folder: run.directory, continuing: run.id, reason: ""), chat: chat, model: model, requireCheckpoint: true)
  }

  /// „Alle fortsetzen“ nach der Freigabe: nacheinander; was nicht geht, wird gezählt und ehrlich gemeldet (die erste Rückfrage ohne
  /// Sicherungspunkt erscheint wie sonst, weitere Läufe dieser Art bleiben gestoppt).
  static func resumeAll(chat: AgentChatState, model: AppModel) {
    let runs = (model.state?.agentRuns ?? []).filter(StopLogic.canResume)
    guard !runs.isEmpty, !model.stop.locked, !chat.sending else { return }
    chat.sending = true
    chat.error = nil
    Task {
      var failed = 0
      var message: String?
      for run in runs {
        let r = await model.services.continueAgentRun(run.id, prompt: StopLogic.resumePrompt, requireCheckpoint: true)
        if r.value != nil { continue }
        if case .failure(let code, let text) = r, code == StopLogic.noCheckpointCode, chat.checkpointQuestion == nil {
          chat.checkpointQuestion = .init(prompt: StopLogic.resumePrompt, folder: run.directory, continuing: run.id, reason: StopLogic.checkpointReason(text))
          continue
        }
        failed += 1
        message = message ?? r.errorMessage
      }
      await model.refresh()
      chat.sending = false
      if failed > 0 { chat.error = StopLogic.resumeFailure(failed: failed, total: runs.count, message: message) }
    }
  }

  /// „Zurücksetzen“: ganz (`files == nil`) oder nur diese Dateien. Ergebnis als Zeile und Toast, Fehler mit dem Text des Kerns.
  static func restore(_ run: AgentRun, files: [String]?, chat: AgentChatState, model: AppModel) {
    guard !chat.restoring else { return }
    chat.restoring = true
    chat.restoreError[run.id] = nil
    Task {
      let result = await model.services.restoreAgentRun(run.id, files: files)
      await model.refresh()
      chat.restoring = false
      if let n = result.value {
        let text = StopLogic.restored(count: n, file: files?.first, time: run.checkpointAt.map(StopLogic.hhmm))
        chat.restoreNotice[run.id] = text
        if n > 0 {
          chat.undoable.insert(run.id)
          model.stop.showUndoNotice(text) { undoRestore(run, chat: chat, model: model) }
        } else { chat.undoable.remove(run.id); model.stop.showNotice(text) }
      } else {
        chat.restoreNotice[run.id] = nil
        chat.restoreError[run.id] = result.errorMessage ?? "Das Zurücksetzen hat nicht geklappt."
      }
    }
  }

  /// „Rückgängig“ nach dem Zurücksetzen: stellt den Stand davor wieder her. Fehler mit dem Text des Kerns.
  static func undoRestore(_ run: AgentRun, chat: AgentChatState, model: AppModel) {
    guard !chat.restoring else { return }
    chat.restoring = true
    chat.restoreError[run.id] = nil
    Task {
      let result = await model.services.undoRestoreAgentRun(run.id)
      await model.refresh()
      chat.restoring = false
      chat.undoable.remove(run.id)
      if let n = result.value {
        let text = StopLogic.undone(count: n)
        chat.restoreNotice[run.id] = text
        model.stop.showNotice(text)
      } else {
        chat.restoreNotice[run.id] = nil
        chat.restoreError[run.id] = result.errorMessage ?? "Das Rückgängigmachen hat nicht geklappt."
      }
    }
  }

  static func stop(_ run: AgentRun?, model: AppModel) {
    guard let run else { return }
    Task {
      await model.services.stopAgentRun(run.id)
      await model.refresh()
    }
  }
}

/// Kontrollfeld wie die rechte Spalte von Claude Code: Ordner, Laufzeit, Ausgaben (geänderte Dateien, klickbar),
/// Änderungen (+/−, Klick springt zur ersten), Freigaben; darunter Stopp.
/// Breite setzt der Aufrufer (Fenster: 180 pt; Seitenspalte der Insel; in der schmalen Notch im Verlauf über die volle Breite).
struct AgentControlPanel: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @ObservedObject var chat: AgentChatState
  let run: AgentRun?
  var workspace: AgentWorkspace = .live
  @AppStorage("lumi.agent.directory") private var directory = ""
  @State private var showAllFiles = false

  /// Zwei Spalten statt einer (schmale Notch, im Verlauf über die volle Breite).
  var compact = false

  var body: some View {
    if compact {
      HStack(alignment: .top, spacing: 16) {
        VStack(alignment: .leading, spacing: 12) { memoryField; folderField; elapsedField; changesField; approvalsField }
          .frame(maxWidth: .infinity, alignment: .topLeading)
        VStack(alignment: .leading, spacing: 12) { outputsField; stopButton }
          .frame(maxWidth: .infinity, alignment: .topLeading)
      }
    } else {
      VStack(alignment: .leading, spacing: 14) {
        memoryField; folderField; elapsedField; outputsField; changesField; approvalsField; stopButton
      }
      .frame(maxWidth: .infinity, alignment: .topLeading)
    }
  }

  /// Läuft gerade irgendein Lauf? Dann bleibt „Gedächtnis nutzen“ bis zum Ende unverändert.
  private var anyRunning: Bool { run?.isRunning == true || model.state?.agentRuns.contains(where: \.isRunning) == true }

  /// „Gedächtnis nutzen“ für den nächsten Lauf (Lumi-Ordner freigegeben, Schreibrecht nur dort); nur mit verbundenem Vault.
  @ViewBuilder private var memoryField: some View {
    if ObsidianLogic.isConnected(model.state) {
      VStack(alignment: .leading, spacing: 2) {
        PillToggle(title: "Gedächtnis nutzen", isOn: Binding(
          get: { model.state?.settings.agentMemory ?? false },
          set: { v in
            Task {
              _ = await model.services.updateSettings(SettingsPatch(agentMemory: v), apiKey: nil)
              await model.refresh()
            }
          }))
          .disabled(anyRunning)
        Text(anyRunning ? "Gilt für den nächsten Lauf. Während ein Lauf läuft, ist der Schalter gesperrt."
             : "Lumi-Ordner freigegeben, Schreibrecht nur dort")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var folder: String { run?.directory ?? AgentRunLogic.currentFolder(directory) }
  private var files: [AgentOutputs.File] { run.map { AgentOutputs.files($0, workspace: workspace) } ?? [] }

  private var folderField: some View {
    field("Ordner") {
      if folder.isEmpty {
        value("–")
      } else {
        VStack(alignment: .leading, spacing: 2) {
          Label(AgentRunLogic.folderName(folder), systemImage: "folder")
            .font(.system(size: 12))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(folder)
          Button("Im Finder zeigen") { AgentOutputs.reveal(folder, workspace: workspace) }
            .buttonStyle(RuhigLinkStyle(muted: true))
        }
      }
    }
  }

  @ViewBuilder private var elapsedField: some View {
    if let since = run.flatMap({ $0.isRunning ? AgentChatLogic.elapsed(startedAt: $0.startedAt, now: NowResolver.now(nowEnv)) : nil }) {
      field("Läuft seit") { value(since) }
    }
  }

  private var outputsField: some View {
    let files = files
    return VStack(alignment: .leading, spacing: 4) {
      RuhigCap(text: "Ausgaben", count: files.isEmpty ? nil : files.count)
      if files.isEmpty {
        value("keine")
      } else {
        ForEach(showAllFiles ? files : Array(files.prefix(AgentOutputs.shownFiles))) { fileRow($0) }
        if files.count > AgentOutputs.shownFiles {
          Button(showAllFiles ? "Weniger anzeigen" : "Mehr anzeigen (\(files.count - AgentOutputs.shownFiles))") { showAllFiles.toggle() }
            .buttonStyle(RuhigLinkStyle(muted: true))
        }
      }
    }
  }

  private var changesField: some View {
    let totals = run.map(AgentOutputs.totals) ?? (0, 0)
    return field("Änderungen") {
      if totals.0 + totals.1 == 0 {
        value("keine")
      } else {
        Button { chat.jumpTo = run.flatMap(AgentOutputs.firstChange) } label: {
          HStack(spacing: 6) {
            Text("+\(totals.0)").foregroundStyle(Theme.accent)
            Text("−\(totals.1)").foregroundStyle(Theme.warn)
          }
          .font(.system(size: 12, design: .monospaced))
        }
        .buttonStyle(.plain)
        .help("Zur ersten Änderung im Verlauf")
        .accessibilityLabel("\(totals.0) Zeilen hinzugefügt, \(totals.1) entfernt. Zur ersten Änderung springen")
      }
    }
  }

  private var approvalsField: some View {
    let pending = !model.agentRequests.isEmpty
    return field("Freigaben") {
      HStack(spacing: 6) {
        if pending { RuhigDot(kind: .warn) }
        value(pending ? "offen" : "keine")
      }
    }
  }

  @ViewBuilder private var stopButton: some View {
    if let run, run.isRunning {
      Button("Stopp") {
        Task { await model.services.stopAgentRun(run.id); await model.refresh() }
      }
      .buttonStyle(PillButtonStyle(kind: .danger))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, 4)
    }
  }

  /// Klick öffnet (HTML im Browser), Programme und Skripte zeigt Lumi nur im Finder.
  private func fileRow(_ file: AgentOutputs.File) -> some View {
    Button { AgentOutputs.activate(file, workspace: workspace) } label: {
      HStack(spacing: 6) {
        Image(systemName: file.symbol)
          .font(.system(size: 11))
          .foregroundStyle(Theme.tertiary)
          .frame(width: 14)
        Text(file.relative)
          .font(.system(size: 12))
          .foregroundStyle(Theme.text)
          .lineLimit(1)
          .truncationMode(.middle)
        Spacer(minLength: 0)
      }
      .padding(.vertical, 2)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(file.relative)
    .contextMenu {
      Button("Im Finder zeigen") { AgentOutputs.reveal(file.path, workspace: workspace) }
      Button("Pfad kopieren") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(file.path, forType: .string)
      }
    }
    .accessibilityLabel("\(file.relative) öffnen")
  }

  private func field<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      RuhigCap(text: label)
      content()
    }
  }

  private func value(_ text: String) -> some View {
    Text(text)
      .font(.system(size: 12))
      .foregroundStyle(Theme.text)
      .lineLimit(1)
  }
}
