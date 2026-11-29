// Schnellerfassung (Paket 1): ein Gedanke rein, das Modell sortiert ihn als
// Aufgabe, Notiz oder Termin ein. Die Hülle zeigt diese Ansicht, wenn der
// Kurzbefehl gedrückt wird, und klappt nach `onDone` wieder zu.
import SwiftUI
import TabyCore

/// Testbare Logik der Schnellerfassung (ohne Fenster).
@MainActor
final class QuickCaptureModel: ObservableObject {
  enum Phase: Equatable { case editing, sending, done(String), failed(String) }

  /// Art des Gedankens: automatisch (das Modell sortiert) oder vorgegeben.
  enum Kind: String, CaseIterable { case auto, task, note, event
    var title: String { switch self { case .auto: "Automatisch"; case .task: "Aufgabe"; case .note: "Notiz"; case .event: "Termin" } }
    var hint: String? { switch self { case .auto: nil; case .task: "Als Aufgabe: "; case .note: "Als Notiz: "; case .event: "Als Termin: " } }
  }

  @Published var text = ""
  @Published var kind: Kind = .auto
  @Published private(set) var phase: Phase = .editing
  private let services: TabyServices

  init(services: TabyServices) { self.services = services }

  var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && phase != .sending }

  /// Schickt den Gedanken ab. true bei Erfolg (Text der Antwort steht in `phase`).
  @discardableResult
  func submit() async -> Bool {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, phase != .sending else { return false }
    phase = .sending
    do {
      let messages = try await services.quickCapture((kind.hint ?? "") + t)
      let reply = messages.last(where: { $0.role == .assistant && ($0.content?.isEmpty == false) })?.content
      phase = .done(reply ?? "Erfasst.")
      text = ""
      return true
    } catch {
      phase = .failed(ChatLogic.errorToGerman(error) ?? "Abgebrochen.")
      return false
    }
  }
}

public struct QuickCaptureView: View {
  let onDone: () -> Void
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot

  public init(onDone: @escaping () -> Void) { self.onDone = onDone }

  public var body: some View {
    QuickCaptureContent(services: model.services, onDone: onDone)
  }
}

private struct QuickCaptureContent: View {
  let onDone: () -> Void
  @EnvironmentObject private var model: AppModel
  @StateObject private var capture: QuickCaptureModel
  @State private var focusTick = 0
  @Environment(\.tabySnapshot) private var snapshot

  init(services: TabyServices, onDone: @escaping () -> Void) {
    self.onDone = onDone
    _capture = StateObject(wrappedValue: QuickCaptureModel(services: services))
  }

  /// Feld zeigt beim Sprechen den Live-Text, sonst den eigenen Entwurf.
  private var fieldText: Binding<String> {
    Binding(get: { model.listening ? model.transcript : capture.text },
            set: { capture.text = $0 })
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      RuhigField(placeholder: "Was geht dir durch den Kopf?", text: fieldText, icon: "bolt", focusTick: focusTick,
                 showsReturn: false, onSubmit: send) {
        micButton
        Button { send() } label: {
          Image(systemName: "arrow.up").font(.system(size: 12, weight: .semibold))
            .frame(width: 26, height: 26)
            .background(Circle().fill(capture.canSend ? Theme.accent : Theme.surface3))
            .foregroundStyle(capture.canSend ? Theme.onAccent : Theme.tertiary)
        }
        .buttonStyle(.plain)
        .disabled(!capture.canSend)
        .accessibilityLabel("Senden")
      }
      HStack(spacing: 8) {
        RuhigSeg(items: QuickCaptureModel.Kind.allCases.map { ($0, $0.title) }, selected: capture.kind) { capture.kind = $0 }
        Spacer(minLength: 0)
        if capture.canSend {
          Button("Im Chat fragen") { askInChat() }
            .buttonStyle(RuhigLinkStyle())
        }
      }
      statusLine
    }
    .padding(12)
    .frame(width: TabLayout.contentWidth, alignment: .leading)
    .calm(Theme.spring, value: capture.phase)
    .onAppear {
      consumeDraft()
      focusTick += 1
    }
    .onChange(of: model.captureDraft) { _, _ in consumeDraft() }
    .onExitCommand { onDone() }
  }

  /// Diktat-Knopf: Sprechen starten bzw. beenden (Text ins Feld, nicht gleich senden).
  private var micButton: some View {
    Button { toggleMic() } label: {
      Image(systemName: model.listening ? "waveform" : "mic.fill")
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(model.listening ? Theme.accent : Theme.secondary)
        .symbolEffect(.variableColor.iterative, isActive: model.listening)
        .frame(width: 26, height: 26)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .help(model.listening ? "Diktat beenden" : "Diktieren")
    .accessibilityLabel(model.listening ? "Diktat beenden" : "Diktieren")
  }

  /// Den Text als Entwurf in den Chat holen; abgeschickt wird dort vom Nutzer.
  private func askInChat() {
    ChatController.shared.input = ExplainCardState.chatPrompt(for: capture.text.trimmingCharacters(in: .whitespacesAndNewlines))
    capture.text = ""
    model.onOpenTab?(.chat)
  }

  private func consumeDraft() {
    guard let draft = model.captureDraft else { return }
    capture.text = draft
    model.captureDraft = nil
  }

  private func toggleMic() {
    Task {
      if model.listening {
        await model.stopListening(submit: false)
        focusTick += 1
      } else {
        await model.startListening()
      }
    }
  }

  @ViewBuilder private var statusLine: some View {
    switch capture.phase {
    case .editing:
      Text("Ich sortiere es als Aufgabe, Notiz oder Termin ein. Esc schließt.")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
    case .sending:
      HStack(spacing: 6) {
        TypingDots()
        Text("Sortiere ein…").font(.system(size: 11)).foregroundStyle(Theme.secondary)
      }
    case .done(let reply):
      Label(reply, systemImage: "checkmark.circle")
        .font(.system(size: 12)).foregroundStyle(Theme.accent).lineLimit(2)
        .transition(.opacity)
    case .failed(let error):
      Label(error, systemImage: "exclamationmark.circle")
        .font(.system(size: 12)).foregroundStyle(Theme.warn).lineLimit(3)
    }
  }

  private func send() {
    guard capture.canSend else { return }
    model.isThinking = true
    Task {
      let ok = await capture.submit()
      model.isThinking = false
      if ok {
        model.react(.itemAdded)
        await model.refresh()
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        onDone()
      } else {
        focusTick += 1
      }
    }
  }
}
