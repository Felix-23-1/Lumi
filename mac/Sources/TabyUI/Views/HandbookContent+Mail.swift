// Handbuch, Gruppe „Mail“: Inhalte; zusammengesetzt in `HandbookContent.chapters` (Handbook.swift).
extension HandbookContent {
  static let mail: [HandbookChapter] = [
    HandbookChapter(id: "mail", title: "Mail und Nachrichten", symbol: "envelope", sections: [
      HandbookSection(heading: "Mail", body: "Unter Einstellungen → Kalender & Konten verbindest du dein Postfach. Mit „Nur lokal verarbeiten“ (empfohlen) gehen Mail-Inhalte nie an einen Cloud-Anbieter; Antworten formuliert dann nur Apple Intelligence auf deinem Mac. Das Briefing nennt Anzahl und Absender."),
      HandbookSection(heading: "Erinnerung an ungelesene Mails", body: "Lumi meldet sich in einem einstellbaren Abstand (Standard alle 2 Stunden), solange Mails ungelesen sind: Mails ansehen, Mit Lumi durchgehen oder Später. Ausschalten und Abstand: Einstellungen → Tagesablauf."),
      HandbookSection(heading: "Nachrichten", body: "Unter Verbindungen koppelst du Chat-Dienste, zum Beispiel Element/Matrix (Server-Adresse, Benutzer und Sicherheitsschlüssel für verschlüsselte Chats) und Slack. Gesendet wird nur nach deiner Bestätigung."),
    ]),
    HandbookChapter(id: "notion", title: "Notion", symbol: "doc.richtext", sections: [
      HandbookSection(heading: "Zugang und Quellen", body: "Einstellungen → Kalender & Konten → Notion: Zugang mit Zugangscode einrichten (der Code liegt nur im Schlüsselbund), dann Quellen hinzufügen: Link oder ID einer Notion-Seite oder Datenbank."),
      HandbookSection(heading: "Namen der Quellen", body: "Jede Quelle ist im Notion-Reiter ein eigener Chip. Lässt du den Namen leer oder bei „Neue Quelle“, übernimmt Lumi nach dem Einfügen des Links den Titel aus Notion; ein eigener Name bleibt. Die Art (Tickets, To-dos, Weekly) bestimmt nur, wie die Quelle gelesen wird."),
      HandbookSection(heading: "Abgleich", body: "„Aktualisieren“ holt die Aufgaben neu. Oben steht, wann zuletzt geholt wurde."),
    ]),
  ]
}
