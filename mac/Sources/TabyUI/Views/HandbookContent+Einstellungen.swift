// Handbuch, Gruppe „Einstellungen“: Inhalte; zusammengesetzt in `HandbookContent.chapters` (Handbook.swift).
extension HandbookContent {
  static let einstellungen: [HandbookChapter] = [
    HandbookChapter(id: "einstellungen", title: "Einstellungen", symbol: "gearshape", sections: [
      HandbookSection(heading: "Öffnen", body: "Menü des Lumi-Symbols → „Einstellungen…“ (⌘,) oder der Reiter Einstellungen in der Notch."),
      HandbookSection(heading: "Die Seiten", body: "Allgemein: Darstellung (Thema, Innenfläche als Karte), Start, Chatverlauf, Reiter, Sicherungen. Notch: was die geschlossene Notch zeigt. KI-Modell: Modell, Schlüssel, Kosten. Kalender & Konten: Kalender, Erinnerungen, Notion, Mail. Aufgaben: Kategorien und Ordner. Tagesablauf: Planung, Abend, Fokus, „Nicht stören“, Rückfragen von Lumi. Stimme & Persönlichkeit: Stimme, Persönlichkeit, Gesprächsstil, Gedächtnis. Datenschutz. Verbindungen: alle Dienste auf einen Blick. Musik. Netzwerk. Export & Schnittstellen: Markdown-Export, MCP. Aufträge: geplante Aufgaben von Lumi. Tastenkürzel. Updates."),
      HandbookSection(heading: "Tastenkürzel", body: "Control+Option+Leertaste: Lumi ein- und ausblenden. Control+Option+N: Schnellerfassung (Gedanke wird Aufgabe, Notiz oder Termin). Control+Option+R: Recherche. Esc: Notch schließen. ⌘1 bis ⌘9: Reiter wählen. ⌘↩: Aufgabe der Erinnerungskarte abhaken. Unter Tastenkürzel änderst du die globalen Kombinationen."),
    ]),
  ]
}
