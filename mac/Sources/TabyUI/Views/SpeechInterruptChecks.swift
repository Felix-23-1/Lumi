// Prüfungen „Lumi beim Sprechen unterbrechen“ (Bauplan W), Oberfläche: Regeln, Esc-Reihenfolge, Notch-Anzeige, Snapshots.
// Grenze ist der Zustand aus dem Kern (`AppState.speaking`); Stimme und Mikrofon kommen hier nicht vor.
import Foundation
import SwiftUI
import TabyCore

enum SpeechInterruptUIChecks {
  static let answer = "Morgen hast du drei Termine: um 9:00 das Team-Meeting, um 11:30 den Zahnarzt und um 15:00 das Gespräch mit Anna."

  @MainActor static func speakingState(_ speaking: Bool) -> AppState {
    var s = FakeServices(sample: false).current
    s.speaking = speaking
    s.messages = [ChatMessage(role: .user, content: "Was steht morgen an?"), ChatMessage(role: .assistant, content: answer)]
    return s
  }

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Unterbrechen: Kürzel-Anzeige, Notch-Zeile und Sprech-Zustand") { @MainActor in
        try expectEqual(SpeechInterruptLogic.glyphs("Control+Option+Escape"), "⌃⌥Esc")
        try expectEqual(SpeechInterruptLogic.glyphs("Command+Shift+x"), "⌘⇧X")
        try expectEqual(SpeechInterruptLogic.notchLine(shortcut: "Control+Option+Escape").text, "Lumi spricht · ⌃⌥Esc")
        try expectEqual(SpeechInterruptLogic.notchLine(shortcut: "").text, "Lumi spricht", "ohne Kürzel nur der Hinweis")
        try expect(SpeechInterruptLogic.isSpeaking(state: speakingState(true), voiceSpeaking: false), "Kern sagt: spricht")
        try expect(SpeechInterruptLogic.isSpeaking(state: speakingState(false), voiceSpeaking: true), "Gespräch sagt: spricht")
        try expect(!SpeechInterruptLogic.isSpeaking(state: speakingState(false), voiceSpeaking: false), "still")
        try expect(!SpeechInterruptLogic.isSpeaking(state: nil, voiceSpeaking: false), "ohne Stand still")
      },
      CheckCase("Gespräch: „Stopp“ nach einem Zwischenruf bremst nur Lumi, ohne Zwischenruf beendet es das Gespräch") { @MainActor in
        try expectEqual(VoiceChatLogic.utterance("Stopp", afterInterrupt: true), "", "Haltewort allein: nichts zu senden")
        try expectEqual(VoiceChatLogic.utterance("Stopp.", afterInterrupt: true), "", "mit Satzzeichen")
        try expectEqual(VoiceChatLogic.utterance("Warte, verschieb den Zahnarzt auf Donnerstag", afterInterrupt: true),
                        "Verschieb den Zahnarzt auf Donnerstag", "Haltewort fällt aus der Frage")
        try expectEqual(VoiceChatLogic.utterance("Stoppe den Timer", afterInterrupt: true), "Stoppe den Timer", "nur ganze Haltewörter")
        try expect(VoiceChat.isEnd(VoiceChatLogic.utterance("Stopp", afterInterrupt: false)), "Lumi schwieg: Stopp beendet wie bisher")
        try expect(VoiceChat.isEnd(VoiceChatLogic.utterance("Tschüss", afterInterrupt: true)), "Tschüss beendet auch nach Zwischenruf")
        try expect(VoiceChatLogic.isBargeIn(heard: "Stopp", spoken: answer), "Stopp unterbricht weiterhin")
        try expect(!VoiceChatLogic.isBargeIn(heard: "Dort steht das Team Meeting", spoken: answer), "Lumis eigene Worte nicht")
      },
      CheckCase("Gespräch: Hermes-Antworten werden nie vorgelesen, nur eine kurze eigene Zeile") { @MainActor in
        let hermes = ChatLogic.hermesPrefix + "Das Backup lief um 3 Uhr durch, 12 GB."
        let msgs = [ChatMessage(role: .user, content: "Wie lief das Backup?"), ChatMessage(role: .assistant, content: hermes)]
        let line = try expectNotNil(VoiceChat.reply(after: "Wie lief das Backup?", in: msgs), "Antwort gefunden")
        try expectEqual(SpeechInterruptLogic.spokenLine(for: line), "Hermes hat geantwortet. Du findest es im Chat.")
        try expect(!SpeechInterruptLogic.spokenLine(for: line).contains("Backup"), "Hermes-Text kommt nicht vor")
        try expectEqual(SpeechInterruptLogic.spokenLine(for: answer), answer, "Lumis eigene Antwort bleibt")
      },
      CheckCase("Esc: erst Palette, dann Stimme, dann Insel; ohne Sprache schließt Esc wie vorher") { @MainActor in
        let fake = FakeServices(sample: true)
        let model = AppModel(services: fake)
        let clock = ManualClock()
        let store = IslandStore(model: model, geometry: .preview, expansion: .memory(), now: { clock.t })
        @MainActor func speaking(_ on: Bool) async { fake.current.speaking = on; await model.refresh() }
        store.open(tab: .chat)
        try expectEqual(store.mode, .open)
        // Ohne Sprache: Esc schließt.
        await speaking(false)
        try expect(store.escape(), "Esc behandelt")
        try expectEqual(store.mode, .closed, "ohne Sprache schließt Esc die Insel")
        // Mit Sprache: erstes Esc stoppt die Stimme, die Insel bleibt auf.
        store.open(tab: .chat)
        await speaking(true)
        try expect(store.escape(), "Esc stoppt die Stimme")
        try expectEqual(store.mode, .open, "Insel bleibt offen")
        // Die Stimme ist still (der Kern meldet es): zweites Esc schließt.
        await speaking(false)
        try expect(store.escape(), "zweites Esc")
        try expectEqual(store.mode, .closed, "zweites Esc schließt die Insel")
        // Palette zuerst: auch bei sprechender Lumi schließt Esc erst die Palette.
        store.open(tab: .chat)
        store.searchOpen = true
        await speaking(true)
        try expect(store.escape(), "Palette zu")
        try expect(!store.searchOpen, "Palette geschlossen")
        try expectEqual(store.mode, .open, "Insel bleibt")
      },
      CheckCase("Notch: Lumi spricht ersetzt das Laufband, ohne Sprache steht es wieder") { @MainActor in
        let fake = FakeServices(sample: true)
        let model = AppModel(services: fake)
        let clock = ManualClock()
        let store = IslandStore(model: model, geometry: .preview, expansion: .memory(), now: { clock.t })
        store.previewState = fake.current
        store.previewState?.speaking = true
        let spoken = store.tickerLines
        try expectEqual(spoken.map(\.text), ["Lumi spricht · ⌃⌥Esc"], "genau diese Zeile")
        store.previewState?.speaking = false
        try expect(!store.tickerLines.contains { $0.text.hasPrefix("Lumi spricht") }, "danach weg")
      },
      CheckCase("Unterbrechen: Hinweiszeile gehört genau zu der abgeschnittenen Antwort") { @MainActor in
        let n = SpeechInterruptNotice.shared
        n.set(text: answer, line: SpeechInterruptLogic.noticeButton)
        try expectEqual(n.line(for: answer), "Vorlesen unterbrochen")
        try expect(n.line(for: "Eine andere Antwort") == nil, "andere Antwort bleibt ohne Zeile")
        n.clear()
        try expect(n.line(for: answer) == nil, "nach der nächsten Frage weg")
      },
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: TabLayout.contentWidth, height: 420)
    func page(speaking: Bool, notice: String? = nil) -> AnyView {
      let fake = FakeServices(sample: false)
      let model = AppModel(services: fake)
      let chat = ChatController()
      SpeechInterruptNotice.shared.clear()
      if let notice { SpeechInterruptNotice.shared.set(text: answer, line: notice) }
      let v = ChatView(state: speakingState(speaking), controller: chat).tabyPage()
      return AnyView(v.environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
    }
    return [
      SnapshotSpec("view-chat-speaking", size: size) { page(speaking: true) },
      SnapshotSpec("view-chat-interrupted", size: size) { page(speaking: false, notice: SpeechInterruptLogic.noticeButton) },
      SnapshotSpec("view-chat-interrupted-voice", size: size) { page(speaking: false, notice: SpeechInterruptLogic.noticeVoice) },
      ShellSnapshots.island("closed-speaking", height: 120) { s, _ in s.previewState?.speaking = true },
    ]
  }
}
