// Lumi beim Sprechen unterbrechen (Bauplan W): reine Regeln, der gemeinsame Einstieg für Knopf, Esc,
// globales Kürzel und Sprechtaste, die Hinweiszeile unter der Antwort und die drei Sprech-Balken.
// Unterbrochen wird nur die Stimme; der Chat-Text bleibt vollständig, der Rest wird nie nachgeholt.
import SwiftUI
import TabyCore

enum SpeechInterruptLogic {
  static let pillText = "Lumi spricht"
  static let buttonTitle = "Unterbrechen"
  static let buttonHelp = "Lumi verstummen lassen (Esc)"
  static let noticeButton = "Vorlesen unterbrochen"
  static let noticeVoice = "Unterbrochen, weil du gesprochen hast"
  static let toastTitle = "Vorlesen gestoppt"
  static let hermesLine = "Hermes hat geantwortet. Du findest es im Chat."

  /// Lumi spricht: der Zustand aus dem Kern (nach Ende der Ausgabe aktualisiert) oder der Gesprächsmodus.
  static func isSpeaking(state: AppState?, voiceSpeaking: Bool) -> Bool {
    state?.speaking == true || voiceSpeaking
  }

  /// „Control+Option+Escape“ → „⌃⌥Esc“ (Anzeige in der Notch und in Hinweisen).
  static func glyphs(_ shortcut: String) -> String {
    shortcut.split(separator: "+").map { raw -> String in
      switch raw.trimmingCharacters(in: .whitespaces).lowercased() {
      case "control", "ctrl": return "⌃"
      case "option", "alt": return "⌥"
      case "command", "cmd": return "⌘"
      case "shift": return "⇧"
      case "escape": return "Esc"
      case "space": return "Leertaste"
      case "return", "enter": return "⏎"
      case "tab": return "⇥"
      case let k: return k.uppercased()
      }
    }.joined()
  }

  /// Laufband in der geschlossenen Notch, solange Lumi spricht; mit Kürzel, wenn eines eingestellt ist.
  static func notchLine(shortcut: String) -> TickerLine {
    TickerLine(kind: .mods, symbol: "waveform",
               text: shortcut.isEmpty ? "Lumi spricht" : "Lumi spricht · \(glyphs(shortcut))")
  }

  /// Hermes-Text wird nie vorgelesen (Fremdtext, Fernzugriff): stattdessen eine kurze eigene Zeile.
  static func spokenLine(for reply: String) -> String {
    reply.hasPrefix(ChatLogic.hermesPrefix) ? hermesLine : reply
  }
}

/// Merkt, welche Antwort beim Vorlesen abgeschnitten wurde: unter genau dieser Antwort steht die graue Zeile.
@MainActor
final class SpeechInterruptNotice: ObservableObject {
  static let shared = SpeechInterruptNotice()
  @Published private(set) var note: (text: String, line: String)?

  func set(text: String, line: String) { note = (text, line) }
  func clear() { if note != nil { note = nil } }
  func line(for text: String) -> String? { note?.text == text ? note?.line : nil }
}

/// Gemeinsamer Weg zum Schweigen: Knopf, Esc, globales Kürzel, Sprechtaste.
@MainActor
public enum SpeechInterrupt {
  /// Liefert, ob Lumi nach dem letzten Stand gerade sprach (nur dann war es ein Unterbrechen und Esc ist verbraucht).
  /// `force`: auch ohne Stand stoppen (globales Kürzel, Sprechtaste); der Stand kann bei geschlossener Insel bis zu 5 s alt sein,
  /// und `stopSpeaking()` ist ohne Sprache harmlos.
  @discardableResult
  public static func stop(_ model: AppModel, force: Bool = false) -> Bool {
    let was = SpeechInterruptLogic.isSpeaking(state: model.state, voiceSpeaking: VoiceChat.shared.speaking)
    guard was || force else { return false }
    VoiceChat.shared.noteInterrupted(byVoice: false)
    Task {
      await model.services.stopSpeaking()
      await model.refresh()
    }
    return was
  }

  /// Aus einer anderen App (globales Kürzel): stoppen und bei geschlossener Insel kurz bestätigen.
  public static func stopFromShortcut(_ model: AppModel, islandOpen: Bool) {
    if stop(model, force: true), !islandOpen {
      model.showFlash(TabyNotification(title: SpeechInterruptLogic.toastTitle, body: "Lumi ist wieder still."))
    }
  }

  public static var isSpeaking: Bool { VoiceChat.shared.speaking }
}

/// Drei ruhige Balken in Akzent („Lumi spricht“); bei „Bewegung reduzieren“ und im Snapshot stehen sie still.
struct SpeakingBars: View {
  var still = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let animated = !still && !reduceMotion
    TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !animated)) { tl in
      let t = animated ? tl.date.timeIntervalSinceReferenceDate : 0
      HStack(alignment: .bottom, spacing: 2) {
        ForEach(0..<3, id: \.self) { i in
          let h = animated ? 5 + 8 * (0.5 + 0.5 * sin(t * 5.7 + Double(i) * 1.1)) : 9
          Capsule().fill(Theme.accent).frame(width: 2, height: h)
        }
      }
      .frame(height: 14, alignment: .bottom)
    }
    .accessibilityHidden(true)
  }
}

/// Knopf „Unterbrechen“ mit Kapsel „Esc“ (Pille s3 aus dem Ruhig-Baukasten).
struct InterruptButton: View {
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: "stop.fill").font(.system(size: 9))
        Text(SpeechInterruptLogic.buttonTitle)
        RuhigKbd(key: "Esc")
      }
    }
    .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
    .fixedSize()  // der Knopf behält seine Breite; der Platzhalter „Lumi spricht …“ gibt nach
    .help(SpeechInterruptLogic.buttonHelp)
    .accessibilityLabel("Unterbrechen, Lumi spricht")
  }
}
