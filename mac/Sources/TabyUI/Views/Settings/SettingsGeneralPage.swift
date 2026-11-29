// Seite „Allgemein“: Anmeldung, Chatverlauf, Reiter in der Notch, Bedienungshilfen.
import AppKit
import SwiftUI
import TabyCore

extension SettingsView {
  var generalSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "slider.horizontal.3", title: "Start & Verlauf")
      Button { model.onOpenOnboarding?() } label: {
        Label("Einrichtung öffnen", systemImage: "wand.and.stars")
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      .accessibilityLabel("Einrichtungs-Assistent öffnen")
      .withInfo("Führt noch einmal durch Zugang, Kalender, Mitteilungen und Kurzbefehle.")
      PillToggle(title: "Start bei Anmeldung", isOn: $form.startOnLogin)
      PillToggle(title: "Auch nach Entsperren fragen", isOn: $form.askAfterUnlock)
      FieldRow(label: "Chatverlauf behalten", info: "Ältere Nachrichten löscht Lumi automatisch, einmal am Tag.") {
        RuhigSeg(items: [(7, "7 Tage"), (30, "30 Tage"), (90, "90 Tage"), (0, "immer")].map { (id: $0.0, title: $0.1) },
                 selected: form.chatHistoryDays) { form.chatHistoryDays = $0 }
      }
      VStack(alignment: .leading, spacing: 4) {
        Button {
          Task {
            let granted = await model.services.requestPermission(.accessibility)
            notify(granted ? nil : "Bedienungshilfen sind noch nicht erlaubt. Systemeinstellungen → Datenschutz prüfen.",
                   success: "Bedienungshilfen erlaubt")
          }
        } label: {
          Label("Bedienungshilfen erlauben", systemImage: "accessibility")
        }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        .withInfo("Nötig, damit Lumi markierten Text kopieren darf.")
      }
    }
    .tabyCard()
  }

  /// Hinweise vor Terminen und Aufgaben (früher „Erinnerungsvorlauf“). Apple Erinnerungen heißt die Funktion dort nicht.
  var reminderLeadSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "bell", title: "Hinweise")
      FieldRow(label: "Hinweis vorher", info: "Wie viele Minuten vor einem Termin oder einer Aufgabe Lumi dich erinnert.", inline: true) {
        NumberStepper(value: $form.reminderLeadMinutes, step: 5, range: 0...240, unit: " Min")
      }
    }
    .tabyCard()
  }
}
