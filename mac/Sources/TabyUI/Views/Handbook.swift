// Handbuch: Kapitel zum Nachlesen, erreichbar über das Menü des Lumi-Symbols in der Menüleiste („Handbuch…“).
// Der Inhalt steht hier einmal; docs/HANDBUCH.txt (liegt in der DMG als „Handbuch.txt“) wird daraus erzeugt
// (`TabyChecks --write-handbook docs/HANDBUCH.txt`), ein Check hält beides gleich.
import SwiftUI

public struct HandbookSection: Equatable, Sendable {
  public let heading: String
  public let body: String
}

public struct HandbookChapter: Equatable, Identifiable, Sendable {
  public let id: String
  public let title: String
  public let symbol: String
  public let sections: [HandbookSection]
}

public enum HandbookContent {
  public static let chapters: [HandbookChapter] = [
    HandbookChapter(id: "start", title: "Erste Schritte", symbol: "sparkles", sections: [
      HandbookSection(heading: "Was Lumi ist", body: "Lumi ist dein Assistent in der Notch deines Macs. Er verwaltet Aufgaben, Notizen, Termine, Mail und Nachrichten, hört dir zu und antwortet. Wichtiges wie die Konflikt-Prüfung bei Terminen, Erinnerungen, Tagesstart und Planung macht Lumi selbst im Programm; das Modell formuliert nur und bedient die Werkzeuge."),
      HandbookSection(heading: "Öffnen und schließen", body: "Fahr mit der Maus an die Notch: Lumi zeigt kurz, was ansteht. Ein Klick öffnet ihn, Esc schließt ihn wieder. Mit Control+Option+Leertaste blendest du Lumi von überall ein und aus."),
      HandbookSection(heading: "Reiter", body: "Oben stehen die Reiter, zum Beispiel Heute, Chat, Aufgaben, Notizen, Kalender, Mail und Netzwerk. Mit ⌘1 bis ⌘9 wählst du die sichtbaren Reiter. Was nicht mehr in die Leiste passt oder ausgeblendet ist, liegt im Menü „…“; dort ordnest du die Reiter auch neu an („Reiter anordnen …“). Mail, Nachrichten und Notion erscheinen erst, wenn du sie in den Einstellungen einschaltest."),
      HandbookSection(heading: "Das Dock links", body: "Links steht das Dock mit Lumi, dem Titel des Reiters und den Knöpfen. Die Lupe sucht in Aufgaben, Notizen, Terminen, Mails, Chats und Dateien. Der Pin öffnet den Reiter in einem eigenen Fenster, das oben bleibt. „Fenster“ und „Vergrößern“ geben dem Reiter mehr Platz. Unten im Dock erscheinen kleine Agenten, wenn einer auf dich wartet oder arbeitet."),
      HandbookSection(heading: "Zwei Reiter nebeneinander", body: "Der Griff mit dem Plus am rechten Rand der Fläche (und der Knopf mit den zwei Rechtecken im Dock) zeigt einen zweiten Reiter rechts neben dem ersten, zum Beispiel Chat und Aufgaben. Sind beide Flächen da, sitzt der Griff an der Naht dazwischen. Die Insel wird dafür breiter und die Reiterleiste bleibt mittig. Im Menü des Knopfs wählst du den zweiten Reiter oder hebst die Teilung auf. Wählst du in der Leiste den Reiter, der rechts steht, tauschen beide die Plätze. Von selbst teilen Notizen, Mail und Kalender und zeigen die Aufgaben daneben; unter Einstellungen → Notch → „Geteilte Ansicht“ schaltest du das aus oder wählst für jeden Reiter einen anderen zweiten."),
      HandbookSection(heading: "Das Symbol in der Menüleiste", body: "Das Lumi-Symbol oben am Bildschirmrand hat ein Menü: Lumi öffnen, Einstellungen, Nach Updates suchen, Einrichtung, So geht’s, Handbuch und Beenden. Ist ein Update da, steht es ganz oben."),
    ]),
    HandbookChapter(id: "heute", title: "Heute", symbol: "house.fill", sections: [
      HandbookSection(heading: "Überblick", body: "Der Reiter Heute zeigt Begrüßung, Briefing, Termine und Aufgaben des Tages, laufende Timer und die Musik, die gerade spielt. Das Briefing kommt aus deinem Kalender und deinen Aufgaben und funktioniert auch ohne Modell und ohne Netz."),
      HandbookSection(heading: "Tagesplan", body: "Lumi legt deine Aufgaben in die freien Lücken zwischen den Terminen, in Blöcken der Länge, die du eingestellt hast (Einstellungen → Tagesablauf). Du wählst die Aufgaben und Uhrzeiten und kannst Blöcke festsetzen. Ändern sich Termine, plant Lumi um."),
      HandbookSection(heading: "Vorlesen", body: "Der Vorlesen-Knopf liest die Termine der nächsten Zeit und die offenen Aufgaben vor, auch wenn „Lumi spricht“ ausgeschaltet ist. Wie weit voraus, stellst du unter Stimme & Persönlichkeit ein."),
    ]),
    HandbookChapter(id: "chat", title: "Chat und Sprache", symbol: "bubble.left.fill", sections: [
      HandbookSection(heading: "Mit Lumi schreiben", body: "Schreib im Chat, was du brauchst: „Erinnere mich morgen um 8 an den Wochenplan.“ Lumi führt Aktionen mit Werkzeugen aus und bestätigt knapp. Das Eingabefeld wächst mit dem Text bis zu sechs Zeilen. Oben im Chat wählst du das Modell."),
      HandbookSection(heading: "Befehle und Gedächtnis", body: "Ein „/“ am Anfang zeigt die Befehle (Skills). „/recherche“ öffnet den Recherche-Agenten. „Merk dir …“ speichert etwas für später; Lumi fragt vorher kurz nach. Gemerkte Dinge siehst und löschst du unter Stimme & Persönlichkeit."),
      HandbookSection(heading: "Dateien ablegen", body: "Zieh eine Datei auf die Notch. Lumi öffnet den Chat und schaut sie sich an."),
      HandbookSection(heading: "Diktat", body: "Das Mikrofon neben dem Eingabefeld schreibt, was du sagst, ins Feld. Abgeschickt wird erst mit Senden."),
      HandbookSection(heading: "Sprachgespräch", body: "Der Knopf mit den Schallwellen neben dem Mikrofon startet ein Gespräch: Lumi hört zu, schickt nach etwa anderthalb Sekunden Pause ab, antwortet laut und hört dann wieder zu. „Stopp“, „Ende“, „Tschüss“, „Danke, das war’s“ oder „Gespräch beenden“ beendet es. Wie Lumi dabei redet, legst du unter Einstellungen → Stimme & Persönlichkeit im Feld „Gesprächsstil im Sprachgespräch“ fest. Der Standard: kurze gesprochene Sätze, bei Unklarheit eine Rückfrage."),
      HandbookSection(heading: "Wie Lumi redet", body: "Unter Stimme & Persönlichkeit wählst du die Persönlichkeit (Direkt, Ruhig, Coach, Locker) und schreibst eigene Anweisungen für den Chat, zum Beispiel „Antworte kurz. Ich arbeite von 9 bis 17 Uhr.“"),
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
    ]),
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
    HandbookChapter(id: "netzwerk", title: "Netzwerk und Laufwerke", symbol: "network", sections: [
      HandbookSection(heading: "Laufwerke", body: "Im Reiter Netzwerk zeigt der Bereich Laufwerke die verbundenen Netzlaufwerke. Verbinden kannst du sie unter Einstellungen → Verbindungen → „+ Netzlaufwerk“ (Adresse wie smb://nas.local/Dokumente, Benutzer, Passwort nur im Schlüsselbund, auf Wunsch beim Start automatisch) oder im Finder mit ⌘K. Du kannst Ordner öffnen, zurückgehen, Dateien öffnen und mit dem Stern Ordner als Schnellzugriff merken."),
      HandbookSection(heading: "Suchen", body: "Das Suchfeld sucht nach Dateinamen im ganzen Laufwerk, höchstens 30 Treffer und 10 Sekunden. Den Inhalt durchsucht Lumi nicht, weil macOS Netzlaufwerke nicht indiziert."),
      HandbookSection(heading: "Alles lokal", body: "Lumi liest Laufwerke nur auf deinem Mac und nur innerhalb verbundener Netzlaufwerke. Nichts geht an ein Modell. „Zusammenfassen“ gibt es für Textdateien, Markdown, RTF, PDF und Word nur mit Apple Intelligence als aktivem Modell."),
      HandbookSection(heading: "Werkzeuge", body: "Der Bereich Werkzeuge hat Ping, Port-Prüfung, DNS, Geschwindigkeit und den Wächter für neue Geräte. Einschalten unter Einstellungen → Netzwerk."),
    ]),
    HandbookChapter(id: "mehr", title: "Weitere Funktionen", symbol: "puzzlepiece.extension", sections: [
      HandbookSection(heading: "Musik", body: "Der Reiter Musik zeigt, was läuft, mit Liedtext und Effekt. Spotify verbindest du unter Einstellungen → Musik."),
      HandbookSection(heading: "Mods", body: "Mods erweitern Lumi um eigene Kurzbefehle und Automationen. Jeder Mod, den das Modell aufruft, braucht deine Bestätigung."),
      HandbookSection(heading: "Agenten", body: "Der Reiter Agenten zeigt Freigabe-Anfragen von Claude Code. Lumi nimmt sie über einen Hook entgegen; du erlaubst oder lehnst ab."),
      HandbookSection(heading: "Agent starten (Harness)", body: "Agenten arbeiten nur im Ordner „Lumi Agenten“ in deinem Benutzerordner; Lumi legt ihn beim ersten Start an. Im Reiter Agenten wählst du ein Projekt darin (oder legst mit „Projektordner anlegen“ eins an), schreibst den Auftrag und startest einen Lauf von Claude Code (dafür muss der Befehl „claude“ auf deinem Mac installiert sein). Lumi zeigt den Lauf als Karte mit Figur, den letzten Schritten und am Ende dem Ergebnis; „Stopp“ beendet ihn. Freigaben für Aktionen fragt Claude Code wie gewohnt im Agenten-Reiter bei dir ab, sobald die Verbindung eingerichtet ist („Einrichten“); Lumi schaltet diese Rückfragen nie ab. Es laufen höchstens zwei Agenten gleichzeitig, ein Lauf endet nach 30 Minuten. Ordner außerhalb von „Lumi Agenten“ lehnt Lumi ab, auch über Verknüpfungen. Auftrag und Ordner gehen nur an dein Claude Code, nicht an ein Modell von Lumi."),
      HandbookSection(heading: "Die Agenten im Überblick", body: "Jeder Agent hat eine eigene Form und Farbe: Recherche (lange Pille, violett), Code (Quadrat mit abgeschnittener Ecke, bernstein), Mail (Haus, türkis), Aufgaben (Kreis, grün) und ein allgemeiner Agent. Der Zustand steckt in den Augen: ruhig, arbeitet, wartet, fertig, Fehler. Wartet ein Agent auf dich, erscheint er unten im Dock; ein Klick öffnet seinen Reiter."),
      HandbookSection(heading: "MCP für andere KI-Programme", body: "Das Programm lumi-mcp macht Lumis Werkzeuge für Claude Code und Hermes nutzbar. Der Pfad und fertige Zeilen zum Kopieren stehen unter Einstellungen → Export & Schnittstellen, zum Beispiel: claude mcp add lumi -- \"/Applications/Lumi.app/Contents/MacOS/lumi-mcp\". Lumi muss dafür laufen."),
      HandbookSection(heading: "Recherche-Agent", body: "Control+Option+R oder „/recherche“ im Chat: Lumi zerlegt eine vage Frage, fragt kurz nach, recherchiert im Netz und legt eine Notiz an (machbar ja/nein/teilweise, Optionen mit Aufwand, Risiken, offene Fragen, Quellen). Mit Kostenbudget, Rundenlimit und Warnung vor Personendaten."),
    ]),
    HandbookChapter(id: "datenschutz", title: "Datenschutz", symbol: "hand.raised", sections: [
      HandbookSection(heading: "Wo Daten bleiben", body: "Aufgaben, Notizen und Verlauf liegen auf deinem Mac. Schlüssel und Zugangscodes liegen nur im Schlüsselbund, nie in Dateien oder Protokollen."),
      HandbookSection(heading: "Apple Intelligence", body: "Mit Apple Intelligence als Modell läuft alles auf deinem Mac. Dateisuche, Zusammenfassungen von Dateien und Laufwerken und Mail-Antworten (bei „Nur lokal verarbeiten“) gibt es nur so."),
      HandbookSection(heading: "Cloud-Modelle", body: "Wählst du einen Anbieter über OpenRouter, fragt Lumi beim ersten Chat einmal um Erlaubnis. Mails, Dateinamen und Pfade gehen dann nicht an die Cloud, wenn du das nicht ausdrücklich zulässt. Kontakte sehen Cloud-Modelle nur als Namen und Firmen."),
      HandbookSection(heading: "Protokoll", body: "Unter Einstellungen → Datenschutz siehst du, was Lumi speichert und was im Protokoll steht."),
    ]),
    HandbookChapter(id: "einstellungen", title: "Einstellungen", symbol: "gearshape", sections: [
      HandbookSection(heading: "Öffnen", body: "Menü des Lumi-Symbols → „Einstellungen…“ (⌘,) oder der Reiter Einstellungen in der Notch."),
      HandbookSection(heading: "Die Seiten", body: "Allgemein: Darstellung (Thema, Innenfläche als Karte), Start, Chatverlauf, Reiter, Sicherungen. Notch: was die geschlossene Notch zeigt. KI-Modell: Modell, Schlüssel, Kosten. Kalender & Konten: Kalender, Erinnerungen, Notion, Mail. Aufgaben: Kategorien und Ordner. Tagesablauf: Planung, Abend, Fokus, „Nicht stören“, Rückfragen von Lumi. Stimme & Persönlichkeit: Stimme, Persönlichkeit, Gesprächsstil, Gedächtnis. Datenschutz. Verbindungen: alle Dienste auf einen Blick. Musik. Netzwerk. Export & Schnittstellen: Markdown-Export, MCP. Aufträge: geplante Aufgaben von Lumi. Tastenkürzel. Updates."),
      HandbookSection(heading: "Tastenkürzel", body: "Control+Option+Leertaste: Lumi ein- und ausblenden. Control+Option+N: Schnellerfassung (Gedanke wird Aufgabe, Notiz oder Termin). Control+Option+R: Recherche. Esc: Notch schließen. ⌘1 bis ⌘9: Reiter wählen. ⌘↩: Aufgabe der Erinnerungskarte abhaken. Unter Tastenkürzel änderst du die globalen Kombinationen."),
    ]),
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
      HandbookSection(heading: "Lumi spricht nicht", body: "Prüfe „Lumi spricht“ und die Stimme unter Stimme & Persönlichkeit. Im Fokus und in Terminen schweigt Lumi absichtlich, nur ausdrücklich gewünschtes Vorlesen und das Sprachgespräch sprechen immer."),
      HandbookSection(heading: "Ein Dienst macht Probleme", body: "Einstellungen → Verbindungen zeigt alle Dienste mit Status. Unter Einstellungen → Allgemein gibt die Karte „Diagnose“ Protokoll, Version und Einstellungen ohne Geheimnisse aus (nie Schlüssel oder Nachrichtentexte), zum Beispiel für eine Fehlermeldung."),
    ]),
  ]

  /// Kapitel, in denen die Suche vorkommt (Titel, Überschriften und Text, Groß-/Kleinschreibung egal); leer = alle.
  public static func search(_ query: String, in all: [HandbookChapter] = chapters) -> [HandbookChapter] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return all }
    return all.compactMap { chapter in
      if chapter.title.localizedCaseInsensitiveContains(q) { return chapter }
      let hits = chapter.sections.filter {
        $0.heading.localizedCaseInsensitiveContains(q) || $0.body.localizedCaseInsensitiveContains(q)
      }
      return hits.isEmpty ? nil : HandbookChapter(id: chapter.id, title: chapter.title, symbol: chapter.symbol, sections: hits)
    }
  }

  /// Das ganze Handbuch als Text (für docs/HANDBUCH.txt und die DMG).
  public static var text: String {
    var out = "Lumi – Handbuch\n===============\n"
    for chapter in chapters {
      out += "\n\n\(chapter.title)\n" + String(repeating: "-", count: chapter.title.count) + "\n"
      for s in chapter.sections { out += "\n\(s.heading)\n\(s.body)\n" }
    }
    return out
  }
}

public struct HandbookView: View {
  @State private var query = ""
  @State private var selected = HandbookContent.chapters[0].id
  @Environment(\.tabySnapshot) private var snapshot

  public init() {}

  private var shown: [HandbookChapter] { HandbookContent.search(query) }
  private var current: HandbookChapter? { shown.first { $0.id == selected } ?? shown.first }

  /// Snapshots: ImageRenderer zeichnet ScrollView nicht, also dort der Inhalt direkt.
  @ViewBuilder private func scrolling<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    if snapshot { content() } else { ScrollView { content() } }
  }

  public var body: some View {
    HStack(alignment: .top, spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        RuhigField(placeholder: "Im Handbuch suchen…", text: $query, icon: "magnifyingglass", showsReturn: false) { EmptyView() }
        scrolling {
          VStack(alignment: .leading, spacing: 2) {
            ForEach(shown) { c in
              SidebarRow(title: c.title, symbol: c.symbol, selected: current?.id == c.id) { selected = c.id }
            }
            if shown.isEmpty {
              Text("Nichts gefunden.").font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(8)
            }
          }
        }
      }
      .frame(width: 210)
      .padding(14)
      Rectangle().fill(Theme.hairline).frame(width: 1)
      scrolling {
        VStack(alignment: .leading, spacing: 14) {
          if let c = current {
            Text(c.title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)
            ForEach(c.sections, id: \.heading) { s in
              VStack(alignment: .leading, spacing: 4) {
                Text(s.heading).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                Text(s.body).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineSpacing(3)
                  .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
              }
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(22)
      }
    }
  }
}
