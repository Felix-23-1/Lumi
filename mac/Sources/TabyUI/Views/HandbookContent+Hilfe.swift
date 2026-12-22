// Handbuch, Gruppe „Hilfe“: Inhalte; zusammengesetzt in `HandbookContent.chapters` (Handbook.swift).
extension HandbookContent {
  static let hilfe: [HandbookChapter] = [
    HandbookChapter(id: "updates", title: "Updates und Einrichtung", symbol: "arrow.down.circle", sections: [
      HandbookSection(heading: "Nach Updates suchen", body: "Menü des Lumi-Symbols → „Nach Updates suchen…“ oder Einstellungen → Updates. Lumi lädt die neue Version, prüft Prüfsumme und Signatur und tauscht die App aus. Was neu ist, steht dabei."),
      HandbookSection(heading: "Einrichtung", body: "Der Einrichtungs-Assistent führt durch Modell, Freigaben (Kalender, Erinnerungen, Mitteilungen, Mikrofon, Bedienungshilfen), Tastenkürzel und Start bei der Anmeldung. Du öffnest ihn später über „Einrichtung…“ im Menü des Lumi-Symbols. „So geht’s…“ zeigt die wichtigsten Gesten noch einmal."),
      HandbookSection(heading: "Erster Start", body: "Lumi kommt nicht aus dem App Store. Beim ersten Öffnen: im Ordner Programme mit Rechtsklick auf Lumi „Öffnen“ wählen und einmal bestätigen. Im Assistenten legt „Einrichtung abschließen“ ein eigenes Zertifikat nur für Lumi an, damit Freigaben nach Updates erhalten bleiben. Fragt macOS nach dem Anmeldepasswort, gib es ein und wähle „Immer erlauben“."),
      HandbookSection(heading: "Beispiel-Tag", body: "Der Beispiel-Tag legt drei Aufgaben, eine Notiz und einen Termin zum Ausprobieren an. „Beispiel-Tag entfernen“ im Menü des Lumi-Symbols räumt sie wieder weg."),
    ]),
    HandbookChapter(id: "hilfe", title: "Wenn etwas hakt", symbol: "lifepreserver", sections: [
      HandbookSection(heading: "Lumi sagt „aktuell“, obwohl es ein Update gibt", body: "Die Update-Adresse steht unter Einstellungen → Updates. GitHub gibt die neue Version bis zu fünf Minuten verzögert aus; dann noch einmal suchen."),
      HandbookSection(heading: "Freigaben fehlen nach einem Update", body: "Schließe die Einrichtung ab („Einrichtung…“ im Menü), damit Lumi sich mit dem lokalen Zertifikat signiert. Dann bleiben Freigaben erhalten."),
      HandbookSection(heading: "Element zeigt „Gesperrt“", body: "Für verschlüsselte Chats fehlt der Sicherheitsschlüssel. Gib ihn unter Verbindungen ein."),
      HandbookSection(heading: "Lumi spricht nicht", body: "Prüfe „Lumi spricht“ und die Stimme unter Stimme & Persönlichkeit. Im Fokus und in Terminen schweigt Lumi absichtlich, nur ausdrücklich gewünschtes Vorlesen und das Sprachgespräch sprechen immer. Willst du Lumi bremsen, drück den Knopf „Unterbrechen“, Esc oder Control+Option+Escape (siehe „Lumi unterbrechen“)."),
      HandbookSection(heading: "Ein Dienst macht Probleme", body: "Einstellungen → Verbindungen zeigt alle Dienste mit Status. Unter Einstellungen → Allgemein gibt die Karte „Diagnose“ Protokoll, Version und Einstellungen ohne Geheimnisse aus (nie Schlüssel oder Nachrichtentexte), zum Beispiel für eine Fehlermeldung."),
    ]),
  ]
}
