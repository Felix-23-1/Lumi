// Handbuch, Gruppe „Einstellungen“: Inhalte; zusammengesetzt in `HandbookContent.chapters` (Handbook.swift).
extension HandbookContent {
  static let einstellungen: [HandbookChapter] = [
    HandbookChapter(id: "einstellungen", title: "Einstellungen", symbol: "gearshape", sections: [
      HandbookSection(heading: "Öffnen", body: "Menü des Lumi-Symbols → „Einstellungen…“ (⌘,) oder der Reiter Einstellungen in der Notch."),
      HandbookSection(heading: "Die Seiten", body: "Lumi: Allgemein (Darstellung, Start, Chatverlauf, Reiter, Sicherungen), Notch (was die geschlossene Notch zeigt), Tagesablauf (Planung, Abend, Fokus, „Nicht stören“, Rückfragen von Lumi), Aufgaben (Kategorien und Ordner), Tastenkürzel. Assistent: KI-Modell (Modell, Schlüssel, Kosten), Stimme & Persönlichkeit (Stimme, Persönlichkeit, Gesprächsstil, Gedächtnis), Agenten, Aufträge (geplante Aufgaben von Lumi), Datenschutz. Verbindungen: Verbindungen (alle Dienste auf einen Blick, auch Kalender, Erinnerungen, Mail, Notion), Musik, Netzwerk, Export & Schnittstellen (Markdown-Export, MCP). System: Updates."),
      HandbookSection(heading: "Tastenkürzel", body: "Control+Option+Leertaste: Lumi ein- und ausblenden. Control+Option+N: Schnellerfassung (Gedanke wird Aufgabe, Notiz oder Termin). Control+Option+R: Recherche. Esc: Notch schließen. ⌘1 bis ⌘9: Reiter wählen. ⌘↩: Aufgabe der Erinnerungskarte abhaken. Unter Tastenkürzel änderst du die globalen Kombinationen."),
    ]),
  ]
}
