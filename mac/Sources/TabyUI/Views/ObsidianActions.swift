// Obsidian-Aktionen: Notizen in den Vault schreiben (Notizen, Datei-Karte im Chat, Besprechung).
// Schreiben geht nur über `services.saveVaultNote` in den Lumi-Unterordner. Ergebnis als Einblendung.
import Foundation
import SwiftUI
import TabyCore

@MainActor
enum ObsidianActions {
  /// Eine Notiz ablegen. Gibt die Fehlermeldung zurück (nil = erledigt).
  @discardableResult
  static func saveNote(_ model: AppModel, title: String, content: String, append: Bool = false) async -> String? {
    let r = await model.services.saveVaultNote(title: title, content: content, append: append)
    if let error = r.errorMessage {
      model.showFlash(TabyNotification(title: "Nicht in Obsidian abgelegt", body: error))
      return await ViewActions.finish(model, error, success: nil)
    }
    model.showFlash(TabyNotification(title: "In Obsidian abgelegt: \(r.value?.name ?? title)", body: "Im Ordner „\(folder(model))“ des Vaults"))
    return await ViewActions.finish(model, nil, success: .itemAdded)
  }

  /// Notiz auf Klick in den Papierkorb legen (nach der Bestätigung). Gibt die Fehlermeldung zurück (nil = sie ist weg);
  /// die Ansicht zeigt sie selbst, die Einblendung gibt es zusätzlich. „Rückgängig“ zeigt die Leiste.
  static func deleteNote(_ model: AppModel, path: String, title: String) async -> String? {
    let r = await model.services.deleteMemoryEntry(path: path)
    if let err = r.errorMessage {
      model.showFlash(TabyNotification(title: "Nicht gelöscht", body: err))
      return err
    }
    model.showFlash(TabyNotification(title: "Im Papierkorb: \(title)", body: "Mit „Rückgängig“ holst du sie zurück."))
    await model.refresh()
    return nil
  }

  /// Abgelegte Dateien: Text lesen (außerhalb des Hauptthreads), dann als Notiz mit Dateinamen ohne Endung schreiben.
  static func saveDroppedFiles(_ model: AppModel) async {
    var saved: [String] = []
    var firstError: String?
    for path in model.takeDroppedFiles() {
      let url = URL(fileURLWithPath: path)
      let name = url.lastPathComponent
      let extracted = await Task.detached { () -> Result<String, Error> in
        Result { try FileTextExtractor.extract(url) }
      }.value
      switch extracted {
      case .failure:
        if firstError == nil { firstError = "„\(name)“ konnte ich nicht lesen." }
      case .success(let text):
        let title = (name as NSString).deletingPathExtension
        let r = await model.services.saveVaultNote(title: title, content: text, append: false)
        if let error = r.errorMessage {
          if firstError == nil { firstError = error }
        } else {
          saved.append(r.value?.name ?? name)
        }
      }
    }
    if let firstError {
      model.showFlash(TabyNotification(title: "Nicht in Obsidian abgelegt", body: firstError))
      _ = await ViewActions.finish(model, firstError, success: nil)
    } else if !saved.isEmpty {
      let title = saved.count == 1 ? "In Obsidian abgelegt: \(saved[0])" : "\(saved.count) Notizen in Obsidian abgelegt"
      model.showFlash(TabyNotification(title: title, body: "Im Ordner „\(folder(model))“ des Vaults"))
      _ = await ViewActions.finish(model, nil, success: .itemAdded)
    } else {
      await model.refresh()
    }
  }

  /// Name des Lumi-Unterordners im Vault (Standard „Lumi“).
  static func folder(_ model: AppModel) -> String {
    let f = (model.state?.settings.vaultWriteFolder ?? "").trimmingCharacters(in: .whitespaces)
    return f.isEmpty ? "Lumi" : f
  }
}

/// Rückfrage vor dem Löschen einer Notiz (Reiter Gedächtnis und Obsidian): Name und Pfad, dann nur Papierkorb.
struct NoteDeleteConfirm: View {
  let entry: VaultEntry
  var onCancel: () -> Void
  var onConfirm: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(VaultMemoryLogic.deleteQuestion).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      Text(VaultMemoryLogic.deleteTarget(entry)).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Text(VaultMemoryLogic.deleteHint).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      HStack(spacing: 8) {
        Button("Abbrechen", action: onCancel).buttonStyle(DetailButtonStyle(kind: .link)).fixedSize()
        Button("In den Papierkorb", action: onConfirm).buttonStyle(DetailButtonStyle(kind: .danger))
      }
    }
    .frame(maxWidth: 440, alignment: .leading)
  }
}
