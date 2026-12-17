// Handbuch, Gruppe „Sicherheit“: Inhalte; zusammengesetzt in `HandbookContent.chapters` (Handbook.swift).
extension HandbookContent {
  static let sicherheit: [HandbookChapter] = [
    HandbookChapter(id: "datenschutz", title: "Datenschutz", symbol: "hand.raised", sections: [
      HandbookSection(heading: "Wo Daten bleiben", body: "Aufgaben, Notizen und Verlauf liegen auf deinem Mac. Schlüssel und Zugangscodes liegen nur im Schlüsselbund, nie in Dateien oder Protokollen."),
      HandbookSection(heading: "Apple Intelligence", body: "Mit Apple Intelligence als Modell läuft alles auf deinem Mac. Dateisuche, Zusammenfassungen von Dateien und Laufwerken und Mail-Antworten (bei „Nur lokal verarbeiten“) gibt es nur so."),
      HandbookSection(heading: "Cloud-Modelle", body: "Wählst du einen Anbieter über OpenRouter, fragt Lumi beim ersten Chat einmal um Erlaubnis. Mails, Dateinamen und Pfade gehen dann nicht an die Cloud, wenn du das nicht ausdrücklich zulässt. Kontakte sehen Cloud-Modelle nur als Namen und Firmen."),
      HandbookSection(heading: "Protokoll", body: "Unter Einstellungen → Datenschutz siehst du, was Lumi speichert und was im Protokoll steht."),
    ]),
  ]
}
