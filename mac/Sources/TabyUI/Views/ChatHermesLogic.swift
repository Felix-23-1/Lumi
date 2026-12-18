// Hermes-Chat in der Oberfläche (Plan S1): kleine reine Regeln für Hinweisblock, Platzhalter und Texte.
import Foundation
import TabyCore

enum ChatHermesLogic {
  static let backToastText = "Wieder ein normaler Chat"
  static let workingText = "Hermes arbeitet …"
  static let bannerTitle = "Hermes-Chat"
  static let bannerBody = "Alles, was du hier schreibst, geht an Hermes. Lumi antwortet nicht dazwischen. Eine Frage an Lumi:"
  static let bannerCommand = "/lumi"
  static let bannerBodyTail = "und dein Text."
  static let continueNormal = "Als normalen Chat weiterführen"
  static let toLumiHint = "an Lumi"

  /// Der Hinweisblock steht nur im frischen Hermes-Chat (höchstens eine Nachricht des Nutzers); er scrollt mit weg und wird nicht gespeichert.
  static func showBanner(hermesChat: Bool, display: [DisplayMessage]) -> Bool {
    hermesChat && display.filter { $0.role == .user && !$0.queued }.count <= 1
  }

  // MARK: Fehlerzeile (Mockup 6c)

  static let keptText = "Nachricht bleibt erhalten."
  static let resendText = "Nochmal senden"
  static let checkText = "Verbindung prüfen"
  static let checkingText = "Prüfe …"
  static let checkOkText = "Hermes antwortet."

  /// Text der Fehlerzeile, wenn die Nachricht an Stelle `i` ein Hermes-Fehler ist: Lumi-Zeile mit bekanntem Fehlersatz, davor ein Hermes-Auftrag
  /// (im Hermes-Chat jede Nachricht außer „an Lumi“, sonst ein „/hermes …“). So wird kein anderer Lumi-Satz zur Fehlerzeile.
  static func failureLine(in display: [DisplayMessage], at i: Int, hermesChat: Bool) -> String? {
    guard display.indices.contains(i), display[i].role == .assistant, !display[i].isAction, !display[i].hermes, display[i].row == nil,
          let line = HermesChatRules.failureLine(display[i].text),
          let user = display[..<i].last(where: { $0.role == .user && !$0.queued }) else { return nil }
    let isTask = hermesChat ? !user.toLumi : HermesChatRules.hermesTask(user.text) != nil
    return isTask ? line : nil
  }

  /// „Nochmal senden“ und „Verbindung prüfen“ stehen nur unter der letzten Zeile und nur, wenn nichts läuft und keine Karte wartet.
  static func showActions(in display: [DisplayMessage], at i: Int, busy: Bool, cardsWaiting: Bool) -> Bool {
    !busy && !cardsWaiting && display.last(where: { !$0.queued })?.id == display[i].id
  }

  /// Ergebnis der Prüfung als kurze Zeile; nil bei „nicht eingerichtet“ (dort öffnen die Einstellungen).
  static func checkLine(_ r: HermesCheckResult) -> (text: String, failed: Bool)? {
    switch r {
    case .ok: return (checkOkText, false)
    case .failed(let e): return (e, true)
    case .notSetUp: return nil
    }
  }
}

/// Anzeige unter der Fehlerzeile: Prüfung läuft oder Ergebnis.
enum HermesCheckShown: Equatable {
  case checking
  case result(String, failed: Bool)
  var text: String { if case .result(let t, _) = self { return t }; return "" }
  var failed: Bool { if case .result(_, let f) = self { return f }; return false }
}
