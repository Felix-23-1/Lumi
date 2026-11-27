// Prüfungen für das Handbuch: Aufbau, Suche und dass docs/HANDBUCH.txt (in der DMG) zur App passt.
import Foundation
import SwiftUI
import TabyCore

enum HandbookChecks {
  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Handbuch: Kapitel haben eindeutige Kennungen, Titel, Symbol und nur ausgefüllte Abschnitte") {
        let chapters = HandbookContent.chapters
        try expect(chapters.count >= 10, "genug Kapitel")
        try expectEqual(Set(chapters.map(\.id)).count, chapters.count, "Kennungen eindeutig")
        for c in chapters {
          try expect(!c.title.isEmpty && !c.symbol.isEmpty && !c.sections.isEmpty, c.id)
          for s in c.sections { try expect(!s.heading.isEmpty && s.body.count > 20, "\(c.id): \(s.heading)") }
        }
      },
      CheckCase("Handbuch: Suche findet Titel und Text, Groß-/Kleinschreibung egal, leer zeigt alles, Unsinn nichts") {
        try expectEqual(HandbookContent.search("  ").count, HandbookContent.chapters.count)
        try expect(HandbookContent.search("NETZLAUFWERK").contains { $0.id == "netzwerk" }, "Text")
        try expect(HandbookContent.search("Aufgaben").contains { $0.id == "aufgaben" }, "Titel")
        let hit = HandbookContent.search("Büroklammer")
        try expectEqual(hit.map(\.id), ["notizen"])
        try expectEqual(hit.first?.sections.count, 1, "nur der passende Abschnitt")
        try expectEqual(HandbookContent.search("qwertzuiop").count, 0)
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
    ]
  }
}
