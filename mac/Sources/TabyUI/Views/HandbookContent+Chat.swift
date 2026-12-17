// Handbuch, Gruppe „Chat“: Inhalte; zusammengesetzt in `HandbookContent.chapters` (Handbook.swift).
extension HandbookContent {
  static let chat: [HandbookChapter] = [
    HandbookChapter(id: "chat", title: "Chat und Sprache", symbol: "bubble.left.fill", sections: [
      HandbookSection(heading: "Mit Lumi schreiben", body: "Schreib im Chat, was du brauchst: „Erinnere mich morgen um 8 an den Wochenplan.“ Lumi führt Aktionen mit Werkzeugen aus und bestätigt knapp. Das Eingabefeld wächst mit dem Text bis zu sechs Zeilen. Oben im Chat wählst du das Modell."),
      HandbookSection(heading: "Befehle und Gedächtnis", body: "Ein „/“ am Anfang zeigt die Befehle (Skills). „/recherche“ öffnet den Recherche-Agenten. „Merk dir …“ speichert etwas für später; Lumi fragt vorher kurz nach. Gemerkte Dinge siehst und löschst du unter Stimme & Persönlichkeit."),
      HandbookSection(heading: "Dateien ablegen", body: "Zieh eine Datei auf die Notch. Lumi öffnet den Chat und schaut sie sich an."),
      HandbookSection(heading: "Diktat", body: "Das Mikrofon neben dem Eingabefeld schreibt, was du sagst, ins Feld. Abgeschickt wird erst mit Senden."),
      HandbookSection(heading: "Sprachgespräch", body: "Der Knopf mit den Schallwellen neben dem Mikrofon startet ein Gespräch: Lumi hört zu, schickt nach etwa anderthalb Sekunden Pause ab, antwortet laut und hört dann wieder zu. „Stopp“, „Ende“, „Tschüss“, „Danke, das war’s“ oder „Gespräch beenden“ beendet es. Wie Lumi dabei redet, legst du unter Einstellungen → Stimme & Persönlichkeit im Feld „Gesprächsstil im Sprachgespräch“ fest. Der Standard: kurze gesprochene Sätze, bei Unklarheit eine Rückfrage."),
      HandbookSection(heading: "Echo-Schutz im Sprachgespräch", body: "Lumi hört sich nicht selbst zu: Während Lumi spricht und knapp eine Sekunde danach wird nichts aus dem Mikrofon als Eingabe gesendet, und Text, der Lumis eigenem Satz gleicht, wird verworfen. „Ja“ oder „Nein“ auf eine Rückfrage gilt nur, wenn Lumi gerade schweigt. Zwischenrufe gehen weiter: ein Satz von mindestens drei Wörtern oder ein Haltewort wie „Stopp“, „Halt“ oder „Warte“ unterbricht Lumi. Mit Kopfhörern funktioniert alles wie sonst. Zusätzlich schaltet Lumi die Echo-Unterdrückung des Mac ein; geht das nicht, hört Lumi wie gewohnt zu."),
      HandbookSection(heading: "Wie Lumi redet", body: "Unter Stimme & Persönlichkeit wählst du die Persönlichkeit (Direkt, Ruhig, Coach, Locker) und schreibst eigene Anweisungen für den Chat, zum Beispiel „Antworte kurz. Ich arbeite von 9 bis 17 Uhr.“"),
    ]),
  ]
}
