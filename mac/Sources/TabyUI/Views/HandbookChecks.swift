// Prüfungen für das Handbuch: Aufbau, Suche, Abdeckung (jeder Reiter, jede Einstellungsseite, jedes Einstellungsfeld,
// jedes Chat-Werkzeug) und dass docs/HANDBUCH.txt (in der DMG) zur App passt.
import Foundation
import SwiftUI
import TabyCore

enum HandbookChecks {
  /// Zwei kleine Kapitel für Suche-Tests, unabhängig vom echten Inhalt.
  static let sample: [HandbookChapter] = [
    HandbookChapter(id: "a", title: "Notizen", symbol: "note.text", sections: [
      HandbookSection(id: "a-anhang", heading: "Dokumente anhängen", body: "Die Büroklammer hängt Dateien an die Notiz. Lumi speichert nur einen Verweis, keine Kopie der Datei."),
      HandbookSection(id: "a-text", heading: "Schreiben", body: "Mit einer Büroklammer im Text passiert nichts; die Notiz bleibt Markdown.", keywords: ["markdown"]),
    ]),
    HandbookChapter(id: "b", title: "Sprache", symbol: "mic", sections: [
      HandbookSection(id: "b-diktat", heading: "Diktat", body: "Das Mikrofon schreibt, was du sagst, ins Feld.", keywords: ["dictation", "voiceInputShortcut"], related: ["a-anhang"]),
    ]),
  ]

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Handbuch: Kapitel und Abschnitte haben eindeutige Kennungen, Titel, Symbol und Inhalt") {
        let chapters = HandbookContent.chapters
        try expect(chapters.count >= 10, "genug Kapitel")
        try expectEqual(Set(chapters.map(\.id)).count, chapters.count, "Kapitel-Kennungen eindeutig")
        let ids = chapters.flatMap(\.sections).map(\.id)
        let dupes = Dictionary(grouping: ids, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        try expect(dupes.isEmpty, "Abschnitts-Kennungen doppelt: \(dupes)")
        for c in chapters {
          try expect(!c.title.isEmpty && !c.symbol.isEmpty && !c.sections.isEmpty, c.id)
          for s in c.sections { try expect(!s.id.isEmpty && !s.heading.isEmpty && s.body.count > 20, "\(c.id): \(s.heading)") }
        }
      },
      CheckCase("Handbuch: „Siehe auch“ zeigt nur auf vorhandene Abschnitte, nie auf sich selbst") {
        let ids = Set(HandbookCoverage.sections.map(\.id))
        for s in HandbookCoverage.sections {
          for r in s.related {
            try expect(ids.contains(r), "\(s.id) → \(r) fehlt")
            try expect(r != s.id, "\(s.id) verweist auf sich")
          }
        }
      },
      CheckCase("Handbuch-Suche: alle Wörter nötig, ohne Akzente und Groß-/Kleinschreibung, Überschrift/Stichwort vor Text") {
        let s = sample
        try expect(HandbookContent.search("  ", in: s).isEmpty, "leer = keine Treffer")
        try expectEqual(HandbookContent.chapters(matching: " ", in: s).count, 2, "leer = alle Kapitel")
        // Akzente/Groß-klein: „BUROKLAMMER“ findet „Büroklammer“.
        try expectEqual(Set(HandbookContent.search("BUROKLAMMER", in: s).map(\.section.id)), ["a-anhang", "a-text"])
        // Mehrwort: beide Wörter nötig.
        try expectEqual(HandbookContent.search("büroklammer verweis", in: s).map(\.section.id), ["a-anhang"])
        try expect(HandbookContent.search("büroklammer qwertz", in: s).isEmpty, "ein fehlendes Wort = kein Treffer")
        // Gewichtung: Stichwort „markdown“ (3) vor Text.
        try expectEqual(HandbookContent.search("markdown", in: s).first?.section.id, "a-text")
        try expectEqual(HandbookContent.search("anhängen", in: s).first?.section.id, "a-anhang", "Überschrift")
        // Englisches Stichwort und exakter Einstellungsname.
        try expectEqual(HandbookContent.search("dictation", in: s).map(\.section.id), ["b-diktat"])
        try expectEqual(HandbookContent.search("voiceinputshortcut", in: s).map(\.section.id), ["b-diktat"])
        // Kapitel-Filter behält nur passende Abschnitte.
        let ch = HandbookContent.chapters(matching: "verweis", in: s)
        try expectEqual(ch.map(\.id), ["a"])
        try expectEqual(ch.first?.sections.count, 1)
      },
      CheckCase("Handbuch-Suche: Ausschnitt um den Treffer mit „…“, Vorschläge bei leerem Ergebnis") {
        let body = String(repeating: "Füllwort ", count: 30) + "Hier steht das Zielwort mitten im Text. " + String(repeating: "Rest ", count: 40)
        let snip = HandbookContent.snippet(body, terms: ["zielwort"])
        try expect(snip.hasPrefix("…") && snip.hasSuffix("…"), "Schnitte markiert: \(snip)")
        try expect(snip.contains("Zielwort"), "Treffer im Ausschnitt")
        try expect(snip.count <= 145, "kurz")
        try expectEqual(HandbookContent.snippet("Kurz.", terms: ["x"]), "Kurz.")
        try expectEqual(HandbookContent.suggestions(for: "Diktieren", in: sample), ["Diktat"])
        try expectEqual(HandbookContent.suggestions(for: "zzz", in: sample), ["Dokumente anhängen", "Diktat"], "sonst Einstiege")
        try expectEqual(HandbookContent.locate("b-diktat", in: sample)?.chapter.id, "b")
      },
      CheckCase("Handbuch-Abdeckung: jeder Reiter, jede Einstellungsseite, jedes Einstellungsfeld und jedes Chat-Werkzeug beschrieben") {
        let tools = try CoreServices.allChatToolNames()
        try expect(tools.count > 40 && tools.contains("hand_to_agent") && tools.contains("search_vault") && tools.contains("call_webhook"),
                   "Werkzeugliste vollständig (\(tools.count))")
        let gaps = HandbookCoverage.gaps(toolNames: tools)
        let missing = gaps.filter { !HandbookCoverage.pending.contains($0) }
        try expect(missing.isEmpty, "Im Handbuch fehlt (Abschnitt/Stichwort ergänzen oder begründet in HandbookCoverage.internalSettings): \(missing)")
        let done = HandbookCoverage.pending.subtracting(gaps).sorted()
        try expect(done.isEmpty, "Inzwischen beschrieben, aus HandbookCoverage.pending streichen: \(done)")
      },
      CheckCase("Handbuch-Abdeckung: Ausnahmen sind echte Felder mit Grund und nicht zugleich beschrieben") {
        let keys = Set(HandbookCoverage.settingsKeys)
        try expect(keys.contains("voiceEnabled") && keys.contains("connections.telegramEnabled") && keys.contains("agent.sandbox"),
                   "Mirror findet Felder samt Unterstrukturen")
        let keywords = Set(HandbookCoverage.sections.flatMap(\.keywords))
        for (k, why) in HandbookCoverage.internalSettings {
          try expect(keys.contains(k), "Ausnahme \(k) ist kein Feld (mehr)")
          try expect(!why.isEmpty, "Grund fehlt: \(k)")
          try expect(!keywords.contains(k), "\(k) ist beschrieben, also keine Ausnahme")
        }
      },
      CheckCase("Handbuch-Gliederung: jeder Abschnitt genau einmal erreichbar, keine Waise, keine Doppelten, Teilung verliert nichts") {
        let base = HandbookContent.baseChapters.flatMap(\.sections).map(\.id)
        let shown = HandbookContent.chapters.flatMap(\.sections).map(\.id)
        try expectEqual(shown.count, base.count, "Abschnitts-Summe bleibt (vorher \(base.count))")
        try expectEqual(Set(shown), Set(base), "dieselben Abschnitte")
        try expectEqual(Set(shown).count, shown.count, "kein Abschnitt doppelt")
        let grouped = HandbookContent.groups.flatMap(\.chapterIds)
        try expectEqual(Set(grouped).count, grouped.count, "kein Kapitel in zwei Gruppen")
        let pool = HandbookContent.splitChapters(HandbookContent.baseChapters).map(\.id)
        try expectEqual(Set(grouped), Set(pool), "jedes Kapitel liegt in genau einer Gruppe, keine Gruppe zeigt auf Fehlendes")
        try expectEqual(HandbookContent.chapters.count, pool.count, "alle Kapitel erreichbar")
        try expectEqual(HandbookContent.groups.count, 6, "sechs Gruppen")
        for g in HandbookContent.groups { try expect(!g.tagline.isEmpty && !g.symbol.isEmpty && !g.chapterIds.isEmpty, g.id) }
        // Reihenfolge im Kapitel bleibt die der Inhalte.
        for c in HandbookContent.baseChapters where c.id != "seiten" && c.id != "chat" {
          let now = HandbookContent.chapters.first { $0.id == c.id }?.sections.map(\.id)
          try expectEqual(now, c.sections.map(\.id), "Reihenfolge \(c.id)")
        }
      },
      CheckCase("Handbuch-Gliederung: 15 Einstellungsseiten und 6 Chat-Themen mit Untertitel, Seite beginnt mit ihrem Seiten-Abschnitt") {
        for p in SettingsPage.allCases {
          let c = HandbookContent.chapters.first { $0.id == "seite-\(p.rawValue)" }
          try expect(c != nil, "Kapitel für Seite \(p.rawValue)")
          try expectEqual(c?.sections.first?.id, HandbookCoverage.pageSection(p), "erster Abschnitt \(p.rawValue)")
          try expectEqual(c?.title, p.title)
          try expect(!(c?.subtitle ?? "").isEmpty, "Untertitel \(p.rawValue)")
        }
        let chat = HandbookContent.chapters.filter { $0.id.hasPrefix("chat-") && $0.id != "chat-werkzeuge" }
        try expectEqual(chat.map(\.sections.count), [5, 4, 3, 14, 5, 7], "Chat-Themen")
        try expect(chat.allSatisfy { !($0.subtitle ?? "").isEmpty }, "Untertitel Chat")
        try expectEqual(HandbookContent.chapters.first { $0.id == "einstellungen" }?.label, "Überblick")
      },
      CheckCase("Handbuch: Schritte, Häufige Fragen und „Probier es aus“ zeigen nur auf vorhandene Abschnitte und Sätze") {
        try expectEqual(HandbookContent.steps.count, 4)
        try expectEqual(HandbookContent.faq.count, 8)
        try expectEqual(Set(HandbookContent.faq.map(\.question)).count, 8, "Fragen eindeutig")
        try expectEqual(HandbookContent.faq.filter(\.suggested).count, 3)
        for id in HandbookContent.steps.map(\.sectionId) + HandbookContent.faq.map(\.sectionId) {
          try expect(HandbookContent.locate(id) != nil, "Ziel fehlt: \(id)")
        }
        for q in HandbookContent.faq { try expect(!(HandbookContent.locate(q.sectionId)?.section.body ?? "").isEmpty, q.question) }
        try expect(HandbookContent.locate(HandbookContent.troubleshootingChapterId) == nil, "Kennung ist ein Kapitel, kein Abschnitt")
        try expect(HandbookContent.chapters.contains { $0.id == HandbookContent.troubleshootingChapterId }, "Wenn etwas hakt")
        for t in HandbookContent.tries {
          let body = HandbookContent.locate(t.sectionId)?.section.body ?? ""
          try expect(body.contains("„\(t.sentence)“") || body.contains(t.sentence), "Satz nicht im Abschnitt \(t.sectionId)")
        }
        let first = HandbookContent.firstSentence("Fahr mit der Maus an die Notch: Lumi zeigt kurz, was ansteht. Ein Klick öffnet ihn.")
        try expectEqual(first, "Fahr mit der Maus an die Notch: Lumi zeigt kurz, was ansteht.")
        try expect(HandbookContent.firstSentence(String(repeating: "wort ", count: 60)).hasSuffix("…"), "langer Satz gekürzt")
      },
      CheckCase("Handbuch: Tastenkürzel-Seite stimmt mit den Abschnitten und den Einstellungsfeldern überein") {
        let keywords = Set(HandbookCoverage.sections.flatMap(\.keywords))
        let defaults = Dictionary(uniqueKeysWithValues: Mirror(reflecting: TabySettings.defaults).children.compactMap { c in
          (c.value as? String).flatMap { v in c.label.map { ($0, v) } }
        })
        for r in HandbookContent.shortcuts {
          let body = HandbookContent.locate(r.sectionId)?.section.body ?? ""
          try expect(body.contains(r.evidence), "„\(r.evidence)“ steht nicht im Abschnitt \(r.sectionId)")
          try expect(!r.keys.isEmpty, r.action)
          if let f = r.field {
            try expect(keywords.contains(f), "Feld \(f) ist im Handbuch nicht beschrieben")
            try expectEqual(defaults[f]?.replacingOccurrences(of: "Space", with: "Leertaste"), r.evidence, "Vorgabe von \(f)")
          }
        }
        // Jede im Handbuch genannte Control+Option-Kombination steht auch in der Tabelle.
        let known = Set(HandbookContent.shortcuts.map(\.evidence))
        for s in HandbookCoverage.sections {
          let re = try NSRegularExpression(pattern: "Control\\+Option\\+[A-Za-z]+")
          for m in re.matches(in: s.body, range: NSRange(s.body.startIndex..., in: s.body)) {
            let combo = (s.body as NSString).substring(with: m.range)
            try expect(known.contains(combo), "\(combo) (\(s.id)) fehlt auf der Tastenkürzel-Seite")
          }
        }
        // Jedes änderbare globale Kürzel der Einstellungen mit Vorgabe, das das Handbuch nennt, ist in der Tabelle.
        let fields = Set(HandbookContent.shortcuts.compactMap(\.field))
        for f in ["globalShortcut", "quickCaptureShortcut", "captureSelectionShortcut", "captureContextShortcut", "rambleHoldShortcut",
                  "voiceInputShortcut", "voiceChatShortcut", "explainShortcut", "circleShortcut", "interruptShortcut"] {
          try expect(fields.contains(f), "\(f) fehlt in der Tabelle")
        }
        try expectEqual(Set(HandbookContent.shortcuts.map(\.action)).count, HandbookContent.shortcuts.count, "Zeilen eindeutig")
      },
      CheckCase("Handbuch-Suche: jede Stichwort-Liste findet ihren Abschnitt, Treffer-Gruppen halten die Reihenfolge") {
        var checked = 0
        for s in HandbookCoverage.sections {
          for k in s.keywords {
            let found = HandbookContent.search(k).map(\.section.id)
            try expect(found.contains(s.id), "Stichwort „\(k)“ findet \(s.id) nicht")
            checked += 1
          }
        }
        try expect(checked > 300, "Stichwörter geprüft: \(checked)")
        let hits = HandbookContent.search("Stimme")
        let groups = HandbookContent.grouped(hits)
        try expectEqual(groups.flatMap(\.hits).count, hits.count, "nichts geht in der Gruppierung verloren")
        try expectEqual(Set(groups.map(\.chapterId)).count, groups.count, "ein Block je Kapitel")
        try expect(groups.count > 1, "mehrere Kapitel")
        try expectEqual(groups.first?.hits.first?.section.id, hits.first?.section.id, "bester Treffer zuerst")
      },
      CheckCase("Handbuch: docs/HANDBUCH.txt stimmt mit dem Handbuch der App überein (neu erzeugen: TabyChecks --write-handbook docs/HANDBUCH.txt)") {
        guard let file = try? String(contentsOfFile: "docs/HANDBUCH.txt", encoding: .utf8) else {
          print("  (Handbuch-Datei übersprungen: nicht im Arbeitsordner)")
          return
        }
        try expect(file == HandbookContent.text, "docs/HANDBUCH.txt ist veraltet")
      },
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    func spec(_ name: String, _ w: CGFloat, _ h: CGFloat, _ view: @autoclosure @escaping @MainActor () -> HandbookView) -> SnapshotSpec {
      SnapshotSpec(name, size: CGSize(width: w, height: h)) {
        AnyView(view().environment(\.tabySnapshot, true).background(Color(red: 0.05, green: 0.05, blue: 0.06)))
      }
    }
    return [
      spec("view-handbuch-1-start", 820, 640, HandbookView(lastRead: "chat-mehrere")),
      spec("view-handbuch-2-thema", 820, 640, HandbookView(initialPage: .chapter("chat-mehrere"))),
      spec("view-handbuch-2b-alle-aufgeklappt", 820, 1300, HandbookView(initialPage: .chapter("chat-mehrere"), expandAll: true)),
      spec("view-handbuch-3-probier-es-aus", 820, 560, HandbookView(initialPage: .chapter("chat-schreiben"))),
      spec("view-handbuch-4-suche", 820, 780, HandbookView(initialQuery: "Stimme")),
      spec("view-handbuch-5-leer", 820, 600, HandbookView(initialQuery: "bluetooth")),
      spec("view-handbuch-6-fragen", 820, 640, HandbookView(initialPage: .faq)),
      spec("view-handbuch-7-kuerzel", 820, 860, HandbookView(initialPage: .shortcuts)),
      spec("view-handbuch-8-einstellungsseite", 820, 700, HandbookView(initialPage: .chapter("seite-shortcuts"))),
      spec("view-handbuch-9a-schmal", 520, 640, HandbookView(initialPage: .chapter("chat-mehrere"), compact: true)),
      spec("view-handbuch-9b-schmal-themen", 520, 640, HandbookView(initialPage: .chapter("chat-mehrere"), compact: true, themesOpen: true)),
    ]
  }
}
