// Reine Logik für den Gesprächsmodus (ohne SwiftUI, ohne Mikrofon): Echo-Filter für das
// Unterbrechen, Antwort auf eine Bestätigung per Stimme, Leerlauf-Ende. Geprüft in VoiceChatChecks.
import Foundation
import TabyCore

enum VoiceChatLogic {
  /// Nach so vielen Sekunden ohne Eingabe endet der Gesprächsmodus.
  static let idleSeconds = 20.0
  static let idleEndLine = "Ich bin da, wenn du mich brauchst."
  /// So viele Nutzerwörter braucht es, um Lumi beim Sprechen zu unterbrechen.
  // Drei, nicht zwei: Fehlhörer des Echos (andere Endung, verschluckte Wörter) sollen nie als Zwischenruf zählen.
  static let bargeInWords = 3

  enum Answer: Equatable { case yes, no, unclear }

  static let yesWords: Set<String> = ["ja", "jo", "jep", "bestätigen", "bestätige", "bestätigt"]
  static let noWords: Set<String> = ["nein", "nee", "stopp", "stop", "abbrechen", "abbrich", "ablehnen", "nicht"]

  /// Nur diese Aktionen darf man per Stimme bestätigen; alles andere (Senden, Löschen, Webhook, MCP …) nur per Klick.
  static let voiceConfirmable: Set<String> = ["remember_fact", "move_event"]
  /// Älter als das: nicht mehr per Stimme annehmen.
  static let maxConfirmationAge: TimeInterval = 120
  /// Eingaben während des Vorlesens und so lange danach zählen nicht als Antwort (Nachlaufzeit des Echo-Schutzes).
  static let afterSpeechIgnoreMs = Int(EchoGuard.tailSeconds * 1000)
  static let clickOnlyLine = "Das bestätige bitte am Mac."

  static func canConfirmByVoice(_ p: PendingConfirmation, now: Date) -> Bool {
    guard voiceConfirmable.contains(p.tool), let made = LocalTime.parse(p.createdAt) else { return false }
    return now.timeIntervalSince(made) <= maxConfirmationAge
  }

  /// Die in diesem Turn neu entstandene Bestätigung (IDs vorher/nachher).
  static func newConfirmation(before: Set<String>, after: [PendingConfirmation]) -> PendingConfirmation? {
    after.first { !before.contains($0.id) }
  }

  /// Kleingeschriebene Wörter ohne Satzzeichen, in Sprechreihenfolge.
  static func words(_ text: String) -> [String] {
    EchoMatch.words(text)
  }

  /// Die Wörter, die nicht zum vorgelesenen Satz gehören: jede Folge von mindestens zwei
  /// Wörtern, die im Satz genauso vorkommt, gilt als Echo des Lautsprechers.
  static func userWords(heard: String, spoken: String) -> [String] {
    let h = words(heard)
    let s = words(spoken)
    var echo = [Bool](repeating: false, count: h.count)
    for i in h.indices {
      var best = 0
      for j in s.indices {
        var k = 0
        while i + k < h.count, j + k < s.count, EchoMatch.same(h[i + k], s[j + k]) { k += 1 }
        best = max(best, k)
      }
      if best >= 2 { for m in i..<(i + best) { echo[m] = true } }
    }
    return h.indices.filter { !echo[$0] }.map { h[$0] }
  }

  /// Unterbrechen: mindestens drei Nutzerwörter, die nicht das Echo sind.
  static func isBargeIn(heard: String, spoken: String) -> Bool {
    let user = userWords(heard: heard, spoken: spoken)
    if user.count >= bargeInWords { return true }
    // Kurze Haltewörter unterbrechen immer, solange Lumi sie nicht selbst gerade gesagt hat.
    let said = Set(words(spoken))
    return user.contains { interruptWords.contains($0) && !said.contains($0) }
  }

  static let interruptWords: Set<String> = ["stopp", "stop", "halt", "warte", "moment", "pause", "ruhe"]

  /// Haltewörter am Anfang einer Eingabe nach einem Zwischenruf: „Stopp“ bremst nur Lumi und gehört nicht in die Frage.
  /// „Stopp“ allein bleibt leer (das Gespräch geht weiter); „Warte, verschieb den Termin“ wird zu „Verschieb den Termin“.
  static func withoutHold(_ text: String) -> String {
    var parts = text.split(whereSeparator: { $0.isWhitespace })
    while let first = parts.first,
          interruptWords.contains(first.trimmingCharacters(in: .punctuationCharacters).lowercased()) {
      parts.removeFirst()
    }
    return capitalized(parts.joined(separator: " "))
  }

  /// Was aus einem fertig gehörten Satz wird: direkt nach einem Zwischenruf ohne Haltewort (leer = nichts zu senden,
  /// das Gespräch geht weiter), sonst unverändert („Stopp“ allein beendet das Gespräch dann wie bisher).
  static func utterance(_ text: String, afterInterrupt: Bool) -> String {
    afterInterrupt ? withoutHold(text) : text
  }

  /// Eingabe für den Chat: das Gehörte ohne Echo, mit großem Anfangsbuchstaben.
  static func inputText(heard: String, spoken: String?) -> String {
    guard let spoken else { return capitalized(heard) }
    return capitalized(userWords(heard: heard, spoken: spoken).joined(separator: " "))
  }

  /// Leerraum zusammenziehen, erster Buchstabe groß (wie der Diktat-Text, ohne MainActor).
  static func capitalized(_ s: String) -> String {
    let collapsed = s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    guard let first = collapsed.first else { return "" }
    return first.uppercased() + collapsed.dropFirst()
  }

  /// Antwort auf eine Bestätigungsfrage. „nein“ und „stopp“ gewinnen: bei Unklarheit lieber nicht ausführen.
  static func answer(_ text: String) -> Answer {
    let w = Set(words(text))
    if !w.isDisjoint(with: noWords) { return .no }
    if !w.isDisjoint(with: yesWords), words(text).count <= 3 { return .yes }
    return .unclear
  }

  /// Leerlauf: seit `silentSeconds` kam nichts in der Erkennung an.
  static func shouldEndForIdle(silentSeconds: Double) -> Bool {
    silentSeconds >= idleSeconds
  }
}
