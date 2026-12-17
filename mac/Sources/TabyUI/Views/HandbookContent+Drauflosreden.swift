// Handbuch, Gruppe „Drauflosreden“: Schnellerfassung per Sprache und Kategorien; zusammengesetzt in `HandbookContent.chapters`.
extension HandbookContent {
  static let drauflosreden: [HandbookChapter] = [
    HandbookChapter(id: "drauflosreden", title: "Drauflosreden", symbol: "waveform", sections: [
      HandbookSection(heading: "Drauflosreden starten", body: "Sprich einfach los: Lumi hört zu und sortiert dein Gerede in Aufgaben, Notizen und Termine. Du startest es im Menü des Lumi-Symbols („Drauflosreden“), über das Mikrofon der Schnellerfassung oder mit dem Halten-Kürzel (Standard Control+Option+D): Taste halten, sprechen, loslassen. Das Kürzel änderst du unter Einstellungen → Tastenkürzel („Drauflosreden (gedrückt halten)“); belegt es schon etwas anderes, sagt Lumi das.",
                     keywords: ["rambleHoldShortcut", "Drauflosreden", "Diktat", "Halten-Kürzel", "sprechen", "Mikrofon"]),
      HandbookSection(heading: "Die Liste entsteht live", body: "Während du sprichst, wächst die Liste mit. Lumi arbeitet dabei ohne Modell und ohne Terminprüfung; Zeilen bleiben stehen und springen nicht. Wenn du aufhörst, sortiert Lumi noch einmal mit Modell und prüft die Termine im Programm auf Überschneidungen. Zeilen, die du angefasst oder abgehakt hast, bleiben dabei unverändert. Esc oder „Abbrechen“ bricht ab; der Notaus sperrt alles."),
      HandbookSection(heading: "Anlegen, auslassen, ändern", body: "Jede Zeile hat einen Haken. Mit den Pfeiltasten gehst du durch die Liste, die Leertaste setzt oder löst den Haken. Über die Art-Markierung machst du aus einer Aufgabe eine Notiz oder einen Termin und umgekehrt. Angelegt wird erst mit „Alle anlegen“ oder „Nur Markierte anlegen“. Zeilen mit Überschneidung bleiben zunächst draußen („ohne 1 mit Überschneidung“); „Doch anlegen“ legt sie trotzdem an."),
      HandbookSection(heading: "Anderer Kalender und Verschiebe-Vorschlag", body: "Hast du mehrere beschreibbare Kalender, wählst du pro Termin „Anderen Kalender“. Überschneidet sich ein Termin, schlägt Lumi die nächste freie Zeit vor („16:00 nehmen“); ein Klick übernimmt sie. Gibt es keine freie Zeit, sagt Lumi das."),
      HandbookSection(heading: "Rückgängig und Wiederherstellen", body: "Nach dem Anlegen steht kurz „N Einträge angelegt · Rückgängig“ (6 Sekunden). Jeder angelegte Eintrag hat zudem sein eigenes „Rückgängig“; die anderen bleiben. Zurückgenommene Einträge lassen sich einzeln oder alle mit „Wiederherstellen“ neu anlegen, nie doppelt."),
    ]),
    HandbookChapter(id: "schnellerfassung-kategorie", title: "Schnellerfassung: Kategorie", symbol: "tag", sections: [
      HandbookSection(heading: "Kategorie für Aufgaben", body: "Wählst du in der Schnellerfassung „Aufgabe“, erscheinen die Kategorien aus Einstellungen → Aufgaben als Auswahl. Ein Klick wählt eine Kategorie, ein zweiter hebt sie auf. „Neue Kategorie“ legt eine an und wählt sie gleich. Beim Anlegen trägt die Aufgabe diese Kategorie; Datum und Uhrzeit liest Lumi weiter aus deinem Text; ein „bis“ davor („Brief an Anna bis Freitag“) geht mit der Angabe aus dem Titel, die Frist bleibt. Das gilt bei Drauflosreden genauso. Bei Drauflosreden setzt du die Kategorie einer Aufgabe über die Art-Markierung der Zeile („Kategorie: …“).",
                     keywords: ["Kategorie", "taskCategories", "Schnellerfassung", "Aufgabe"]),
    ]),
  ]
}
