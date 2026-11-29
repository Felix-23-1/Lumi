// Rückgängig-Hinweis: erscheint nach einer Änderung, verschwindet von selbst, „Rückgängig“ blendet ihn sofort aus.
import SwiftUI
import TabyCore

enum UndoBannerChecks {
  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Palette ⌘K: alle Wörter müssen vorkommen, beginnt +3, enthält +2") {
        try expectEqual(PaletteLogic.score(title: "Angebot schreiben", query: "angebot"), 3)
        try expectEqual(PaletteLogic.score(title: "Neues Angebot", query: "angebot"), 2)
        try expectEqual(PaletteLogic.score(title: "Angebot schreiben", query: "angebot kunde"), nil, "ein Wort fehlt")
        try expectEqual(PaletteLogic.score(title: "Kunde Angebot", query: "angebot kunde"), 2)
      },
      CheckCase("Palette ⌘K: leer = Vorschläge und Seiten; mit Text höchstens 8 Treffer und zuletzt „Lumi fragen“") {
        let empty = PaletteLogic.items(query: "", hits: [], files: [])
        try expectEqual(Array(Set(empty.map(\.group))).sorted(), ["Seiten", "Vorschläge"])
        try expect(!empty.contains { $0.id == "ask" }, "leer ohne Lumi-fragen-Zeile")
        let hits = (0..<12).map { SearchHit(id: "t\($0)", kind: .task, title: "Angebot \($0)") }
        let files = [FileHit(path: "/a/Angebot.pdf", name: "Angebot.pdf", modifiedAt: "2026-10-14T16:20", kind: "PDF")]
        let items = PaletteLogic.items(query: "Angebot", hits: hits, files: files)
        try expectEqual(items.count, PaletteLogic.maxHits + 1)
        try expectEqual(items.last?.title, "Lumi fragen: Angebot")
        let none = PaletteLogic.items(query: "qqqq", hits: [], files: [])
        try expectEqual(none.count, 1, "ohne Treffer nur die Lumi-fragen-Zeile")
      },
      CheckCase("Palette ⌘K: Mail- und Chat-Treffer landen in eigenen Gruppen ohne Präfix") {
        let mail = PaletteLogic.classify(SearchHit(id: "m", kind: .note, title: "Mail: Rechnung"))
        try expectEqual(mail.group, "Mails"); try expectEqual(mail.title, "Rechnung")
        let chat = PaletteLogic.classify(SearchHit(id: "c", kind: .note, title: "Chat: Anna"))
        try expectEqual(chat.group, "Nachrichten")
      },
      CheckCase("Apple-Kalender wählen: Umschalten, „alle“ = leer, Rückkehr zu allen") {
        let all = ["a", "b", "c"]
        try expectEqual(AppleCalendarChoice.toggled("b", current: [], all: all), ["a", "c"])
        try expectEqual(AppleCalendarChoice.toggled("a", current: ["a", "c"], all: all), ["c"])
        try expectEqual(AppleCalendarChoice.toggled("b", current: ["a", "c"], all: all), [])
        try expectEqual(AppleCalendarChoice.toggled("c", current: ["c"], all: all), [])
      },
      CheckCase("Rückgängig-Hinweis: kommt mit der Änderung und verschwindet nach der Anzeigedauer von selbst") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake)
        model.undoBannerDuration = 0.05
        await model.refresh()
        try expect(model.undoBannerLabel == nil, "ohne Änderung kein Hinweis")
        fake.current.undoLabel = "Aufgabe gelöscht"
        fake.current.undoLabels = ["Aufgabe gelöscht"]
        await model.refresh()
        try expectEqual(model.undoBannerLabel, "Aufgabe gelöscht")
        for _ in 0..<100 where model.undoBannerLabel != nil { try await Task.sleep(nanoseconds: 20_000_000) }
        try expect(model.undoBannerLabel == nil, "Hinweis ist nach der Anzeigedauer weg")
        try expectEqual(model.state?.undoLabel, "Aufgabe gelöscht", "der Schritt bleibt rückgängig-bar")
      },
      CheckCase("Rückgängig-Hinweis: zweite Änderung zeigt ihn neu, „Rückgängig“ blendet ihn sofort aus") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake)
        model.undoBannerDuration = 30
        fake.current.undoLabel = "Aufgabe gelöscht"
        fake.current.undoLabels = ["Aufgabe gelöscht"]
        await model.refresh()
        try expectEqual(model.undoBannerLabel, "Aufgabe gelöscht")
        fake.current.undoLabel = "Notiz gelöscht"
        fake.current.undoLabels = ["Notiz gelöscht", "Aufgabe gelöscht"]
        await model.refresh()
        try expectEqual(model.undoBannerLabel, "Notiz gelöscht", "neuer Schritt ersetzt den Hinweis")
        fake.current.undoLabel = "Aufgabe gelöscht"
        fake.current.undoLabels = ["Aufgabe gelöscht"]
        await model.refresh()
        try expect(model.undoBannerLabel == nil, "nach „Rückgängig“ (Stapel wird kleiner) kein Hinweis")
      },
    ]
  }
}
