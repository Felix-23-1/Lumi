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
}
