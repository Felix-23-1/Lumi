// Reiter-Paare für die geteilte Ansicht: Wählt man den linken Reiter, zeigt die Insel von selbst den
// zweiten daneben. Gespeichert als Liste von "links+rechts" (TabyTab.rawValue), je linkem Reiter höchstens einer.
import Foundation

public enum TabPairs {
  /// Voreinstellung: Notizen, Mail und Kalender zeigen die Aufgaben daneben.
  public static let defaults = ["notes+tasks", "mail+tasks", "calendar+tasks"]

  /// Der zweite Reiter zu `tab` (nil = keiner oder ungültig: derselbe Reiter, Einstellungen, unbekannter Name).
  public static func partner(of tab: TabyTab, in pairs: [String]) -> TabyTab? {
    for entry in pairs {
      let parts = entry.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
      guard parts.count == 2, parts[0] == tab.rawValue, let other = TabyTab(rawValue: parts[1]),
            other != tab, other != .settings else { continue }
      return other
    }
    return nil
  }

  /// Neue Liste mit dem Paar für `tab` ersetzt (nil entfernt es); alle anderen Paare bleiben.
  public static func setting(_ partner: TabyTab?, for tab: TabyTab, in pairs: [String]) -> [String] {
    let rest = pairs.filter { !$0.hasPrefix(tab.rawValue + "+") }
    guard let partner, partner != tab, partner != .settings else { return rest }
    return rest + ["\(tab.rawValue)+\(partner.rawValue)"]
  }
}
