// Schnellerfassung (Paket 1): ein Gedanke rein, das Modell sortiert ihn als
// Aufgabe, Notiz oder Termin ein. Die Hülle zeigt diese Ansicht, wenn der
// Kurzbefehl gedrückt wird, und klappt nach `onDone` wieder zu.
import AppKit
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

/// Nur für Bilder: ein vorbereiteter Zustand von Drauflosreden und ein nicht freigegebenes Mikrofon.
struct QuickCapturePreview {
  var ramble: RambleModel
  var micDenied = false
}

public struct QuickCaptureView: View {
  let onDone: () -> Void
  var preview: QuickCapturePreview?
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot

  public init(onDone: @escaping () -> Void) { self.onDone = onDone }
  init(onDone: @escaping () -> Void, preview: QuickCapturePreview?) { self.onDone = onDone; self.preview = preview }

  public var body: some View {
    QuickCaptureContent(services: model.services, onDone: onDone, preview: preview)
  }
}

private struct QuickCaptureContent: View {
  let onDone: () -> Void
  @EnvironmentObject private var model: AppModel
  @StateObject private var capture: QuickCaptureModel
  @StateObject private var ramble: RambleModel
  @State private var focusTick = 0
  @State private var micDenied = false
  /// Wie oft die Liste schon kam: der Erklärsatz unter dem Feld verschwindet nach dreimal (Mockup 1a).
  @AppStorage("rambleListShown") private var listShown = 0
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(services: TabyServices, onDone: @escaping () -> Void, preview: QuickCapturePreview? = nil) {
    self.onDone = onDone
    _capture = StateObject(wrappedValue: QuickCaptureModel(services: services))
    _ramble = StateObject(wrappedValue: preview?.ramble ?? RambleModel(services: services))
    _micDenied = State(initialValue: preview?.micDenied ?? false)
  }

  /// Feld zeigt beim Sprechen den Live-Text, sonst den eigenen Entwurf.
  private var fieldText: Binding<String> {
    Binding(get: { model.listening ? model.transcript : capture.text },
            set: { capture.text = $0 })
  }

  private var locked: Bool { model.stop.locked || ramble.lockedSeen }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      switch ramble.phase {
      case .list:
        RambleListView(ramble: ramble, locked: locked, onEditText: { ramble.discard(); focusTick += 1 },
                       onOpenSettings: { model.onOpenTab?(.settings) }, onFreigeben: release,
                       onDiscard: { ramble.discard(); focusTick += 1 }, onCreated: created)
      case .created:
        RambleSummaryView(ramble: ramble, locked: locked, onOpenTab: { model.onOpenTab?($0) },
                          onMore: { ramble.reset(); focusTick += 1 }, onDone: { ramble.reset(); onDone() }, onFreigeben: release)
      case .empty:
        RambleEmptyView(heard: ramble.heard, onDiscard: { ramble.discard(); focusTick += 1 },
                        onKeepAsNote: keepAsNote, onSpeakAgain: speakAgain)
      case .idle, .sorting:
        inputArea
      case .live:
        inputArea
        RambleLiveView(ramble: ramble)
      }
    }
    .padding(12)
    .frame(width: TabLayout.contentWidth, alignment: .leading)
    .calm(Theme.spring, value: capture.phase)
    .calm(Theme.spring, value: ramble.phase)
    .onAppear {
      consumeDraft()
      focusTick += 1
    }
    .onChange(of: model.captureDraft) { _, _ in consumeDraft() }
    .onChange(of: model.transcript) { _, t in
      if model.listening, capture.kind == .auto, !locked { ramble.liveFeed(t) }
    }
    // Diktat gestartet (Mikrofon-Knopf, Halten-Kürzel oder Menüleiste): die Liste darf mitwachsen.
    .onChange(of: model.listening) { _, on in if on, capture.kind == .auto, !locked { ramble.beginLive() } }
    .onChange(of: locked) { _, now in if now { ramble.stopLive() } }
    .onChange(of: ramble.phase) { _, new in if new == .list { listShown += 1 } }
    .onExitCommand { escape() }
  }

  /// Feld, Art-Auswahl und Statuszeile (wie bisher; „Automatisch“ erkennt mehrere Dinge).
  @ViewBuilder private var inputArea: some View {
    RuhigField(placeholder: locked ? StopLogic.chatPlaceholder : "Was geht dir durch den Kopf?", text: fieldText,
               icon: "bolt", focusTick: focusTick, showsReturn: false, onSubmit: send) {
      micButton
      Button { send() } label: {
        Image(systemName: locked ? "lock.fill" : "arrow.up").font(.system(size: 12, weight: .semibold))
          .frame(width: 26, height: 26)
          .background(Circle().fill(canSend ? Theme.accent : Theme.surface3))
          .foregroundStyle(canSend ? Theme.onAccent : Theme.tertiary)
      }
      .buttonStyle(.plain)
      .disabled(!canSend)
      .accessibilityLabel(locked ? "Gesperrt, erst freigeben" : "Senden")
    }
    .disabled(locked)
    .overlay {
      FieldListenRing(listening: model.listening, level: model.listenLevel, reduceMotion: reduceMotion, snapshot: snapshot)
    }
    HStack(spacing: 8) {
      RuhigSeg(items: QuickCaptureModel.Kind.allCases.map { ($0, $0.title) }, selected: capture.kind) { capture.kind = $0 }
      Spacer(minLength: 0)
      if capture.canSend && !locked {
        Button("Im Chat fragen") { askInChat() }
          .buttonStyle(RuhigLinkStyle())
      }
    }
    statusLine
  }

  private var canSend: Bool { capture.canSend && ramble.phase != .sorting && !locked }

  /// Diktat-Knopf: Sprechen starten bzw. beenden (Text ins Feld; sieht er nach mehreren Dingen aus, wird er sofort zerlegt).
  private var micButton: some View {
    Button { toggleMic() } label: {
      Image(systemName: model.listening ? "waveform" : "mic.fill")
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(model.listening ? Theme.accent : Theme.secondary)
        .symbolEffect(.variableColor.iterative, isActive: model.listening)
        .frame(width: 26, height: 26)
        .contentShape(Circle())
        .opacity(micDenied || locked ? 0.35 : 1)
    }
    .buttonStyle(.plain)
    .disabled(locked)
    .help(micDenied ? "Mikrofon nicht freigegeben – klicken, um es erneut zu versuchen" : model.listening ? "Diktat beenden" : "Diktieren")
    .accessibilityLabel(model.listening ? "Diktat beenden" : micDenied ? "Diktieren, Mikrofon nicht freigegeben" : "Diktieren")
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
    // Das Diktat ist zu Ende (auch von außen beendet): die Live-Liste wird endgültig zerlegt.
    if ramble.liveActive, !locked { Task { await ramble.finishLive(draft) } }
  }

  private func toggleMic() {
    Task {
      if model.listening {
        await model.stopListening(submit: false)
        consumeDraft()
        focusTick += 1
        // Viel auf einmal gesagt: gleich zerlegen (nichts wird angelegt, erst die Liste). Mit Live-Liste macht das `finishLive`.
        if ramble.liveActive {
          let t = capture.text.trimmingCharacters(in: .whitespacesAndNewlines)
          if t.isEmpty { ramble.discard() } else { Task { await ramble.finishLive(t) } }
        } else if ramble.phase == .idle, RambleLogic.usesList(kind: capture.kind, text: capture.text), !locked { ramble.sort(capture.text) }
      } else {
        let serial = model.flashSerial
        await model.startListening()
        if !model.listening, model.flashSerial != serial, let body = model.flash?.body {
          micDenied = RambleLogic.isMicDenied(failureBody: body)
        } else if model.listening {
          micDenied = false
        }
      }
    }
  }

  private func release() { Task { await model.stop.release(); ramble.lockedSeen = false } }

  /// Nach dem Anlegen: Eingabe leeren, Maskottchen freut sich, Listen auffrischen.
  private func created() {
    capture.text = ""
    model.react(.itemAdded)
    Task { await model.refresh() }
  }

  /// „Als Notiz behalten“: der gehörte Text wird eine Notiz (nichts geht verloren).
  private func keepAsNote() {
    ramble.discard()
    capture.kind = .note
    send()
  }

  private func speakAgain() {
    ramble.discard()
    capture.text = ""
    Task { await model.startListening() }
  }

  private func escape() {
    switch ramble.phase {
    case .sorting: ramble.cancelSorting()
    case .live:
      // Abbruch beim Diktat: Mikrofon aus, nichts wird gespeichert, der Text bleibt weg.
      ramble.discard()
      Task { await model.stopListening(submit: false); model.captureDraft = nil }
      focusTick += 1
    case .list, .empty: ramble.discard(); focusTick += 1
    case .created: ramble.reset(); onDone()
    case .idle: ramble.discard(); onDone()
    }
  }

  @ViewBuilder private var statusLine: some View {
    if locked {
      RambleNotice(title: StopLogic.barTitle, action: ("Freigeben", release))
    } else if micDenied {
      RambleNotice(title: RambleLogic.micTitle, detail: RambleLogic.micDetail,
                   action: ("Systemeinstellungen öffnen", openMicSettings))
    } else if ramble.phase == .sorting {
      HStack(spacing: 6) {
        TypingDots()
        Text("Teile in Einträge auf, lese Datum, prüfe Kalender …").font(.system(size: 11)).foregroundStyle(Theme.secondary)
        Spacer(minLength: 0)
        Button("Abbrechen") { ramble.cancelSorting() }.buttonStyle(RuhigLinkStyle(muted: true))
      }
    } else if let n = ramble.notice {
      Label(n, systemImage: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(Theme.warn).lineLimit(3)
    } else if model.listening {
      Text("Ich höre zu – sprich einfach drauflos. Mikrofon klicken beendet, Esc schließt.")
        .font(.system(size: 11)).foregroundStyle(Theme.secondary)
    } else {
      captureStatus
    }
  }

  private func openMicSettings() {
    if let url = URL(string: RambleLogic.micSettingsURL) { NSWorkspace.shared.open(url) }
  }

  @ViewBuilder private var captureStatus: some View {
    switch capture.phase {
    case .editing:
      if RambleLogic.usesList(kind: capture.kind, text: capture.text) {
        Text(RambleLogic.manyHint).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
      } else if capture.kind == .auto && capture.text.isEmpty && listShown < 3 {
        VStack(alignment: .leading, spacing: 2) {
          Text("Viel im Kopf? Einfach drauflosreden: Mikrofon klicken und alles sagen.")
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary)
          Text("Lumi macht daraus einzelne Aufgaben, Termine und Notizen und zeigt sie dir vorher. Angelegt wird erst, wenn du es sagst. Esc schließt.")
            .font(.system(size: 11)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        }
      } else {
        Text("Ich sortiere es als Aufgabe, Notiz oder Termin ein. Esc schließt.")
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
      }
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
    guard canSend else { return }
    // Mehrere Dinge auf einmal: erst die Liste zeigen, angelegt wird nach der Bestätigung.
    if RambleLogic.usesList(kind: capture.kind, text: capture.text) {
      ramble.sort(capture.text)
      return
    }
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
