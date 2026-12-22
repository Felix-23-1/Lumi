// Gesprächsmodus: zuhören → nach kurzer Pause senden → Antwort vorlesen → wieder zuhören.
// Lumi hört beim Vorlesen weiter zu und hält bei einem Zwischenruf an. Bestätigungen laufen
// per Stimme. Die reinen Regeln (Echo, Antwortwörter, Leerlauf) stehen in VoiceChatLogic.
import SwiftUI
import TabyCore

@MainActor
final class VoiceChat: ObservableObject {
  /// Ein gemeinsamer Gesprächsmodus: Chat-Knopf, Tastenkürzel und Notch-Anzeige lesen denselben Stand.
  static let shared = VoiceChat()

  @Published private(set) var active = false
  private var loop: Task<Void, Never>?
  /// Lumi ist mit dem Vorlesen fertig (oder hat es nie begonnen).
  private var speakingDone = true { didSet { speaking = !speakingDone } }
  /// Lumi liest gerade vor (die Eingabepille zeigt dann keinen „hört zu“-Ring).
  @Published private(set) var speaking = false
  /// Der Nutzer hat Lumi eben per Knopf, Esc oder Kürzel unterbrochen (nur während einer Äußerung gültig).
  private var interruptedByUser = false
  /// Die Antwort, die gerade vorgelesen wird (für die Zeile „Vorlesen unterbrochen“ unter ihr).
  private var readingReply: String?
  /// So lange Stille (unveränderter Text), dann gilt der Satz als fertig.
  static let pauseSeconds = 1.5
  static let endWords: Set<String> = ["stopp", "stop", "ende", "tschüss", "danke das wars", "gespräch beenden"]

  private enum Utterance { case text(String), idle, stopped }

  func toggle(_ chat: ChatController, _ model: AppModel) {
    if active { stop(model) } else { start(chat, model) }
  }

  func start(_ chat: ChatController, _ model: AppModel) {
    guard !active else { return }
    active = true
    Task { await model.services.setVoiceChat(true) }
    loop = Task { [weak self] in
      await self?.run(chat, model)
      // Selbst beendet (Stoppwort, Leerlauf, kein Mikrofon): aufräumen. Bei stop() erledigt das stop().
      if !Task.isCancelled {
        self?.active = false
        await model.services.setVoiceChat(false)
        await model.stopListening(submit: false)
        model.captureDraft = nil
      }
    }
  }

  func stop(_ model: AppModel) {
    guard active else { return }
    active = false
    loop?.cancel()
    loop = nil
    Task { await model.services.setVoiceChat(false) }
    model.services.stopSpeaking()
    Task {
      await model.stopListening(submit: false)
      model.captureDraft = nil
    }
  }

  /// Knopf, Esc oder Kürzel haben die Stimme gestoppt: Hinweiszeile setzen, Folgesätze (Rückfrage) nicht mehr sprechen.
  /// Die Erkennung startet danach von selbst neu (`speakAndWatch`), Lumi hört sofort wieder zu.
  func noteInterrupted(byVoice: Bool) {
    guard speaking else { return }
    interruptedByUser = true
    if let r = readingReply {
      SpeechInterruptNotice.shared.set(text: r, line: byVoice ? SpeechInterruptLogic.noticeVoice : SpeechInterruptLogic.noticeButton)
    }
  }

  /// Antwort auf die eben gesprochene Frage: letzte Assistenten-Nachricht nach der letzten Nutzer-Nachricht.
  /// (Nicht über die Anzahl: der Zustand hält nur die letzten 80 Nachrichten.)
  static func reply(after text: String, in messages: [ChatMessage]) -> String? {
    guard let i = messages.lastIndex(where: { $0.role == .user }), messages[i].content == text else { return nil }
    return messages[(i + 1)...].last(where: { $0.role == .assistant && !($0.content ?? "").isEmpty })?.content
  }

  static func isEnd(_ text: String) -> Bool {
    endWords.contains(text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)))
  }

  /// Frage zur Bestätigung, so wie Lumi sie vorliest.
  static func question(_ p: PendingConfirmation) -> String {
    "\(ConfirmationCards.title(p)) \(p.summary) Sag ja oder nein."
  }

  private func run(_ chat: ChatController, _ model: AppModel) async {
    var echo: String?                     // Vorgelesenes, dessen Echo beim Zwischenruf herausfällt
    var question: PendingConfirmation?    // Lumi wartet auf ja oder nein
    while active, !Task.isCancelled {
      let heard: String
      switch await listen(model, echoOf: echo) {
      case .stopped:
        return
      case .idle:
        active = false
        await model.stopListening(submit: false)
        model.captureDraft = nil
        await model.services.speakReply(VoiceChatLogic.idleEndLine)
        return
      case .text(let t):
        heard = t
      }
      let interruptedBefore = echo != nil
      echo = nil
      // Nach einem Zwischenruf bremst „Stopp“ nur Lumi; das Gespräch endet erst mit „Ende“, „Tschüss“ …, oder wenn Lumi schwieg.
      let text = VoiceChatLogic.utterance(heard, afterInterrupt: interruptedBefore)
      if text.isEmpty { continue }

      if let q = question {
        // Ja/Nein zählt nur im Ruhezustand: spricht Lumi gerade (oder ist die Nachlaufzeit nicht vorbei), war es Echo.
        guard EchoGuard.shared.canAcceptVoiceConfirmation else { continue }
        question = nil
        switch VoiceChatLogic.answer(text) {
        case .yes:
          if VoiceChatLogic.canConfirmByVoice(q, now: Date()), EchoGuard.shared.canAcceptVoiceConfirmation { await resolve(q, confirm: true, model) }
          else { echo = await speakAndWatch(VoiceChatLogic.clickOnlyLine, model, bargeIn: false) }
        case .no: await resolve(q, confirm: false, model)
        case .unclear:
          question = q
          echo = await speakAndWatch("Bitte sag ja oder nein.", model, bargeIn: false)
        }
        continue
      }

      if Self.isEnd(text) { active = false; return }
      let before = Set((model.state?.pendingConfirmations ?? []).map(\.id))
      SpeechInterruptNotice.shared.clear()
      chat.ask(text, model)
      await chat.wait()
      guard active, !Task.isCancelled else { return }

      if let line = Self.reply(after: text, in: model.state?.messages ?? []) ?? chat.error {
        echo = await speakAndWatch(SpeechInterruptLogic.spokenLine(for: line), model, reply: line)
        if echo != nil { continue }   // Zwischenruf: sofort dem Nutzer zuhören
        if interruptedByUser { continue }   // Knopf/Esc/Kürzel: Rückfrage bleibt als Karte, wird nicht mehr gesprochen
      }
      if let p = VoiceChatLogic.newConfirmation(before: before, after: model.state?.pendingConfirmations ?? []) {
        if VoiceChatLogic.canConfirmByVoice(p, now: Date()) {
          question = p
          echo = await speakAndWatch(Self.question(p), model, bargeIn: false)
        } else {
          echo = await speakAndWatch(VoiceChatLogic.clickOnlyLine, model)
        }
      }
    }
  }

  /// Wartet, bis ein Satz fertig ist. `.idle`, wenn 20 s nichts kam. Der Text ist ohne Echo.
  private func listen(_ model: AppModel, echoOf echo: String?) async -> Utterance {
    if !model.listening { await model.startListening() }
    guard model.listening else { return .stopped }
    var last = ""
    var still = 0.0
    var silent = 0.0
    var heardWhileMuted = false   // Lumi hat (z. B. eine Ansage) gesprochen, während das Mikrofon lief
    while active, !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(300))
      let raw = model.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
      if EchoGuard.shared.isMuted {
        // Halbduplex: Was während Lumis Stimme ankommt, ist Echo und wird verworfen.
        if !raw.isEmpty { heardWhileMuted = true }
        last = ""; still = 0; silent = 0
        continue
      }
      if heardWhileMuted {
        heardWhileMuted = false
        await restartListening(model)
        last = ""; still = 0
        continue
      }
      if raw != last { last = raw; still = 0 } else if !raw.isEmpty { still += 0.3 }
      silent = raw.isEmpty ? silent + 0.3 : 0
      if VoiceChatLogic.shouldEndForIdle(silentSeconds: silent) { return .idle }
      if !raw.isEmpty, still >= Self.pauseSeconds { break }
    }
    guard active, !Task.isCancelled else { return .stopped }
    model.captureDraft = nil
    await model.stopListening(submit: false)
    let heard = model.captureDraft ?? ""
    model.captureDraft = nil
    if EchoGuard.shared.isMuted || (echo == nil && EchoGuard.shared.isEcho(heard)) { return .text("") }
    return .text(VoiceChatLogic.inputText(heard: heard, spoken: echo))
  }

  /// Liest vor und hört dabei zu. Hält bei einem Zwischenruf an und liefert den Satz, dessen Echo
  /// beim nächsten Zuhören herausfällt; sonst nil (und das Zuhören beginnt sauber neu).
  private func speakAndWatch(_ text: String, _ model: AppModel, bargeIn: Bool = true, reply: String? = nil) async -> String? {
    if !model.listening { await model.startListening() }
    interruptedByUser = false
    readingReply = reply
    speakingDone = false
    let task = Task { [weak self] in
      await model.services.speakReply(text)
      self?.speakingDone = true
    }
    while !speakingDone, active, !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(200))
      if bargeIn, VoiceChatLogic.isBargeIn(heard: model.transcript, spoken: text) {
        task.cancel()
        await model.services.stopSpeaking()
        if let reply { SpeechInterruptNotice.shared.set(text: reply, line: SpeechInterruptLogic.noticeVoice) }
        return text
      }
    }
    await task.value
    // Nachlaufzeit abwarten (Echo-Schutz), höchstens 3 s.
    for _ in 0..<30 where EchoGuard.shared.isMuted && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
    if active, !Task.isCancelled { await restartListening(model) }
    return nil
  }

  private func restartListening(_ model: AppModel) async {
    await model.stopListening(submit: false)
    model.captureDraft = nil
    await model.startListening()
  }

  private func resolve(_ p: PendingConfirmation, confirm: Bool, _ model: AppModel) async {
    if confirm {
      let r = await model.services.confirmAction(p.id)
      if r.isOk { model.react(.itemDeleted) } else { model.react(.failed(r.errorMessage ?? "")) }
    } else {
      await model.services.rejectAction(p.id)
    }
    await model.refresh()
  }
}

/// Tastenkürzel für den Gesprächsmodus (TabyApp): Die Insel im Chat öffnen und den Modus umschalten.
@MainActor
public enum VoiceChatShortcut {
  public static var isActive: Bool { VoiceChat.shared.active }

  public static func toggle(_ model: AppModel) {
    VoiceChat.shared.toggle(ChatController.shared, model)
  }
}
