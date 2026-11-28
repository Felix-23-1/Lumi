// Ruhige Seitenspalte: Das eine Feld der Insel wird breiter, wenn der Reiter Platz braucht
// (Kalender, Mail). Offene Zeilen direkt auf Schwarz, ohne Rahmen und ohne Kachel.
import SwiftUI
import TabyCore

/// Reine Regeln der Seitenspalte (ohne Fenster prüfbar).
enum SidePane {
  /// Braucht dieser Reiter gerade die Seitenspalte?
  static func wants(_ tab: TabyTab, state: AppState?) -> Bool {
    // TODO(Haiku): Kalender immer; Mail nur, wenn Mail eingeschaltet ist und es Nachrichten gibt.
    false
  }
}

/// Inhalt der Seitenspalte; Breite und Höhe setzt die Insel (`IslandMetrics.sidePaneWidth`).
struct SidePaneView: View {
  let tab: TabyTab
  let state: AppState?

  var body: some View {
    // TODO(Haiku): Kalender: Tagesüberblick; Mail: wichtigste ungelesene Nachrichten.
    EmptyView()
  }
}
