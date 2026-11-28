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
        try expect(VoiceChatLogic.isBargeIn(heard: "Ich bin da wenn du mich brauchst warte kurz", spoken: spoken), "zwei eigene Wörter unterbrechen")
        try expect(VoiceChatLogic.isBargeIn(heard: "Nein warte bitte", spoken: spoken), "Zwischenruf ohne Echo")
        try expectEqual(VoiceChatLogic.userWords(heard: "Nein warte bitte", spoken: ""), ["nein", "warte", "bitte"], "ohne Vorlesen alles Nutzer")
      },
      CheckCase("Gespräch Echo: Eingabe ohne Echo, mit großem Anfangsbuchstaben") {
        try expectEqual(VoiceChatLogic.inputText(heard: "ich bin da wenn du mich brauchst warte kurz", spoken: spoken), "Warte kurz")
        try expectEqual(VoiceChatLogic.inputText(heard: "  wie spät ist es  ", spoken: nil), "Wie spät ist es")
        try expectEqual(VoiceChatLogic.inputText(heard: "Ich bin da wenn du mich brauchst", spoken: spoken), "")
      },
      CheckCase("Gespräch Bestätigung per Stimme: ja und Verwandte bestätigen, nein und Stopp lehnen ab, sonst nachfragen") {
        for yes in ["ja", "Ja!", "ok", "Okay, mach", "mach das", "bestätigen", "Ja, bitte"] {
          try expectEqual(VoiceChatLogic.answer(yes), .yes, yes)
        }
        for no in ["nein", "Nein danke", "stopp", "Abbrechen", "lieber nicht", "ja, stopp"] {
          try expectEqual(VoiceChatLogic.answer(no), .no, no)
        }
        for unclear in ["vielleicht", "wie bitte", ""] {
          try expectEqual(VoiceChatLogic.answer(unclear), .unclear, unclear)
        }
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
