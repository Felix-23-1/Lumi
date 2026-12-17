// Oberfläche zu „In den Vault sichern“ (Paket 6) und zur Dokument-Karte (Paket 7), nach dem Mockup chat-verlauf-dokumente.html
// (Abschnitte 7 bis 10 und 12). Nur Bausteine aus dem Design „Ruhig“: Dialog als Palette, Zeile, Haarlinie, Textknopf, Knopf, Segment, Toast.
import SwiftUI
import TabyCore

// MARK: - Sichern-Dialog

struct ChatSaveDialog: View {
  @ObservedObject var ui: ChatSaveUI
  let state: ChatSaveLogic.SaveState
  let backupDays: Int
  let onChooseFolder: () -> Void
  let onToggleTools: () -> Void
  let onSave: () -> Void
  let onSetupVault: () -> Void

  var body: some View {
    let req = ui.request
    let canSave = state == .ready && !ui.fileName.trimmingCharacters(in: .whitespaces).isEmpty
    ChatDialog(title: ChatSaveLogic.dialogTitle(req?.title ?? ""), confirmTitle: ChatSaveLogic.confirmTitle(deleteAfter: ui.deleteAfter && req?.isMain != true),
               danger: ui.deleteAfter && req?.isMain != true, enabled: canSave, busy: ui.busy,
               footerNote: state == .ready ? ChatSaveLogic.destination(folder: ui.folder, state: state) : nil,
               onCancel: { ui.close() }, onConfirm: onSave) {
      if state == .noVault {
        ChatDialogText(text: "Ein Chat wird zur Markdown-Notiz in deinem Obsidian-Vault. Dafür braucht Lumi einen Vault.")
        HStack(spacing: 6) {
          Button("Vault einrichten", action: onSetupVault).buttonStyle(RuhigLinkStyle())
          Text("Einstellungen → Verbindungen → Obsidian").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
        ChatDialogText(text: "Ohne Vault geht „Als Datei sichern“ und „Als Markdown kopieren“ im Chat-Menü.")
      } else {
        if state == .halted { ChatDialogText(text: ChatSaveLogic.haltedText) }
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 1) {
            Text("Zielordner").font(.system(size: 13)).foregroundStyle(Theme.text)
            Text(ChatSaveLogic.notesFolderNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          }
          Spacer(minLength: 8)
          HStack(spacing: 6) {
            Image(systemName: "folder").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            Text(ChatSaveLogic.shortFolder(ui.folder)).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
          }
          Button("Ändern", action: onChooseFolder).buttonStyle(RuhigLinkStyle())
        }
        RuhigField(placeholder: "Dateiname", text: $ui.fileName, icon: "doc.text", showsReturn: false) {
          Text(".md").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
        RuhigCap(text: "Vorschau")
        VStack(alignment: .leading, spacing: 1) {
          ForEach(Array(ui.preview.lines.enumerated()), id: \.offset) { _, l in
            Text(l).font(.system(size: 12)).foregroundStyle(l.hasPrefix("#") ? Theme.text : Theme.secondary).lineLimit(1)
          }
          if ui.preview.more > 0 { Text("… \(ui.preview.more) Zeilen").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
        }
        .padding(.leading, 10)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 2) }
        .frame(maxWidth: .infinity, alignment: .leading)
        ChatSaveOption(title: "Werkzeug-Zeilen mitnehmen", note: ChatSaveLogic.toolsNote, on: ui.includeTools) {
          ui.includeTools.toggle()
          onToggleTools()
        }
        if req?.isMain != true {
          HStack {
            Text("Danach").font(.system(size: 13)).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            RuhigSeg(items: [(false, "Chat bleibt erhalten"), (true, "Nach dem Sichern löschen")], selected: ui.deleteAfter) { ui.deleteAfter = $0 }
          }
          if ui.deleteAfter { ChatDialogText(text: ChatSaveLogic.deleteNote(backupDays: backupDays)) }
        }
        if let e = ui.error {
          Text(e).font(.system(size: 13)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }
}

/// Gibt der Ansicht den Stand von „Alles anhalten“ und zeichnet neu, wenn er wechselt.
struct StopLockReader<Content: View>: View {
  @ObservedObject var center: StopCenter
  @ViewBuilder var content: (Bool) -> Content
  var body: some View { content(center.locked) }
}

/// Schalter mit Titel und Erklärung („opt“ im Mockup).
struct ChatSaveOption: View {
  let title: String
  let note: String
  let on: Bool
  let toggle: () -> Void
  var body: some View {
    Button(action: toggle) {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 15)).foregroundStyle(on ? Theme.accent : Theme.tertiary)
        VStack(alignment: .leading, spacing: 1) {
          Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
          Text(note).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityLabel(title)
  }
}

// MARK: - Ordnerwahl

/// Eine Palette mit genau zwei Gruppen: Lumi-Ordner und Notizen-Ordner mit Unterordnern. Kein freier Pfad.
struct ChatFolderPalette: View {
  @ObservedObject var ui: ChatSaveUI
  let title: String
  let defaultFolder: String
  /// Überschrift statt „Wohin mit …?“ (Einstellungen) und Beschriftung des Knopfs.
  var heading: String?
  var applyTitle = "Hier ablegen"
  var hint = "Lumi schreibt nur in diese Ordner deines Vaults. Außerhalb nie."
  /// „Alles anhalten“ ist aktiv: neue Ordner entstehen dann nicht (der Kern lehnt es ebenfalls ab).
  var locked = false
  let onApply: () -> Void
  var onCreate: () -> Void = {}
  @Environment(\.tabySnapshot) private var snapshot

  private func group(_ scope: VaultScope) -> [VaultFolderChoice] { ui.choices.filter { $0.group == scope } }

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text(heading ?? "Wohin mit \(title)?").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
          .fixedSize(horizontal: false, vertical: true)
        Text(hint).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
      .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8)
      let list = VStack(alignment: .leading, spacing: 2) {
        section("Lumi-Ordner", group(.memory))
        section("Notizen-Ordner", group(.notes))
      }
      .padding(.horizontal, 10).padding(.bottom, 8)
      if snapshot { list.frame(maxHeight: 250, alignment: .top).clipped() } else { ScrollView { list }.frame(maxHeight: 250) }
      // „Neuer Ordner“ steht fest unter der Liste, damit es auch bei langer Liste nie weggescrollt ist.
      newFolder.padding(.bottom, 8)
      Rectangle().fill(Theme.hairline).frame(height: 1)
      HStack(spacing: 8) {
        Text(heading == nil ? "↑↓ wählen · ⏎ hier ablegen · Esc zurück" : "↑↓ wählen · Esc zurück").font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        Spacer(minLength: 0)
        Button("Abbrechen") { ui.choosing = nil }.buttonStyle(PillButtonStyle(kind: .secondary)).keyboardShortcut(.cancelAction)
        Button(applyTitle, action: onApply).buttonStyle(PillButtonStyle(kind: .primary)).disabled(ui.picked.isEmpty)
      }
      .padding(.horizontal, 14).frame(height: 52)
    }
    .frame(maxWidth: 492)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface3))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    .shadow(color: .black.opacity(0.55), radius: 32, y: 24)
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isModal)
    .accessibilityLabel("Zielordner wählen")
  }

  /// „Neuer Ordner“: nur auf Klick, nur unter dem gewählten Ordner; der Name wird vom Kern bereinigt, „/“ und „..“ gehen nicht.
  @ViewBuilder private var newFolder: some View {
    let parent = ChatSaveLogic.shortFolder(ui.picked)
    if ui.newFolderOpen {
      VStack(alignment: .leading, spacing: 6) {
        RuhigField(placeholder: "Name des neuen Ordners", text: $ui.newFolderName, icon: "folder.badge.plus", showsReturn: true, onSubmit: onCreate) { EmptyView() }
        Text("Entsteht in „\(parent)“. Ohne „/“ und „..“.").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        if let e = ui.folderError {
          Text(e).font(.system(size: 12)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 14) {
          Button("Anlegen", action: onCreate).buttonStyle(RuhigLinkStyle())
            .disabled(ui.newFolderName.trimmingCharacters(in: .whitespaces).isEmpty || ui.busy)
          Button("Abbrechen") { ui.newFolderOpen = false; ui.folderError = nil }.buttonStyle(RuhigLinkStyle(muted: true))
        }
      }
      .padding(.horizontal, 20).padding(.top, 8)
    } else {
      Button { ui.openNewFolder() } label: {
        HStack(spacing: 10) {
          Image(systemName: "plus").font(.system(size: 13)).frame(width: 16).foregroundStyle(Theme.accent)
          Text("Neuer Ordner in „\(parent)“ …").font(.system(size: 13)).foregroundStyle(Theme.accent).lineLimit(1)
          Spacer(minLength: 8)
          if locked { Text("angehalten").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
        }
        .padding(.horizontal, 20).frame(height: 34)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(locked || ui.picked.isEmpty)
      .opacity(locked ? 0.45 : 1)
      .help(locked ? "Angehalten: Lumi legt nichts an" : "Legt unter dem gewählten Ordner einen neuen an")
      .accessibilityLabel("Neuer Ordner in \(ui.picked)")
    }
  }

  @ViewBuilder private func section(_ name: String, _ items: [VaultFolderChoice]) -> some View {
    if !items.isEmpty {
      RuhigCap(text: name).padding(.horizontal, 10).padding(.top, 6)
      ForEach(items, id: \.path) { c in
        let on = c.path == ui.picked
        Button { ui.picked = c.path } label: {
          HStack(spacing: 10) {
            Image(systemName: "folder").font(.system(size: 13)).frame(width: 16).foregroundStyle(Theme.tertiary)
            Text(c.path).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if c.path == defaultFolder { Text("Standard").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
            else if c.isRecent { Text("zuletzt benutzt").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
          }
          .padding(.horizontal, 10).frame(height: 34)
          .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Theme.surface2 : .clear))
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityLabel(c.path)
      }
    }
  }
}

// MARK: - Konflikt

/// „Gibt es schon“: vorgewählt ist immer der sichere Weg (neue Datei bzw. Notiz). Ohne deine Wahl wird nichts überschrieben.
struct ChatConflictDialog: View {
  @ObservedObject var ui: ChatSaveUI
  let onConfirm: () -> Void
  @Environment(\.tabyNow) private var nowEnv

  var body: some View {
    if let c = ui.conflict {
      let note: Bool = { if case .documentNote = c.kind { return true }; return false }()
      ChatDialog(title: c.title, confirmTitle: "Weiter", danger: false, footerNote: "Ohne deine Wahl wird nichts überschrieben",
                 onCancel: { ui.conflict = nil }, onConfirm: onConfirm) {
        ChatDialogText(text: ChatSaveLogic.conflictDetail(existing: c.existing, newBytes: c.newBytes, fallback: c.detail, now: NowResolver.now(nowEnv)))
        if let e = c.existing {
          Button(c.showDiff ? "Unterschiede ausblenden" : "Unterschiede") { ui.conflict?.showDiff.toggle() }
            .buttonStyle(RuhigLinkStyle())
            .accessibilityHint("Zeigt Größe, Stand und erste Zeilen der vorhandenen und der neuen Datei")
          if c.showDiff { differences(e, c) }
        }
        VStack(alignment: .leading, spacing: 2) {
          ForEach(ChatSaveLogic.conflictChoices(note: note, fileName: c.fileName, allowAppend: c.allowAppend)) { choice in
            let on = choice.mode == c.selected
            Button { ui.conflict?.selected = choice.mode } label: {
              HStack(spacing: 10) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.system(size: 13)).foregroundStyle(on ? Theme.accent : Theme.tertiary)
                Text(choice.title).font(.system(size: 13)).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                Text(choice.detail).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
              }
              .padding(.horizontal, 10).frame(height: 34)
              .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Theme.surface2 : .clear))
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityLabel("\(choice.title), \(choice.detail)")
          }
        }
      }
    }
  }
}

extension ChatConflictDialog {
  /// Vorhanden und neu untereinander: cap mit Größe, darunter die ersten Zeilen mit Zitatlinie (wie die Vorschau im Sichern-Dialog).
  @ViewBuilder fileprivate func differences(_ e: ExistingFileInfo, _ c: ChatSaveUI.Conflict) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      RuhigCap(text: "Vorhanden · \(ChatSaveLogic.bytesText(e.bytes))")
      quote(ChatSaveLogic.differenceLines(existing: e))
      Text(ChatSaveLogic.differencesNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      RuhigCap(text: "Neu" + (c.newBytes.map { " · " + ChatSaveLogic.bytesText($0) } ?? "")
               + (ChatSaveLogic.sizeDelta(old: e.bytes, new: c.newBytes).map { " (\($0))" } ?? ""))
      quote(ChatSaveLogic.differenceLines(c.newLines))
    }
    .padding(.top, 2)
  }

  private func quote(_ lines: [String]) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      if lines.isEmpty { Text("(leer)").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
      ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
        Text(l).font(.system(size: 12)).foregroundStyle(l.hasPrefix("#") ? Theme.text : Theme.secondary).lineLimit(1)
      }
    }
    .padding(.leading, 10)
    .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 2) }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

// MARK: - Toast und Zeile im Chat

/// Toast (§5): s3, Radius 12, Schatten, unten Mitte; „Öffnen“ und „Im Finder zeigen“ bei Dateien.
struct ChatSaveToast: View {
  let toast: ChatSaveUI.Toast
  let onOpen: () -> Void
  let onReveal: () -> Void
  var onUndo: () -> Void = {}
  let onClose: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      Text(toast.text).font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(1)
      if toast.path != nil || toast.noteId != nil { Button("Öffnen", action: onOpen).buttonStyle(RuhigLinkStyle()) }
      if toast.path != nil { Button("Im Finder zeigen", action: onReveal).buttonStyle(RuhigLinkStyle(muted: true)) }
      if toast.undo != nil {
        Button("Rückgängig", action: onUndo).buttonStyle(RuhigLinkStyle(muted: true))
          .help("Legt die eben geschriebene Datei in den Papierkorb, solange sie unverändert ist")
      }
      Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
        .buttonStyle(RoundIconButtonStyle(size: 20)).accessibilityLabel("Hinweis schließen")
    }
    .padding(.vertical, 6).padding(.leading, 14).padding(.trailing, 6)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface3))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    .shadow(color: .black.opacity(0.5), radius: 16, y: 12)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(toast.text)
  }
}

/// „Gesichert · Lumi/Chats/Plan.md“ in einer Zeile: bei Platzmangel schrumpft zuerst der Ordner (vorn gekürzt), dann die Beschriftung,
/// der Dateiname zuletzt (nur in der Mitte, Endung bleibt) – er bleibt also sichtbar.
struct SavedPathText: View {
  let label: String
  let path: String
  var body: some View {
    let name = (path as NSString).lastPathComponent
    let dir = path.count > name.count ? String(path.dropLast(name.count)) : ""
    HStack(spacing: 0) {
      Text(label + (path.isEmpty ? "" : " ")).lineLimit(1).layoutPriority(1)
      Text(dir).lineLimit(1).truncationMode(.head)
      Text(name).lineLimit(1).truncationMode(.middle).layoutPriority(2)
    }
    .font(.system(size: 12))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label + " " + path)
  }
}

/// Nach dem Sichern steht im Chat eine Zeile statt Knöpfen: Häkchen, Pfad, Öffnen, Im Finder.
struct ChatSavedLine: View {
  let path: String
  let onOpen: () -> Void
  let onReveal: () -> Void
  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "checkmark.circle").font(.system(size: 10, weight: .semibold))
      // Der Dateiname bleibt sichtbar: gekürzt wird vorn (Ordner), nie hinten.
      SavedPathText(label: ChatSaveLogic.savedLabel, path: path)
      Button("Öffnen", action: onOpen).buttonStyle(RuhigLinkStyle())
      Button("Im Finder", action: onReveal).buttonStyle(RuhigLinkStyle(muted: true))
    }
    .foregroundStyle(Theme.secondary)
    .padding(.leading, 2)
    .accessibilityElement(children: .contain)
  }
}

// MARK: - Dokument-Karte

/// Die „Karte“ ist kein Kasten, sondern ein Schritt wie die Bestätigung: Haarlinie oben, cap, Titel, Vorschau mit Zitatlinie, Knopfzeile.
/// Erst dein Klick legt das Dokument ab; die Karte selbst schreibt nichts.
struct ChatDocumentCard: View {
  let doc: ChatDocument
  let state: ChatSaveLogic.SaveState
  /// Gibt es die Notiz zum Dokument noch?
  let noteExists: Bool
  let vaultRoot: String
  var expanded = false
  let onToggle: () -> Void
  let onVault: (_ chooseFolder: Bool) -> Void
  let onNotes: () -> Void
  let onCopy: () -> Void
  let onFile: () -> Void
  let onOpenNote: () -> Void
  let onOpenFile: (String) -> Void
  let onSetupVault: () -> Void
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    let p = ChatSaveLogic.documentPreview(doc.content, lines: expanded ? 400 : 6)
    let noteSaved = noteExists && doc.noteId != nil
    let vaultSaved = doc.vaultPath != nil
    let b = ChatSaveLogic.buttons(noteSaved: noteSaved, vaultSaved: vaultSaved)
    VStack(alignment: .leading, spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        RuhigCap(text: ChatSaveLogic.documentCaption(doc))
        HStack(spacing: 6) {
          Image(systemName: "doc.text").font(.system(size: 13)).foregroundStyle(Theme.secondary)
          Text(doc.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(2)
          Text(ChatSaveLogic.sizeText(doc.content)).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
        if doc.foreignText {
          HStack(spacing: 6) { RuhigDot(kind: .warn); Text(ChatSaveLogic.foreignNote).font(.system(size: 12)).foregroundStyle(Theme.secondary) }
        }
      }
      previewBlock(p)
      if noteSaved { savedRow(ChatSaveLogic.noteSavedLine(doc.title), "", open: onOpenNote, reveal: nil) }
      if let v = doc.vaultPath { savedRow(ChatSaveLogic.vaultSavedLabel, v, open: { onOpenFile(ChatSaveLogic.absolute(vault: vaultRoot, relative: v)) },
                                          reveal: { ChatSaveUI.reveal(ChatSaveLogic.absolute(vault: vaultRoot, relative: v)) }) }
      HStack(spacing: 8) {
        Button { onVault(NSEvent.modifierFlags.contains(.option)) } label: { Label("In den Vault", systemImage: "tray.and.arrow.down").lineLimit(1).fixedSize() }
          .buttonStyle(PillButtonStyle(kind: vaultSaved && !noteSaved ? .secondary : .primary, compact: true))
          .disabled(state == .halted)
          .opacity(state == .noVault ? 0.45 : 1)
          .help(state == .noVault ? ChatSaveLogic.noVaultText : state == .halted ? "Angehalten" : "In den Vault ablegen (⌥ wählt den Ordner)")
          .accessibilityHint(state == .noVault ? ChatSaveLogic.noVaultText : "Legt das Dokument im Vault ab")
        if b.notes {
          Button(action: onNotes) { Label("In Notizen", systemImage: "note.text").lineLimit(1).fixedSize() }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
            .disabled(state == .halted).opacity(state == .halted ? 0.45 : 1)
            .help(state == .halted ? "Angehalten" : "Als Notiz in der App speichern")
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 14) {
        Button("Kopieren", action: onCopy).buttonStyle(RuhigLinkStyle(muted: true))
        Button("Als Datei sichern …", action: onFile).buttonStyle(RuhigLinkStyle(muted: true)).disabled(state == .halted).opacity(state == .halted ? 0.45 : 1)
        Button(expanded ? "Weniger" : "Ganz ansehen", action: onToggle).buttonStyle(RuhigLinkStyle(muted: true))
        Spacer(minLength: 0)
      }
      .lineLimit(1).fixedSize(horizontal: false, vertical: true)
      if state == .noVault {
        HStack(spacing: 6) {
          Text(ChatSaveLogic.noVaultText).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          Button("Vault einrichten", action: onSetupVault).buttonStyle(RuhigLinkStyle())
        }
      } else if state == .halted {
        Text(ChatSaveLogic.haltedText).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.vertical, 10)
    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    .padding(.trailing, 30)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Dokument \(doc.title)")
  }

  @ViewBuilder private func previewBlock(_ p: (lines: [String], rest: Int)) -> some View {
    let block = VStack(alignment: .leading, spacing: 1) {
      ForEach(Array(p.lines.enumerated()), id: \.offset) { _, l in
        Text(l.isEmpty ? " " : l).font(.system(size: 12)).foregroundStyle(l.hasPrefix("#") ? Theme.text : Theme.secondary)
          .lineLimit(expanded ? nil : 1).textSelection(.enabled)
      }
      if p.rest > 0 { Text("… \(p.rest) Zeilen").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
    }
    .padding(.leading, 10)
    .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 2) }
    .frame(maxWidth: .infinity, alignment: .leading)
    if expanded && !snapshot { ScrollView { block }.frame(maxHeight: 260) } else { block }
  }

  private func savedRow(_ label: String, _ path: String, open: @escaping () -> Void, reveal: (() -> Void)?) -> some View {
    HStack(spacing: 6) {
      Image(systemName: "checkmark.circle").font(.system(size: 10, weight: .semibold))
      SavedPathText(label: label, path: path)
      Button("Öffnen", action: open).buttonStyle(RuhigLinkStyle())
      if let reveal { Button("Im Finder", action: reveal).buttonStyle(RuhigLinkStyle(muted: true)) }
    }
    .foregroundStyle(Theme.secondary)
  }
}
