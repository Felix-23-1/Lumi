// Gliederung des Handbuchs: sechs Gruppen, geteilte Riesen-Kapitel, „Erste Schritte“, „Häufige Fragen“ und die
// Tastenkürzel-Seite. Hier steht nur Ordnung und Verweise; die Texte bleiben in den HandbookContent+*.swift.
// Die Checks in HandbookChecks prüfen: jeder Abschnitt ist genau einmal erreichbar, jedes Ziel existiert,
// die Kürzel-Seite stimmt mit den Abschnitten und den Einstellungsfeldern überein.
import Foundation

public struct HandbookGroup: Equatable, Identifiable, Sendable {
  public let id: String
  public let title: String
  /// Zeile unter dem Namen auf der Startseite.
  public let tagline: String
  public let symbol: String
  public let chapterIds: [String]
}

/// Schritt der Startseite: springt zu einem vorhandenen Abschnitt.
struct HandbookStep: Equatable, Sendable {
  let title: String
  let sectionId: String
}

/// Eine Frage der Sammelseite; die graue Zeile ist der erste Satz des Zielabschnitts, nichts wird doppelt gepflegt.
struct HandbookFAQ: Equatable, Sendable {
  let question: String
  let sectionId: String
  /// Erscheint auch bei „nichts gefunden“.
  var suggested = false
}

/// Zeile der Tastenkürzel-Seite. `evidence` steht wörtlich im Abschnitt `sectionId`; `field` ist das Einstellungsfeld
/// einer änderbaren Kombination (nil = fest).
struct HandbookShortcut: Equatable, Sendable {
  let action: String
  let keys: [String]
  let evidence: String
  let sectionId: String
  var field: String?
}

/// Satz zum Ausprobieren: steht wörtlich im Text des Abschnitts.
struct HandbookTry: Equatable, Sendable {
  let sectionId: String
  let sentence: String
}

extension HandbookContent {
  static func id(_ heading: String) -> String { slug(heading) }

  public static let groups: [HandbookGroup] = [
    HandbookGroup(id: "einstieg", title: "Einstieg", tagline: "In vier Schritten loslegen", symbol: "sparkles",
                  chapterIds: ["start", "reiter", "updates"]),
    HandbookGroup(id: "alltag", title: "Alltag", tagline: "Heute, Aufgaben, Notizen, Kalender", symbol: "sun.max",
                  chapterIds: ["heute", "aufgaben", "notizen", "kalender", "drauflosreden", "schnellerfassung-kategorie"]),
    HandbookGroup(id: "chat", title: "Chat und Sprache", tagline: "Schreiben, sprechen, Chats ordnen", symbol: "bubble.left",
                  chapterIds: ["chat-schreiben", "chat-sprache", "chat-antworten", "chat-mehrere", "chat-erweiterungen", "chat-sichern", "chat-werkzeuge"]),
    HandbookGroup(id: "verbinden", title: "Verbinden", tagline: "Mail, Notion, Netzwerk, Agenten, Musik", symbol: "link",
                  chapterIds: ["mail", "notion", "netzwerk", "mehr"]),
    HandbookGroup(id: "einstellungen", title: "Einstellungen", tagline: "Jede Seite einzeln, alle Kürzel", symbol: "slider.horizontal.3",
                  chapterIds: ["einstellungen"] + SettingsPage.allCases.map { "seite-\($0.rawValue)" }),
    HandbookGroup(id: "hilfe", title: "Sicherheit und Hilfe", tagline: "Wo Daten bleiben, wenn etwas hakt", symbol: "lifepreserver",
                  chapterIds: ["datenschutz", "hilfe"]),
  ]

  static func group(ofChapter chapterId: String) -> HandbookGroup? {
    groups.first { $0.chapterIds.contains(chapterId) }
  }

  // MARK: Teilung der zwei Riesen-Kapitel

  /// „Chat und Sprache“ in vier Themen: (Kennung, Titel, Symbol, Untertitel, Überschriften in Reihenfolge).
  private static let chatTopics: [(id: String, title: String, symbol: String, subtitle: String, headings: [String])] = [
    ("chat-schreiben", "Schreiben und Diktat", "square.and.pencil",
     "Mit Lumi schreiben, Dateien ablegen, ins Eingabefeld sprechen.",
     ["Mit Lumi schreiben", "Befehle und Gedächtnis", "Befehlsliste beim /", "Dateien ablegen", "Diktat"]),
    ("chat-sprache", "Sprachgespräch", "waveform",
     "Mit Lumi reden, ohne zu tippen.",
     ["Sprachgespräch", "Echo-Schutz im Sprachgespräch", "Lumi unterbrechen", "Wie Lumi redet"]),
    ("chat-antworten", "Antworten im Chat", "text.alignleft",
     "Wie Lumis Antworten aussehen: gegliedert, mit Termin- und Aufgabenzeilen, kopierbar.",
     ["Antworten im Chat lesen", "Termine und Aufgaben als Zeilen", "Antwort kopieren und lange Listen"]),
    ("chat-mehrere", "Mehrere Chats", "bubble.left.and.bubble.right",
     "Jedes Thema bekommt seinen eigenen Chat – so findest, ordnest und löschst du sie.",
     ["Mehrere Chats", "Frühere Gespräche finden", "Die Chat-Leiste", "Der Chat im großen Fenster",
      "Datum, Uhrzeit und Werkzeugschritte im Verlauf", "Nach unten springen und Dateien anhängen", "Der leere Chat und die Kontextzeile", "Schreiben, während Lumi in einem anderen Chat antwortet",
      "Chat umbenennen, leeren und löschen", "In Chats suchen und ⌘K", "Meeting-Chat", "Hermes-Chat",
      "Hermes-Fehler: Nochmal senden und Verbindung prüfen", "Im Hermes-Chat: /lumi und zurück zum normalen Chat"]),
    ("chat-erweiterungen", "Erweiterungen", "puzzlepiece.extension",
     "Skills, Verbindungen und Mods an einem Ort: anlegen, installieren, prüfen.",
     ["Seite Erweiterungen", "Skills im Chat", "Skill anlegen", "Skill installieren", "Verbindungen in den Erweiterungen"]),
    ("chat-sichern", "Sichern und Löschen", "tray.and.arrow.down",
     "Chats aufbewahren, sichern und löschen.",
     ["Chat für immer löschen", "Wie lange Chats bleiben", "Chat in den Vault sichern", "Wenn die Datei schon existiert",
      "Dokumente aus dem Chat", "Wohin gesichert wird", "Alle Chats löschen"]),
  ]

  /// Teilt „Einstellungsseiten“ (ein Kapitel je Seite, Titel/Symbol/Untertitel von der Seite selbst) und „Chat und Sprache“.
  /// Reihenfolge und Wortlaut der Abschnitte bleiben; „Einstellungen“ heißt in der Leiste „Überblick“.
  static func splitChapters(_ base: [HandbookChapter]) -> [HandbookChapter] {
    var out: [HandbookChapter] = []
    for c in base {
      switch c.id {
      case "seiten":
        var current: (page: SettingsPage?, sections: [HandbookSection])?
        func flush() {
          guard let cur = current, let page = cur.page else { return }
          out.append(HandbookChapter(id: "seite-\(page.rawValue)", title: page.title, symbol: page.symbol,
                                     sections: cur.sections, subtitle: page.summary))
        }
        for s in c.sections {
          if s.id.hasPrefix("settings-") {
            flush()
            current = (SettingsPage(rawValue: String(s.id.dropFirst("settings-".count))), [s])
          } else {
            current?.sections.append(s)
          }
        }
        flush()
      case "chat":
        let byId = Dictionary(uniqueKeysWithValues: c.sections.map { ($0.id, $0) })
        for t in chatTopics {
          out.append(HandbookChapter(id: t.id, title: t.title, symbol: t.symbol,
                                     sections: t.headings.compactMap { byId[slug($0)] }, subtitle: t.subtitle))
        }
      case "einstellungen":
        var o = c
        o.navTitle = "Überblick"
        out.append(o)
      default:
        out.append(c)
      }
    }
    return out
  }

  // MARK: Startseite

  static let steps: [HandbookStep] = [
    HandbookStep(title: "Lumi öffnen und schließen", sectionId: id("Öffnen und schließen")),
    HandbookStep(title: "Die Reiter kennenlernen", sectionId: id("Reiter")),
    HandbookStep(title: "Eine Aufgabe im Chat anlegen", sectionId: id("Mit Lumi schreiben")),
    HandbookStep(title: "Einrichtung und Freigaben prüfen", sectionId: id("Einrichtung")),
  ]

  static let faq: [HandbookFAQ] = [
    HandbookFAQ(question: "Wie blende ich Lumi von überall ein?", sectionId: id("Öffnen und schließen"), suggested: true),
    HandbookFAQ(question: "Wie starte ich Lumi automatisch?", sectionId: id("Start bei Anmeldung")),
    HandbookFAQ(question: "Wo liegen meine Daten?", sectionId: id("Wo Daten bleiben"), suggested: true),
    HandbookFAQ(question: "Geht Lumi auch ohne Cloud-Modell?", sectionId: id("Nur lokal und Einwilligung")),
    HandbookFAQ(question: "Wie lange bleiben meine Chats?", sectionId: id("Wie lange Chats bleiben")),
    HandbookFAQ(question: "Warum spricht Lumi gerade nicht?", sectionId: id("Lumi spricht nicht"), suggested: true),
    HandbookFAQ(question: "Freigaben sind nach einem Update weg.", sectionId: id("Freigaben fehlen nach einem Update")),
    HandbookFAQ(question: "Wie ändere ich ein Tastenkürzel?", sectionId: "settings-shortcuts"),
  ]

  /// Sprung „Wenn etwas hakt“ auf der Startseite.
  static let troubleshootingChapterId = "hilfe"

  // MARK: Tastenkürzel

  private static let global = id("Globale Tastenkürzel")
  private static let ctrlOpt = ["⌃", "⌥"]

  static let shortcuts: [HandbookShortcut] = [
    HandbookShortcut(action: "Lumi ein- und ausblenden", keys: ctrlOpt + ["Leertaste"], evidence: "Control+Option+Leertaste", sectionId: global, field: "globalShortcut"),
    HandbookShortcut(action: "Schnellerfassung", keys: ctrlOpt + ["N"], evidence: "Control+Option+N", sectionId: global, field: "quickCaptureShortcut"),
    HandbookShortcut(action: "Markierten Text übernehmen", keys: ctrlOpt + ["C"], evidence: "Control+Option+C", sectionId: global, field: "captureSelectionShortcut"),
    HandbookShortcut(action: "„Merk dir das“ (Kontext der vordersten App)", keys: ctrlOpt + ["M"], evidence: "Control+Option+M", sectionId: global, field: "captureContextShortcut"),
    HandbookShortcut(action: "Drauflosreden (halten)", keys: ctrlOpt + ["D"], evidence: "Control+Option+D", sectionId: global, field: "rambleHoldShortcut"),
    HandbookShortcut(action: "Sprechen (halten)", keys: ctrlOpt + ["S"], evidence: "Control+Option+S", sectionId: global, field: "voiceInputShortcut"),
    HandbookShortcut(action: "Gespräch mit Lumi", keys: ctrlOpt + ["G"], evidence: "Control+Option+G", sectionId: global, field: "voiceChatShortcut"),
    HandbookShortcut(action: "Lumi unterbrechen (nur die Stimme)", keys: ctrlOpt + ["Esc"], evidence: "Control+Option+Escape", sectionId: global, field: "interruptShortcut"),
    HandbookShortcut(action: "Markierten Text erklären", keys: ctrlOpt + ["E"], evidence: "Control+Option+E", sectionId: global, field: "explainShortcut"),
    HandbookShortcut(action: "Einkreisen und fragen", keys: ctrlOpt + ["K"], evidence: "Control+Option+K", sectionId: global, field: "circleShortcut"),
    HandbookShortcut(action: "Recherche", keys: ctrlOpt + ["R"], evidence: "Control+Option+R", sectionId: id("Recherche-Agent")),
    HandbookShortcut(action: "Notch schließen", keys: ["Esc"], evidence: "Esc", sectionId: id("Öffnen und schließen")),
    HandbookShortcut(action: "Reiter wählen", keys: ["⌘", "1", "–", "⌘", "9"], evidence: "⌘1 bis ⌘9", sectionId: id("Tastenkürzel")),
    HandbookShortcut(action: "Bereich in Heute wechseln", keys: ["⌥", "←", "/", "→"], evidence: "⌥← und ⌥→ wechseln den Bereich", sectionId: id("Bereiche und Umschalter")),
    HandbookShortcut(action: "Bereich in Heute direkt wählen", keys: ["⌥", "1", "–", "⌥", "9"], evidence: "⌥1 bis ⌥9 wählen direkt", sectionId: id("Bereiche und Umschalter")),
    HandbookShortcut(action: "Aufgabe der Erinnerungskarte abhaken", keys: ["⌘", "↩"], evidence: "⌘↩", sectionId: id("Erinnerungen")),
    HandbookShortcut(action: "Einstellungen öffnen", keys: ["⌘", ","], evidence: "(⌘,)", sectionId: id("Öffnen")),
    HandbookShortcut(action: "Notiz sichern", keys: ["⌘", "S"], evidence: "⌘S", sectionId: id("Schreiben")),
    HandbookShortcut(action: "Checkbox einfügen", keys: ["⌘", "⇧", "C"], evidence: "⌘⇧C", sectionId: id("Schreiben")),
  ]

  // MARK: Probier es aus

  /// Nur Sätze, die schon im Abschnitt stehen (Check: wörtlich im Text).
  static let tries: [HandbookTry] = [
    HandbookTry(sectionId: id("Mit Lumi schreiben"), sentence: "Erinnere mich morgen um 8 an den Wochenplan."),
    HandbookTry(sectionId: id("Fokus"), sentence: "Starte Fokus"),
  ]

  static func tryIt(for sectionId: String) -> String? { tries.first { $0.sectionId == sectionId }?.sentence }

  // MARK: Suche, gruppiert

  /// Treffer nach Kapitel; Reihenfolge = beste Treffer zuerst (die Treffer kommen schon so sortiert).
  static func grouped(_ hits: [HandbookHit]) -> [(chapterId: String, title: String, hits: [HandbookHit])] {
    var order: [String] = []
    var by: [String: [HandbookHit]] = [:]
    for h in hits {
      if by[h.chapterId] == nil { order.append(h.chapterId) }
      by[h.chapterId, default: []].append(h)
    }
    return order.map { id in (id, by[id]![0].chapterTitle, by[id]!) }
  }

  /// Erster Satz eines Textes (für die graue Zeile der Häufigen Fragen), gekürzt auf ein Zeilenpaar.
  static func firstSentence(_ body: String, limit: Int = 120) -> String {
    var end = body.endIndex
    for mark in [". ", "! ", "? "] {
      if let r = body.range(of: mark), r.lowerBound < end { end = body.index(after: r.lowerBound) }
    }
    let s = String(body[..<end])
    guard s.count > limit else { return s }
    let cut = s.prefix(limit)
    return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + " …"
  }
}
