// Handbuch, Gruppe „Alltag“: Inhalte; zusammengesetzt in `HandbookContent.chapters` (Handbook.swift).
extension HandbookContent {
  static let alltag: [HandbookChapter] = [
    HandbookChapter(id: "heute", title: "Heute", symbol: "house.fill", sections: [
      HandbookSection(heading: "Überblick", body: "Der Reiter Heute zeigt Begrüßung, Briefing, Termine und Aufgaben des Tages, laufende Timer und die Musik, die gerade spielt. Das Briefing kommt aus deinem Kalender und deinen Aufgaben und funktioniert auch ohne Modell und ohne Netz."),
      HandbookSection(heading: "Tagesplan", body: "Lumi legt deine Aufgaben in die freien Lücken zwischen den Terminen, in Blöcken der Länge, die du eingestellt hast (Einstellungen → Tagesablauf). Du wählst die Aufgaben und Uhrzeiten und kannst Blöcke festsetzen. Ändern sich Termine, plant Lumi um."),
      HandbookSection(heading: "Vorlesen", body: "Der Vorlesen-Knopf liest die Termine der nächsten Zeit und die offenen Aufgaben vor, auch wenn „Lumi spricht“ ausgeschaltet ist. Wie weit voraus, stellst du unter Stimme & Persönlichkeit ein."),
    ]),
    HandbookChapter(id: "aufgaben", title: "Aufgaben", symbol: "checkmark.circle", sections: [
      HandbookSection(heading: "Aufgaben anlegen und ordnen", body: "Aufgaben haben Fälligkeit (Datum oder Uhrzeit), Priorität, Status, Kennzeichen (Tags), geschätzte Dauer, Kategorie und Ordner. Kategorien und Ordner richtest du unter Einstellungen → Aufgaben ein. Wiederkehrende Aufgaben legen beim Erledigen die nächste mit neuer Fälligkeit an."),
      HandbookSection(heading: "Erinnerungen", body: "Zur Fälligkeit meldet sich Lumi mit einer Karte: „Ich arbeite daran“ startet den Fokus, „Erledigt“ hakt ab (auch mit ⌘↩), „In 10 Min“ erinnert später noch einmal. Der Vorlauf der Hinweise steht in den Einstellungen."),
      HandbookSection(heading: "Lumi fragt von selbst nach", body: "Ist eine Aufgabe überfällig, fragt Lumi in deiner Arbeitszeit nach, die älteste zuerst und dieselbe nur einmal am Tag. Während Fokus oder Terminen bleibt er still. Schalter und Abstand (1 bis 12 Stunden) findest du unter Einstellungen → Tagesablauf → „Lumi fragt von selbst nach“; dort steht auch die Erinnerung an ungelesene Mails."),
      HandbookSection(heading: "Fokus", body: "Mit „Ich arbeite daran“ oder im Chat („Starte Fokus“) beginnt eine Fokuszeit. Ist sie um, fragt Lumi, ob die Aufgabe fertig ist oder du noch Zeit brauchst."),
    ]),
    HandbookChapter(id: "notizen", title: "Notizen", symbol: "note.text", sections: [
      HandbookSection(heading: "Schreiben", body: "Notizen sind Markdown-Text mit Format-Leiste. Mit ⌘⇧C fügst du eine Checkbox ein, mit ⌘S sicherst du. Checkboxen lassen sich auch in der Lese-Ansicht abhaken."),
      HandbookSection(heading: "Aufgabe zuordnen und Tags", body: "Eine Notiz kann zu einer Aufgabe gehören; die Aufgabe zeigt dann ihre Notizen. Kennzeichen (#Tag) verbinden Notizen und Aufgaben."),
      HandbookSection(heading: "Dokumente anhängen", body: "Im Bearbeiten-Modus hängt die Büroklammer eine oder mehrere Dateien an. Sie erscheinen als Zeile „📎 Name“, ein Klick öffnet die Datei. Lumi speichert nur einen Verweis, keine Kopie: Verschiebst oder löschst du die Datei, lässt sie sich nicht mehr öffnen."),
      HandbookSection(heading: "Obsidian", body: "Ist ein Obsidian-Ordner verbunden, legt „In Obsidian ablegen“ die Notiz dort ab, und Lumi kann Notizen daraus lesen und durchsuchen."),
    ]),
    HandbookChapter(id: "kalender", title: "Kalender", symbol: "calendar", sections: [
      HandbookSection(heading: "Quellen", body: "Lumi liest Termine aus Apple Kalender und weiteren Quellen, die du unter Einstellungen → Kalender & Konten verbindest. Neue Termine landen in der Quelle, die du als Ziel gewählt hast."),
      HandbookSection(heading: "Konflikte", body: "Beim Anlegen und Verschieben prüft Lumi im Programm, ob sich Termine überschneiden, und nennt Konflikte ausdrücklich. Du entscheidest dann, ob der Termin trotzdem gespeichert wird. Doppelt belegte Zeiten kann Lumi auch ansagen."),
      HandbookSection(heading: "Meeting-Begleiter", body: "Vor Terminen bereitet Lumi eine Agenda vor, danach kannst du Stichpunkte festhalten. Vorlauf und Schalter stehen unter Tagesablauf."),
      HandbookSection(heading: "Meeting zusammenfassen", body: "Nach dem Termin schaltet „Meeting zusammenfassen“ auf der Karte in den Chat. Lumi schlägt deine Aufgaben aus der Mitschrift vor, mit Zitat, Zeit und Datum; Aufgaben anderer stehen nur als Hinweis. Angelegt wird erst nach „Aufgaben anlegen“. Solange die Liste offen ist, kannst du frei tippen („Aufgabe 2 heißt eigentlich …“, „die dritte ist nicht meine“, „füge hinzu: Raum buchen“): Lumi ändert die Liste, Datum und Konflikte rechnet das Programm. Ohne Modell hilft „Ändern“ an der Zeile. „Später zusammenfassen“ lässt die Karte stehen; sie verschwindet erst, wenn Liste und Zusammenfassung erledigt sind. Offene Vorschläge überleben einen Neustart: Lumi merkt sich die Liste (samt deiner Haken) und stellt sie danach als „Später zusammenfassen“ wieder her, ohne etwas anzulegen; Karte und Erinnerung kommen mit. Erledigen, Verwerfen oder das Löschen des Meeting-Chats räumt den gemerkten Stand weg. Mehrere offene Meetings erinnern jedes für sich. Unter Tagesablauf stellst du ein, nach wie vielen Minuten Lumi an offene Meeting-Notizen erinnert (höchstens zweimal, 0 = nie), und legst den Entwurf der Zusammenfassung fest."),
    ]),
  ]
}
