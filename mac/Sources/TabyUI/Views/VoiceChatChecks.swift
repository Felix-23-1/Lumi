// Prüfungen der reinen Regeln des Gesprächsmodus (VoiceChatLogic): Echo beim Unterbrechen,
// Antwort auf eine Bestätigung per Stimme, Leerlauf-Ende. Ohne Mikrofon und ohne Modell.
import Foundation
import TabyCore

enum VoiceChatChecks {
  static let spoken = "Ich bin da, wenn du mich brauchst."

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Gespräch Echo: Vorgelesenes zählt nicht als Unterbrechung, eigene Wörter schon") {
        try expectEqual(VoiceChatLogic.userWords(heard: "Ich bin da wenn du mich brauchst", spoken: spoken), [], "reines Echo")
        try expectEqual(VoiceChatLogic.userWords(heard: "Ich bin da wenn du mich brauchst ja", spoken: spoken), ["ja"], "ein eigenes Wort")
        try expect(!VoiceChatLogic.isBargeIn(heard: "da wenn du", spoken: spoken), "Echo-Teilstück unterbricht nicht")
        try expect(!VoiceChatLogic.isBargeIn(heard: "Ich bin da wenn du mich brauchst ja", spoken: spoken), "ein Wort reicht nicht")
        try expect(!VoiceChatLogic.isBargeIn(heard: "Ich bin da wenn du mich brauchst wie spät", spoken: spoken), "zwei eigene Wörter reichen nicht")
        try expect(VoiceChatLogic.isBargeIn(heard: "Ich bin da wenn du mich brauchst warte kurz bitte", spoken: spoken), "drei eigene Wörter unterbrechen")
        for w in ["Stopp", "Halt", "Warte", "Ich bin da wenn du mich brauchst stopp"] {
          try expect(VoiceChatLogic.isBargeIn(heard: w, spoken: spoken), "Haltewort unterbricht immer: \(w)")
        }
        try expect(!VoiceChatLogic.isBargeIn(heard: "Moment", spoken: "Einen Moment bitte, ich schaue nach."), "Haltewort aus Lumis eigenem Satz ist Echo")
        try expect(!VoiceChatLogic.isBargeIn(heard: "Ich bin da wenn du mich brauchten", spoken: spoken), "Fehlhörer der Endung ist kein Zwischenruf")
        try expect(VoiceChatLogic.isBargeIn(heard: "Nein warte bitte", spoken: spoken), "Zwischenruf ohne Echo")
        try expectEqual(VoiceChatLogic.userWords(heard: "Nein warte bitte", spoken: ""), ["nein", "warte", "bitte"], "ohne Vorlesen alles Nutzer")
      },
      CheckCase("Gespräch Echo: Eingabe ohne Echo, mit großem Anfangsbuchstaben") {
        try expectEqual(VoiceChatLogic.inputText(heard: "ich bin da wenn du mich brauchst warte kurz", spoken: spoken), "Warte kurz")
        try expectEqual(VoiceChatLogic.inputText(heard: "  wie spät ist es  ", spoken: nil), "Wie spät ist es")
        try expectEqual(VoiceChatLogic.inputText(heard: "Ich bin da wenn du mich brauchst", spoken: spoken), "")
      },
      CheckCase("Gespräch Bestätigung per Stimme: ja und Verwandte bestätigen, nein und Stopp lehnen ab, sonst nachfragen") {
        for yes in ["ja", "Ja!", "bestätigen", "Ja, bitte"] {
          try expectEqual(VoiceChatLogic.answer(yes), .yes, yes)
        }
        for no in ["nein", "Nein danke", "stopp", "Abbrechen", "lieber nicht", "ja, stopp"] {
          try expectEqual(VoiceChatLogic.answer(no), .no, no)
        }
        for unclear in ["vielleicht", "wie bitte", "", "ok", "okay", "genau", "mach das", "ja das ist doch eine gute Idee"] {
          try expectEqual(VoiceChatLogic.answer(unclear), .unclear, unclear)
        }
      },
      CheckCase("Gespräch Bestätigung per Stimme nur für harmlose, frische, neue Aktionen") {
        let now = Date()
        func p(_ tool: String, age: TimeInterval) -> PendingConfirmation {
          PendingConfirmation(id: "1", tool: tool, summary: "x", createdAt: LocalTime.format(now.addingTimeInterval(-age)))
        }
        try expect(VoiceChatLogic.canConfirmByVoice(p("remember_fact", age: 10), now: now), "harmlos und frisch")
        try expect(!VoiceChatLogic.canConfirmByVoice(p("remember_fact", age: 200), now: now), "zu alt")
        for t in ["send_mail", "call_webhook", "send_telegram", "run_shortcut", "find_secret", "delete_task", "mcp__x__y"] {
          try expect(!VoiceChatLogic.canConfirmByVoice(p(t, age: 1), now: now), "nur per Klick: \(t)")
        }
        let old = PendingConfirmation(id: "a", tool: "remember_fact", summary: "", createdAt: "")
        let new = PendingConfirmation(id: "b", tool: "remember_fact", summary: "", createdAt: "")
        try expectEqual(VoiceChatLogic.newConfirmation(before: ["a"], after: [old, new])?.id, "b", "nur die neue")
        try expect(VoiceChatLogic.newConfirmation(before: ["a"], after: [old]) == nil, "keine neue, nichts vorlesen")
      },
      CheckCase("Gespräch Leerlauf: nach 20 s ohne Eingabe endet er, davor nicht; Abschiedssatz steht fest") {
        try expect(!VoiceChatLogic.shouldEndForIdle(silentSeconds: 19.9), "vor 20 s bleibt er")
        try expect(VoiceChatLogic.shouldEndForIdle(silentSeconds: 20), "bei 20 s endet er")
        try expectEqual(VoiceChatLogic.idleEndLine, spoken)
        try expect(VoiceChat.isEnd("Stopp.") && !VoiceChat.isEnd("stopp den timer"), "Stoppwörter unverändert")
      },
    ]
  }
}
