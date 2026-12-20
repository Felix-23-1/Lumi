// Prüfungen und Snapshots für „Obsidian in den Notizen“ und das Lumi-Gedächtnis: Gruppierung, „Wann nutzen“,
// Lesetext, Ordnerwahl im Vault (auch Verknüpfung nach außen) und die Ansichten (verbunden, nicht verbunden, Gedächtnis).
import Foundation
import SwiftUI
import TabyCore

enum VaultMemoryChecks {
  static func e(_ path: String, _ title: String, _ snippet: String = "", _ at: String? = "2026-10-11T08:00") -> VaultEntry {
    VaultEntry(path: path, title: title, snippet: snippet, modifiedAt: at)
  }

  static let memoryEntries: [VaultEntry] = [
    e("Lumi/Erinnerungen/Arbeitszeit.md", "Arbeitet ab 8:30", "Keine Termine vor 9:00 vorschlagen", "2026-10-11T07:50"),
    e("Lumi/Erinnerungen/Partnerin.md", "Partnerin: Mara", "Geburtstag 14. März", "2026-10-10T20:00"),
    e("Lumi/Erinnerungen/Antworten.md", "Bevorzugt kurze Antworten", "Erst Ergebnis, dann Details", "2026-10-03T09:00"),
    e("Lumi/Erinnerungen/Kaffee.md", "Trinkt Hafermilch", "Im Kaffee", "2026-10-02T09:00"),
    e("Lumi/Skills/Wochenrückblick schreiben.md", "Wochenrückblick schreiben", "Wann nutzen: freitags oder auf Wunsch", "2026-10-09T17:00"),
    e("Lumi/Skills/Reise vorbereiten.md", "Reise vorbereiten", "**Wann nutzen:** neue Reise im Kalender", "2026-10-04T10:00"),
    e("Lumi/Skills/Rechnung ablegen.md", "Rechnung ablegen", "Wann nutzen: PDF-Rechnung im Chat", "2026-10-01T10:00"),
    e("Lumi/Gespräche/2026-10-11.md", "11. Oktober", "Atlas-Zeitplan, Zahnarzt verschoben", "2026-10-11T08:30"),
    e("Lumi/Gespräche/2026-10-10.md", "10. Oktober", "Lissabon geplant, Steuerbelege gesammelt", "2026-10-10T21:00"),
  ]

  static let noteEntries: [VaultEntry] = [
    e("Projekte/Atlas/Projekt Atlas – Kickoff.md", "Projekt Atlas – Kickoff", "Ziele, Team, erste Meilensteine", "2026-10-11T09:40"),
    e("Lesenotizen/Deep Work.md", "Lesenotizen: Deep Work", "Fokus-Blöcke, Rituale, Shutdown", "2026-10-10T18:00"),
    e("Reise Lissabon.md", "Reise Lissabon", "Unterkunft, Tram 28, Pastéis", "2026-10-05T12:00"),
    e("Ideen Lumi.md", "Ideen Lumi", "Gedächtnis wie Hermes, Notch-Status", "2026-09-12T12:00"),
    e("Wochenrückblick 49.md", "Wochenrückblick 49", "Was lief gut, was nicht", "2026-09-08T12:00"),
  ]

  static let sampleText = """
  ---
  tags: [projekt]
  ---

  Ziel: erste Version bis Ende Januar, intern testen im Februar.

  Team: Mara (Design), Jonas (Backend), ich. Wöchentlicher Check-in am Montag.

  Offen: Zugänge für die Testgeräte, Budget für die Beta.
  """

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Gedächtnis: Einträge nach Ordner gruppiert, feste Reihenfolge, fremde Dateien fallen weg") {
        let stray = e("Lumi/Notizen/Idee.md", "Idee")
        let g = VaultMemoryLogic.group(memoryEntries + [stray])
        try expectEqual(g.map(\.section), [.memories, .skills, .conversations])
        try expectEqual(g.map { $0.entries.count }, [4, 3, 2])
        try expect(!g.flatMap(\.entries).contains(stray))
        // Pfad auch ohne vorangestellten Lumi-Ordner (relativ zum Lumi-Ordner)
        try expectEqual(VaultMemoryLogic.section(of: e("Skills/X.md", "X")), .skills)
        try expectEqual(VaultMemoryLogic.section(of: e("Lumi/Skills.md", "Skills")), nil)
      },
      CheckCase("Gedächtnis: „Wann nutzen“ aus der ersten Zeile, auch fett; sonst nil") {
        try expectEqual(VaultMemoryLogic.whenToUse("Wann nutzen: freitags oder auf Wunsch"), "freitags oder auf Wunsch")
        try expectEqual(VaultMemoryLogic.whenToUse("**Wann nutzen:** neue Reise im Kalender"), "neue Reise im Kalender")
        try expectEqual(VaultMemoryLogic.whenToUse("wann nutzen – bei Rechnungen"), "bei Rechnungen")
        try expectEqual(VaultMemoryLogic.whenToUse("Schritte: erst lesen"), nil)
        try expectEqual(VaultMemoryLogic.whenToUse("Wann nutzen:"), nil)
        let skill = memoryEntries[4]
        try expectEqual(VaultMemoryLogic.detail(skill, in: .skills), "Wann nutzen: freitags oder auf Wunsch")
        try expectEqual(VaultMemoryLogic.detail(memoryEntries[0], in: .memories), "Keine Termine vor 9:00 vorschlagen")
      },
      CheckCase("Gedächtnis: Titel fällt auf den Dateinamen zurück; Zählzeile mit Einzahl und Mehrzahl") {
        try expectEqual(VaultMemoryLogic.title(e("Lumi/Skills/Plan B.md", "  ")), "Plan B")
        try expectEqual(VaultMemoryLogic.countText(memoryEntries), "4 Erinnerungen · 3 Skills")
        try expectEqual(VaultMemoryLogic.countText(Array(memoryEntries.prefix(1))), "1 Erinnerung")
        try expectEqual(VaultMemoryLogic.countText([]), "")
      },
      CheckCase("Obsidian: Suche über Titel, Zeile und Pfad; Lesetext ohne YAML-Kopf") {
        try expectEqual(VaultMemoryLogic.filter(noteEntries, query: "lissabon").count, 1)
        try expectEqual(VaultMemoryLogic.filter(noteEntries, query: "  ").count, noteEntries.count)
        try expectEqual(VaultMemoryLogic.filter(noteEntries, query: "projekte/atlas").count, 1)
        try expectEqual(VaultMemoryLogic.filter(noteEntries, query: "gibtsnicht").count, 0)
        let text = VaultMemoryLogic.readingText(sampleText)
        try expect(text.hasPrefix("Ziel: erste Version"))
        try expect(!text.contains("tags:"))
        try expectEqual(VaultMemoryLogic.readingText("Ohne Kopf\n---\nTrenner"), "Ohne Kopf\n---\nTrenner")
        try expectEqual(VaultMemoryLogic.folderOf("Projekte/Atlas/X.md"), "Projekte/Atlas")
        try expectEqual(VaultMemoryLogic.folderOf("X.md"), "")
      },
      CheckCase("Notizen: Obsidian und Gedächtnis nur mit verbundenem Vault") {
        try expectEqual(NotesMode.available(connected: false), [.lumi])
        try expectEqual(NotesMode.available(connected: true), [.lumi, .obsidian, .memory])
        try expectEqual(NotesMode.effective(.memory, connected: false), .lumi)
        try expectEqual(NotesMode.effective(.memory, connected: true), .memory)
      },
      CheckCase("Ordnerwahl: nur Unterordner des Vaults, relativ; Verknüpfung nach außen und Nachbarordner abgelehnt") {
        let root = CheckTemp.root.appendingPathComponent("vault-pick-\(UUID().uuidString)")
        let fm = FileManager.default
        let vault = root.appendingPathComponent("Vault"), outside = root.appendingPathComponent("Vault-Nachbar")
        try fm.createDirectory(at: vault.appendingPathComponent("Projekte/Atlas"), withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: vault.appendingPathComponent("Ausgang"), withDestinationURL: outside)
        defer { try? fm.removeItem(at: root) }
        let v = vault.path
        try expectEqual(VaultFolderLogic.relativePath(chosen: v + "/Projekte/Atlas", vault: v), "Projekte/Atlas")
        try expectEqual(VaultFolderLogic.relativePath(chosen: v, vault: v), "")
        try expectEqual(VaultFolderLogic.relativePath(chosen: outside.path, vault: v), nil)
        try expectEqual(VaultFolderLogic.relativePath(chosen: v + "/Ausgang", vault: v), nil)
        try expectEqual(VaultFolderLogic.relativePath(chosen: v + "/Projekte/../../Vault-Nachbar", vault: v), nil)
        try expect(VaultFolderLogic.notesFolderError(chosen: v, vault: v) == nil)
        try expect(VaultFolderLogic.notesFolderError(chosen: outside.path, vault: v) != nil)
        // Der Lumi-Ordner darf nicht der ganze Vault sein und nicht außerhalb liegen.
        try expect(VaultFolderLogic.memoryFolderError(chosen: v, vault: v) != nil)
        try expect(VaultFolderLogic.memoryFolderError(chosen: v + "/Ausgang", vault: v) != nil)
        try expect(VaultFolderLogic.memoryFolderError(chosen: v + "/Projekte", vault: v) == nil)
        try expectEqual(VaultFolderLogic.notesFolderLabel(""), "Ganzer Vault")
        try expectEqual(VaultFolderLogic.notesFolderLabel("Projekte"), "Projekte")
      },
      CheckCase("Obsidian: Ablegen hängt an, wenn „Anhängen“ gewählt ist, und meldet den Dateinamen") {
        let fake = FakeServices(sample: false)
        fake.current.settings.markdownVaultPath = "/Users/x/Vault"
        let model = AppModel(services: fake)
        let error = await ObsidianActions.saveNote(model, title: "Ideen", content: "Mehr", append: true)
        try expect(error == nil)
        try expectEqual(model.flash?.title, "In Obsidian abgelegt: Ideen.md")
      },
      CheckCase("Obsidian: scheitert das Löschen, bekommt die Ansicht die Meldung (nicht nur die Einblendung)") {
        let fake = FakeServices(sample: false)
        let model = AppModel(services: fake)
        let error = await ObsidianActions.deleteNote(model, path: "Notes/a.md", title: "A")
        try expect(error?.isEmpty == false, "Fehlermeldung wird zurückgegeben")
        try expectEqual(model.flash?.title, "Nicht gelöscht")
      },
    ]
  }

  // MARK: Snapshots

  @MainActor private static func wide<V: View>(_ v: V, _ model: AppModel, width: CGFloat = 680, height: CGFloat = 420) -> AnyView {
    AnyView(v.tabyPage().environmentObject(model).tabyNow("2026-10-11T09:41").environment(\.tabySnapshot, true)
      .environment(\.tabyPageWidth, width).tabyContentCap(height))
  }

  @MainActor private static func connected() -> (FakeServices, AppModel) {
    let fake = FakeServices(sample: false)
    fake.current.settings.markdownVaultPath = "/Users/felix/Documents/Obsidian/Mein Vault"
    fake.current.vaultNoteCount = 412
    fake.current.notes = [
      Note(id: "n1", title: "Einkaufsliste", content: "Kaffee", createdAt: ViewChecks.now, updatedAt: ViewChecks.now),
    ]
    return (fake, AppModel(services: fake, preloaded: fake.current))
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: 680, height: 420)
    return [
      SnapshotSpec("view-notes-obsidian-wide", size: size) {
        let (fake, model) = connected()
        let preview = VaultViewPreview(entries: noteEntries, selectedPath: noteEntries[0].path, text: sampleText)
        return wide(NotesView(notes: fake.current.notes, mode: .obsidian, vaultPreview: preview), model)
      },
      SnapshotSpec("view-notes-obsidian-append", size: size) {
        let (fake, model) = connected()
        let preview = VaultViewPreview(entries: noteEntries, selectedPath: noteEntries[0].path, text: sampleText, appendOpen: true)
        return wide(NotesView(notes: fake.current.notes, mode: .obsidian, vaultPreview: preview), model)
      },
      SnapshotSpec("view-notes-obsidian-delete", size: size) {
        let (fake, model) = connected()
        let preview = VaultViewPreview(entries: noteEntries, selectedPath: noteEntries[0].path, text: sampleText, deleteOpen: true)
        return wide(NotesView(notes: fake.current.notes, mode: .obsidian, vaultPreview: preview), model)
      },
      SnapshotSpec("view-notes-obsidian-delete-error", size: size) {
        let (fake, model) = connected()
        let preview = VaultViewPreview(entries: noteEntries, selectedPath: noteEntries[0].path, text: sampleText,
                                       deleteError: "Die Datei konnte nicht in den Papierkorb gelegt werden.")
        return wide(NotesView(notes: fake.current.notes, mode: .obsidian, vaultPreview: preview), model)
      },
      SnapshotSpec("view-notes-memory-delete-error", size: size) {
        let (fake, model) = connected()
        let preview = VaultViewPreview(entries: memoryEntries, selectedPath: memoryEntries[0].path, text: "Keine Termine vor 9:00 vorschlagen.",
                                       deleteError: "Die Datei konnte nicht in den Papierkorb gelegt werden.")
        return wide(NotesView(notes: fake.current.notes, mode: .memory, vaultPreview: preview), model)
      },
      SnapshotSpec("view-notes-memory-wide", size: CGSize(width: 680, height: 560)) {
        let (fake, model) = connected()
        return wide(NotesView(notes: fake.current.notes, mode: .memory, vaultPreview: VaultViewPreview(entries: memoryEntries)),
                    model, height: 560)
      },
      SnapshotSpec("view-notes-memory-reader", size: size) {
        let (fake, model) = connected()
        let preview = VaultViewPreview(entries: memoryEntries, selectedPath: memoryEntries[4].path,
                                       text: "---\ntitle: Wochenrückblick schreiben\n---\n\nWann nutzen: freitags oder auf Wunsch\n\nSchritte: erledigt, offen, eine Lehre. Höchstens zehn Zeilen.\n\nPrüfen: Ausblick auf die nächste Woche steht als letzter Punkt.")
        return wide(NotesView(notes: fake.current.notes, mode: .memory, vaultPreview: preview), model)
      },
      SnapshotSpec("view-notes-obsidian-narrow", size: CGSize(width: TabLayout.contentWidth, height: 420)) {
        let (fake, model) = connected()
        return AnyView(NotesView(notes: fake.current.notes, mode: .memory, vaultPreview: VaultViewPreview(entries: memoryEntries)).tabyPage()
          .environmentObject(model).tabyNow("2026-10-11T09:41").environment(\.tabySnapshot, true))
      },
      SnapshotSpec("view-notes-no-vault", size: CGSize(width: TabLayout.contentWidth, height: 280)) {
        let fake = FakeServices(sample: false)
        fake.current.notes = ["Einkaufsliste", "Ideen fürs Wochenende", "Zahnarzt: Fragen"].enumerated().map {
          Note(id: "n\($0.offset)", title: $0.element, content: "", createdAt: ViewChecks.now, updatedAt: ViewChecks.now)
        }
        let model = AppModel(services: fake, preloaded: fake.current)
        return AnyView(NotesView(notes: fake.current.notes).tabyPage().environmentObject(model)
          .tabyNow("2026-10-11T09:41").environment(\.tabySnapshot, true))
      },
      SnapshotSpec("view-settings-obsidian-folders", size: CGSize(width: TabLayout.contentWidth, height: 760)) {
        let fake = FakeServices()
        fake.current.settings.markdownVaultPath = "/Users/felix/Documents/Obsidian/Mein Vault"
        fake.current.settings.vaultNotesFolder = "Projekte"
        fake.current.settings.vaultAutoSave = true
        fake.current.vaultNoteCount = 412
        let model = AppModel(services: fake)
        let s = fake.current
        return AnyView(ObsidianCard(form: .constant(s.settings), noteCount: s.vaultNoteCount, onChoose: {}, onSave: {})
          .padding(16).environmentObject(model).environment(\.tabySnapshot, true)
          .frame(maxHeight: .infinity, alignment: .top))
      },
      SnapshotSpec("view-agents-control-memory", size: CGSize(width: 260, height: 360)) {
        let (_, model) = connected()
        var run = AgentChatPreview.run(running: false)
        run.directory = "/Users/ich/Projekte/lumi-app"
        return AnyView(AgentControlPanel(chat: AgentChatState(), run: run).padding(16).frame(width: 260, alignment: .topLeading)
          .environmentObject(model).tabyNow("2026-10-11T09:41").environment(\.tabySnapshot, true)
          .frame(maxHeight: .infinity, alignment: .top))
      },
    ]
  }
}
