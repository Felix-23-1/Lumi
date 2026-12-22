// Prüfungen „Lumi beim Sprechen unterbrechen“ (Bauplan W): Grenze ist die Sprachausgabe (Attrappe mit Zähler und
// eigenem Echo-Schutz auf geskripteter Uhr), kein echter Lautsprecher, kein Mikrofon.
import Foundation

/// Sprecher, der „spricht“, bis `stop()` kommt oder `finish()` gerufen wird.
final class StubSpeaker: Speaking {
  let clock: ControllableClock
  let guardian: EchoGuard
  private(set) var spoken: [String] = []
  private(set) var stops = 0
  private var token: Int?
  init(clock: ControllableClock) { self.clock = clock; guardian = EchoGuard(clock: clock) }
  func speak(_ text: String, voice: String?) { spoken.append(text); token = guardian.began(text) }
  func stop() { stops += 1; token = nil; guardian.reset() }
  var isSpeaking: Bool { token != nil }
  func finish() { if let t = token { guardian.finished(t) }; token = nil }
}

enum SpeechInterruptChecks {
  @MainActor static func rig() throws -> (CoreServices, StubSpeaker) {
    let clock = ControllableClock("2026-12-22T09:00")
    let speaker = StubSpeaker(clock: clock)
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: clock, keyStore: InMemoryApiKeyStore(),
                                    systemNotifier: SinkNotifier(), plannerInterval: nil)
    opts.speaker = speaker
    opts.appleIntelligence = false
    return (try CoreServices(options: opts), speaker)
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Unterbrechen: Alles anhalten (Notaus) schweigt auch Lumis Stimme") {
        let (svc, speaker) = try rig()
        speaker.speak("Dein Tag beginnt mit dem Team-Meeting um neun.", voice: nil)
        try expect(speaker.isSpeaking, "Lumi spricht")
        _ = await svc.emergencyStop()
        try expectEqual(speaker.stops, 1, "Notaus stoppt die Stimme genau einmal")
        try expect(!speaker.isSpeaking, "danach still")
      },
      CheckCase("Unterbrechen: interruptSpeech stoppt, meldet es und ist ohne Sprache ein Nichts (idempotent)") {
        let (svc, speaker) = try rig()
        var changes = 0
        svc.subscribe { if case .stateChanged = $0 { changes += 1 } }
        speaker.speak("Morgen hast du drei Termine.", voice: nil)
        try expect(svc.interruptSpeech(), "es sprach etwas")
        try expect(!speaker.isSpeaking, "still")
        try expect(changes >= 1, "die Oberfläche erfährt es (stateChanged)")
        let stopsAfterFirst = speaker.stops
        try expect(!svc.interruptSpeech(), "zweites Mal: nichts zu unterbrechen")
        try expect(!svc.interruptSpeech(), "und noch einmal")
        try expectEqual(speaker.stops, stopsAfterFirst + 2, "stop() ist harmlos, kein Fehler")
        await svc.stopSpeaking()
        try expect(!speaker.isSpeaking, "Vertragsaufruf stopSpeaking wirkt gleich")
      },
      CheckCase("Unterbrechen: danach 0,8 s Echo-Nachlauf, dann hört Lumi wieder zu") {
        let (_, speaker) = try rig()
        speaker.speak("Zwischen Zahnarzt und Anna bleibt eine Stunde frei.", voice: nil)
        speaker.stop()
        try expect(speaker.guardian.isMuted, "direkt nach dem Stopp noch stumm")
        try expect(!speaker.guardian.canAcceptVoiceConfirmation, "Ja/Nein per Stimme noch nicht")
        speaker.clock.advance(seconds: 0.7)
        try expect(speaker.guardian.isMuted, "bei 0,7 s noch stumm")
        speaker.clock.advance(seconds: 0.2)
        try expect(!speaker.guardian.isMuted, "nach 0,9 s offen")
        try expect(speaker.guardian.canAcceptVoiceConfirmation, "Bestätigung wieder möglich")
      },
      CheckCase("Unterbrechen: speakReply endet beim Stopp, der Rest wird nicht nachgeholt") {
        let (svc, speaker) = try rig()
        let t = Task { await svc.speakReply("Das ist ein langer Satz, der mitten drin abgeschnitten wird.") }
        try await Task.sleep(for: .milliseconds(450))
        try expect(speaker.isSpeaking, "spricht")
        svc.interruptSpeech()
        await t.value
        try expectEqual(speaker.spoken.count, 1, "nur der eine Satz, nichts nachgeholt")
        try expect(!speaker.isSpeaking, "still")
      },
      CheckCase("Unterbrechen: Anfang und Ende der Sprache melden stateChanged") {
        let (svc, speaker) = try rig()
        var changes = 0
        svc.subscribe { if case .stateChanged = $0 { changes += 1 } }
        svc.speakAloud("Hallo", voice: nil)
        try expect(changes >= 1, "Beginn gemeldet")
        let atStart = changes
        try await Task.sleep(for: .milliseconds(100))
        speaker.finish()
        try await Task.sleep(for: .milliseconds(900))
        try expect(changes > atStart, "Ende gemeldet")
      },
      CheckCase("Unterbrechen: Einstellung interruptShortcut – Standard, speichern, lesen, alte Daten ohne Feld") {
        let store = try Store.inMemory(clock: ControllableClock("2026-12-22T09:00"))
        var s = try store.settings.get()
        try expectEqual(s.interruptShortcut, "Control+Option+Escape", "alte Daten ohne Schlüssel: Standard")
        s = try store.settings.update(SettingsPatch(interruptShortcut: "Control+Option+X"))
        try expectEqual(s.interruptShortcut, "Control+Option+X", "gespeichert")
        try expectEqual(try store.settings.get().interruptShortcut, "Control+Option+X", "wieder gelesen")
        s = try store.settings.update(SettingsPatch(voiceChatShortcut: "Control+Option+H"))
        try expectEqual(s.interruptShortcut, "Control+Option+X", "andere Änderungen lassen es stehen")
      },
    ]
  }
}
