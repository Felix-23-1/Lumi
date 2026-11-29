// Chat im Agenten-Reiter: Verlauf des gewählten Laufs, Eingabe (Antwort oder neue Aufgabe)
// und das Kontrollfeld rechts. Der Zustand liegt in AgentChatState, damit er das Zuklappen der Notch überlebt.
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

  private static func parse(_ text: String) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm"] {
      formatter.dateFormat = format
      if let date = formatter.date(from: text) { return date }
    }
    return nil
  }
}

/// Auswahl der Läufe als kleine Chips (die letzten vier).
struct AgentRunChips: View {
  let runs: [AgentRun]
  let selectedId: String?
  let onPick: (String) -> Void

  var body: some View {
    HStack(spacing: 6) {
      ForEach(runs.suffix(4), id: \.id) { run in
        let number = (runs.firstIndex(where: { $0.id == run.id }) ?? 0) + 1
        let selected = run.id == selectedId
        Button { onPick(run.id) } label: {
          Text("Lauf \(number)")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(selected ? Theme.text : Color.white.opacity(0.5))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(selected ? Color.white.opacity(0.14) : Color.white.opacity(0.05)))
        }
        .buttonStyle(.plain)
        .help(AgentRunLogic.title(run))
      }
      Spacer(minLength: 0)
    }
  }
}

/// Verlauf des gewählten Laufs; neue Zeilen blenden ein und der Verlauf rutscht nach unten.
struct AgentTranscript: View {
  @EnvironmentObject private var model: AppModel
  let run: AgentRun?
  /// Freigaben als Karte im Verlauf; die Agenten-Seite zeigt sie stattdessen als Zeilen „Wartet auf dich“.
  var showsRequests = true
  var maxHeight: CGFloat = 200

  var body: some View {
    let lines = run.map(AgentChatLogic.lines) ?? []
    let content = VStack(alignment: .leading, spacing: 10) {
      if lines.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          Text("Gib dem Agenten eine Aufgabe.")
            .font(.system(size: 12))
            .foregroundStyle(Theme.tertiary)
          AgentFolderButton()
        }
      } else {
        ForEach(lines) { line in
          AgentMessageRow(message: line)
            .transition(.opacity.combined(with: .offset(y: 4)))
        }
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
    .frame(maxWidth: .infinity, minHeight: 120, alignment: .bottomLeading)
    .animation(.easeOut(duration: 0.18), value: lines.count)
    .animation(Theme.spring, value: model.agentRequests.first?.id)

    // Der Proxy steht außen: er findet die Marke im Inhalt von CappedScroll.
    ScrollViewReader { proxy in
      CappedScroll(maxHeight: maxHeight) { content }
        .onChange(of: lines.count) { _, _ in scrollDown(proxy) }
        .onChange(of: model.agentRequests.first?.id) { _, _ in scrollDown(proxy) }
        .onAppear { scrollDown(proxy) }
    }
  }

  private func scrollDown(_ proxy: ScrollViewProxy) {
    withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("agent-bottom", anchor: .bottom) }
  }
}

/// Eine Zeile des Verlaufs: Auftrag als Blase, Antwort ohne Rahmen, Schritte und Freigaben leise.
struct AgentMessageRow: View {
  let message: AgentMessage

  var body: some View {
    switch message.kind {
    case .user:
      HStack(spacing: 0) {
        Spacer(minLength: 56)
        Text(message.text)
          .font(.system(size: 13))
          .foregroundStyle(Theme.text)
          .textSelection(.enabled)
          .padding(.horizontal, 12)
          .padding(.vertical, 8)
          .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
      }
    case .text:
      Text(message.text)
        .font(.system(size: 13))
        .foregroundStyle(Color.white.opacity(0.9))
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    case .tool:
      HStack(spacing: 5) {
        Text("✓").font(.system(size: 11.5)).foregroundStyle(Theme.green.opacity(0.7))
        Text(message.text).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.5)).lineLimit(1)
        if let detail = message.detail {
          Text(detail)
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundStyle(Color.white.opacity(0.65))
            .lineLimit(1)
            .truncationMode(.middle)
        }
        Spacer(minLength: 0)
      }
    case .approval:
      let denied = AgentChatLogic.isDenied(message)
      Text((denied ? "✕ " : "✓ ") + message.text)
        .font(.system(size: 11.5))
        .foregroundStyle(denied ? Theme.red.opacity(0.8) : Theme.green.opacity(0.7))
        .lineLimit(2)
    case .result:
      Text(message.text)
        .font(.system(size: 12))
        .foregroundStyle(Color.white.opacity(0.7))
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    case .error:
      Text(message.text)
        .font(.system(size: 12))
        .foregroundStyle(Theme.red.opacity(0.8))
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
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
  private var placeholder: String { reply ? "Antwort an Claude …" : "Neue Aufgabe …" }
  /// Neue Aufgaben starten im Ordner des gewählten Laufs, sonst im globalen Ordner.
  private var folder: String { AgentChatLogic.newTaskFolder(run, global: directory) }
  private var canSend: Bool { AgentSend.canSend(run, chat: chat) }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        if snapshot {
          // Bilder zeigen den Text statt des nativen Feldes (das der Renderer nicht zeichnet).
          Text(chat.draft.isEmpty ? placeholder : chat.draft)
            .font(.system(size: 13))
            .foregroundStyle(chat.draft.isEmpty ? Theme.tertiary : Theme.text)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
          TextField(placeholder, text: $chat.draft)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .onSubmit { send() }
        }
        if running {
          Button { stop() } label: {
            Image(systemName: "stop.fill")
              .font(.system(size: 10, weight: .bold))
              .foregroundStyle(Theme.red)
              .frame(width: 26, height: 26)
              .background(Circle().fill(Theme.red.opacity(0.14)))
          }
          .buttonStyle(.plain)
          .help("Lauf stoppen")
          .accessibilityLabel("Lauf stoppen")
        } else {
          Button { send() } label: {
            Image(systemName: "arrow.up")
              .font(.system(size: 12, weight: .bold))
              .foregroundStyle(canSend ? Color.black : Color.white.opacity(0.4))
              .frame(width: 26, height: 26)
              .background(Circle().fill(canSend ? Color.white.opacity(0.9) : Color.white.opacity(0.12)))
          }
          .buttonStyle(.plain)
          .disabled(!canSend)
          .accessibilityLabel("Nachricht senden")
        }
      }
      .padding(.horizontal, 14)
      .frame(height: 40)
      .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.07)))
      if run != nil, !reply, !running, chat.error == nil, !folder.isEmpty {
        Text("Startet eine neue Aufgabe in \(AgentRunLogic.folderName(folder))")
          .font(.system(size: 11))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
          .padding(.horizontal, 6)
      }
      if let error = chat.error {
        Text(error)
          .font(.system(size: 11))
          .foregroundStyle(Theme.red.opacity(0.8))
          .lineLimit(3)
          .padding(.horizontal, 6)
      }
    }
  }

  private func send() { AgentSend.send(run, folder: folder, chat: chat, model: model) }

  private func stop() { AgentSend.stop(run, model: model) }
}

/// Senden und Stopp für das Eingabefeld. Reiter und eigenes Fenster teilen diese Logik.
@MainActor
enum AgentSend {
  static func canSend(_ run: AgentRun?, chat: AgentChatState) -> Bool {
    let text = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines)
    return !(run?.isRunning ?? false) && !chat.sending && !text.isEmpty
  }

  /// Antwort an einen fertigen Lauf (`continue`), sonst neue Aufgabe im Ordner `folder`.
  static func send(_ run: AgentRun?, folder: String, chat: AgentChatState, model: AppModel) {
    guard canSend(run, chat: chat) else { return }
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
    Task {
      let result: ToolResult<AgentRun>
      if let target {
        result = await model.services.continueAgentRun(target, prompt: prompt)
      } else {
        result = await model.services.startAgentRun(prompt: prompt, directory: dir)
      }
      await model.refresh()
      chat.sending = false
      if let started = result.value {
        chat.select(started.id)
      } else {
        if chat.draft.isEmpty { chat.draft = prompt }
        chat.error = result.errorMessage ?? "Das hat nicht geklappt."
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

/// Kontrollfeld: Ordner, Laufzeit, geänderte Dateien, Freigaben; darunter Stopp und Neu.
/// Breite setzt der Aufrufer (Reiter: 130 pt rechts; Seitenspalte: ganze Spaltenbreite).
struct AgentControlPanel: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @ObservedObject var chat: AgentChatState
  let run: AgentRun?
  @AppStorage("lumi.agent.directory") private var directory = ""

  var body: some View {
    let folder = run?.directory ?? directory
    let pending = !model.agentRequests.isEmpty
    VStack(alignment: .leading, spacing: 12) {
      field("ORDNER") {
        if folder.isEmpty {
          value("–")
        } else {
          Text(AgentRunLogic.folderName(folder))
            .font(.system(size: 12))
            .foregroundStyle(Color.white.opacity(0.85))
            .lineLimit(1)
            .truncationMode(.middle)
            .help(folder)
        }
      }
      field("LÄUFT SEIT") {
        value(run.flatMap { $0.isRunning ? AgentChatLogic.elapsed(startedAt: $0.startedAt, now: NowResolver.now(nowEnv)) : nil } ?? "–")
      }
      field("GEÄNDERT") {
        let files = run?.changedFiles ?? []
        value(AgentChatLogic.changedLabel(files))
          .help(files.isEmpty ? "Keine Dateien geändert" : files.joined(separator: "\n"))
      }
      field("FREIGABEN") {
        HStack(spacing: 6) {
          if pending { Circle().fill(Theme.amber).frame(width: 6, height: 6) }
          value(pending ? "offen" : "keine")
        }
      }
      Spacer(minLength: 8)
      if let run, run.isRunning {
        Button {
          Task { await model.services.stopAgentRun(run.id); await model.refresh() }
        } label: {
          Text("Stopp")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.red.opacity(0.9))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.red.opacity(0.10)))
        }
        .buttonStyle(.plain)
      }
      Button { chat.startNew() } label: {
        Text("Neu")
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(Color.white.opacity(0.85))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 7)
          .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.07)))
      }
      .buttonStyle(.plain)
      .help("Eine neue Aufgabe beginnen")
    }
    .frame(maxHeight: .infinity, alignment: .topLeading)
  }

  private func field<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label)
        .font(.system(size: 10, weight: .semibold))
        .tracking(0.6)
        .foregroundStyle(Color.white.opacity(0.35))
      content()
    }
  }

  private func value(_ text: String) -> some View {
    Text(text)
      .font(.system(size: 12))
      .foregroundStyle(Color.white.opacity(0.85))
      .lineLimit(1)
  }
}
