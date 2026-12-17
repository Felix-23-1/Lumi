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
    [
      SnapshotSpec("view-handbook", size: CGSize(width: 820, height: 600)) {
        AnyView(HandbookView().environment(\.tabySnapshot, true).background(Color(red: 0.05, green: 0.05, blue: 0.06)))
      },
      SnapshotSpec("view-handbook-search", size: CGSize(width: 820, height: 600)) {
        AnyView(HandbookView(initialQuery: "notch tastenkürzel").environment(\.tabySnapshot, true).background(Color(red: 0.05, green: 0.05, blue: 0.06)))
      },
      SnapshotSpec("view-handbook-empty", size: CGSize(width: 820, height: 300)) {
        AnyView(HandbookView(initialQuery: "Diktieren qwertz").environment(\.tabySnapshot, true).background(Color(red: 0.05, green: 0.05, blue: 0.06)))
      },
    ]
  }
}
