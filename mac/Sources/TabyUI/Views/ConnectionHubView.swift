// Verbindungen als eigene Ansicht für „Erweiterungen › Verbindungen“. Es ist dieselbe Ansicht wie Einstellungen › Verbindungen
// (Gruppen, Suche, Zeilen, alle Einrichtungen, Serverliste): sie wird nicht nachgebaut, sondern als eingebetteter Host
// der Einstellungsansicht gezeigt (`SettingsLayout.embedded`). Beide Orte teilen den Kern; jeder speichert nur seine eigenen
// Änderungen (`SettingsDraftSync`), darum überschreiben sie sich nicht.
import SwiftUI
import TabyCore

struct ConnectionHubView: View {
  let state: AppState
  /// Zeile, die aufgeklappt werden soll (z. B. „hermes“); wird nach dem Öffnen geleert.
  @Binding var row: String?
  /// Nur Vorschau: Hermes-Zustand statt Dateien und Schlüsselbund.
  var preview: HermesPreview?
  /// Nur Vorschau: Suchtext.
  var query = ""

  var body: some View {
    SettingsView(settings: state.settings, sources: state.calendarSources, jobs: state.jobs, page: .connections, layout: .embedded,
                 privacyState: preview == nil ? nil : state, hubOpen: nil, hubPreview: preview, hubRequest: $row, hubQuery: query)
      .onAppear { row = nil }
  }
}
