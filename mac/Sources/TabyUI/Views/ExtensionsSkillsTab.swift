// Reiter „Skills“ der Seite „Erweiterungen“: Liste in Gruppen, Detail, leerer Zustand, Bibliothek.
// Breit (Fenster): Liste links, Detail rechts. Schmal (Insel): eine Spalte, das Detail klappt unter der Zeile auf.
// Nur Bausteine aus „Ruhig (Flow)“: Zeile, Kappe, Schalter, Textknopf, Zitatstrich.
import AppKit
import SwiftUI
import TabyCore

struct ExtensionsSkillsTab: View {
  let state: AppState
  @ObservedObject var skills: SkillsPageModel
  let wide: Bool
  var stopped = false
  @EnvironmentObject private var model: AppModel
  @State private var catalog: [CatalogMod]
  @State private var vault: [VaultEntry]
  @Environment(\.tabySnapshot) private var snapshot

  /// `catalog` und `vault` sind nur für Vorschauen vorbelegt; sonst lädt die Seite sie selbst.
  init(state: AppState, skills: SkillsPageModel, wide: Bool, stopped: Bool = false, catalog: [CatalogMod] = [], vault: [VaultEntry] = []) {
    self.state = state; self.skills = skills; self.wide = wide; self.stopped = stopped
    _catalog = State(initialValue: catalog)
    _vault = State(initialValue: vault)
  }

  private var own: [ModInfo] { SkillsLogic.sorted(SkillsLogic.skills(state.mods)) }
  private var memorized: [VaultEntry] { SkillsLogic.vaultSkills(vault) }
  private var library: [CatalogMod] { SkillsLogic.library(catalog, installed: state.mods) }
  private var shownId: String? { ListDetailLayout.effective(selected: skills.selected, ids: own.map(\.id), narrow: !wide) }

  var body: some View {
    Group {
      switch skills.mode {
      case .list: listBody
      case .new: NewSkillForm(skills: skills, mods: state.mods, stopped: stopped)
      case .install: SkillInstallForm(skills: skills, mods: state.mods, stopped: stopped)
      }
    }
    .task {
      guard !snapshot else { return }
      if catalog.isEmpty { catalog = await model.services.modCatalog() }
      vault = await model.services.vaultEntries(.memory)
    }
  }

  // MARK: Liste

  @ViewBuilder private var listBody: some View {
    if own.isEmpty && memorized.isEmpty {
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 12) {
          Text("Noch keine Skills. Ein Skill ist eine Anleitung, die Lumi auf ein Kürzel hin befolgt, zum Beispiel /wochenplan.")
            .font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
          HStack(spacing: 8) {
            Button("Neuen Skill anlegen") { withAnimation(Theme.spring) { skills.start(.new) } }
              .buttonStyle(RuhigButtonStyle(primary: true))
            Button("Skill installieren") { withAnimation(Theme.spring) { skills.start(.install) } }
              .buttonStyle(RuhigButtonStyle())
          }
        }
        libraryGroup
      }
    } else if wide {
      HStack(alignment: .top, spacing: ListDetailLayout.gap) {
        VStack(alignment: .leading, spacing: 18) { groups(inlineDetail: false); footnote }
          .frame(width: 360, alignment: .topLeading)
        VStack(alignment: .leading, spacing: 0) {
          if let id = shownId, let m = own.first(where: { $0.id == id }) { SkillDetailView(mod: m, skills: skills, stopped: stopped) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
    } else {
      VStack(alignment: .leading, spacing: 18) { groups(inlineDetail: true); footnote }
    }
  }

  private var footnote: some View {
    Text(ExtensionTab.skills.whatIsIt).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private func groups(inlineDetail: Bool) -> some View {
    if !own.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        RuhigCap(text: "Deine Skills").padding(.bottom, 4)
        ForEach(own) { m in
          SkillRow(mod: m, selected: shownId == m.id && wide, open: skills.selected == m.id, skills: skills, stopped: stopped)
            .transition(Theme.rowTransition)
          if inlineDetail, skills.selected == m.id {
            SkillDetailView(mod: m, skills: skills, stopped: stopped).padding(.vertical, 8).padding(.leading, 2)
              .transition(.opacity)
          }
        }
      }
    }
    if !memorized.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        RuhigCap(text: "Von Lumi gemerkt").padding(.bottom, 4)
        ForEach(memorized) { e in memorizedRow(e) }
      }
    }
    libraryGroup
  }

  @ViewBuilder private var libraryGroup: some View {
    if !library.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        RuhigCap(text: "Fertige Skills zum Hinzufügen").padding(.bottom, 4)
        ForEach(library) { e in
          let cmd = (e.manifest.command ?? e.id).lowercased()
          RuhigRow(minHeight: 44) {
            VStack(alignment: .leading, spacing: 1) {
              HStack(spacing: 6) {
                Text(e.manifest.name).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
                Text("/" + cmd).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
              }
              Text("Bibliothek").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            }
            .padding(.vertical, 5)
            Spacer(minLength: 4)
            Button("Hinzufügen") {
              Task { await skills.addFromLibrary(e.id, services: model.services, stopped: stopped, refresh: { await model.refresh() }) }
            }
            .buttonStyle(RuhigLinkStyle())
            .disabled(stopped)
            .accessibilityLabel("\(e.manifest.name) hinzufügen")
          }
        }
      }
    }
  }

  private func memorizedRow(_ e: VaultEntry) -> some View {
    RuhigRow(minHeight: 44) {
      VStack(alignment: .leading, spacing: 1) {
        Text(e.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
        Text("im Gedächtnis · nur ansehen").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
      .padding(.vertical, 5)
      Spacer(minLength: 4)
      Button("Öffnen") {
        let base = state.settings.markdownVaultPath
        guard !base.isEmpty else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: base).appendingPathComponent(e.path))
      }
      .buttonStyle(RuhigLinkStyle())
      .accessibilityLabel("\(e.title) öffnen")
    }
  }
}

// MARK: - Zeile

private struct SkillRow: View {
  let mod: ModInfo
  let selected: Bool
  let open: Bool
  @ObservedObject var skills: SkillsPageModel
  let stopped: Bool
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyPageWidth) private var pageWidth

  private var status: SkillsLogic.Status { SkillsLogic.status(mod) }

  var body: some View {
    RuhigRow(minHeight: 44) {
      Button {
        withAnimation(Theme.spring) { skills.selected = (open && !selected) ? nil : mod.id }
      } label: {
        VStack(alignment: .leading, spacing: 1) {
          HStack(spacing: 6) {
            Text(mod.manifest.name).font(.system(size: 13, weight: selected ? .semibold : .regular)).foregroundStyle(Theme.text).lineLimit(1).layoutPriority(1)
            Text("/" + SkillsLogic.command(mod)).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
          }
          RuhigMeta(text: SkillsLogic.metaText(mod), dot: status == .active ? nil : (status == .off ? .off : .warn),
                    tone: status == .needsApproval ? Theme.secondary : Theme.tertiary)
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(mod.manifest.name), Befehl \(SkillsLogic.command(mod)), \(SkillsLogic.metaText(mod))")
      .accessibilityHint(open ? "Schließt die Einzelheiten" : "Öffnet die Einzelheiten")
      .accessibilityAddTraits(selected || open ? .isSelected : [])
      if status == .justAdded {
        Button("Jetzt einschalten") { withAnimation(Theme.spring) { skills.selected = mod.id } }
          .buttonStyle(RuhigLinkStyle())
          .disabled(stopped)
      }
      MiniToggle(isOn: status == .active, label: "\(mod.manifest.name) einschalten") { on in
        if on && status != .active { withAnimation(Theme.spring) { skills.selected = mod.id } }
        else { Task { await skills.enable(mod.id, false, services: model.services, refresh: { await model.refresh() }) } }
      }
      .disabled(stopped && status != .active)
    }
  }
}

// MARK: - Detail

struct SkillDetailView: View {
  let mod: ModInfo
  @ObservedObject var skills: SkillsPageModel
  let stopped: Bool
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot

  private var m: ModManifest { mod.manifest }
  private var status: SkillsLogic.Status { SkillsLogic.status(mod) }
  private var reading: Bool { skills.readingText.contains(mod.id) }

  /// „installiert · github.com/anthropics/skills · wochenplan“ bzw. „selbst angelegt“.
  private var originLine: String {
    SkillsLogic.originText(mod) + (SkillsLogic.isInstalled(mod) ? (m.source.map { " · " + $0 } ?? "") : "")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(m.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
        Text(originLine).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      }
      if !m.description.isEmpty {
        Text(SlashMenuLogic.oneLine(m.description)).font(.system(size: 13)).foregroundStyle(Theme.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      if status == .justAdded || status == .needsApproval { approval }
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 10) {
          Text(SkillsLogic.modelChoiceLabel).font(.system(size: 13)).foregroundStyle(Theme.text)
          Spacer(minLength: 4)
          MiniToggle(isOn: mod.modelMayChoose, label: SkillsLogic.modelChoiceLabel) { on in
            Task { await skills.setModelMayChoose(mod.id, on, services: model.services, refresh: { await model.refresh() }) }
          }
        }
        Text(SkillsLogic.modelChoiceNote(mod)).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.vertical, 2)
      WrapLayout(spacing: 4) {
        Button(reading ? "Anleitung ausblenden" : "Anleitung lesen") {
          withAnimation(Theme.spring) { if reading { skills.readingText.remove(mod.id) } else { skills.readingText.insert(mod.id) } }
        }
        .buttonStyle(RuhigLinkStyle())
        Button("Für Claude sichern") { exportSkill() }.buttonStyle(RuhigLinkStyle())
        Button("Entfernen") {
          Task { await skills.remove(mod.id, services: model.services, refresh: { await model.refresh() }) }
        }
        .buttonStyle(RuhigLinkStyle(muted: true))
        .accessibilityHint("Legt den Skill in den Papierkorb. Du kannst es rückgängig machen.")
      }
      if reading { instruction.transition(.opacity) }
    }
  }

  /// Freigabe wie bisher: was der Skill darf, dann „Freigeben & einschalten“.
  private var approval: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(status == .needsApproval ? "Die Fassung hat sich geändert. Beim Einschalten erlaubst du:" : "Beim Einschalten erlaubst du:")
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      ForEach(ModsLogic.grants(m), id: \.self) { g in
        Label(g, systemImage: "checkmark.shield").font(.system(size: 12)).foregroundStyle(Theme.secondary)
      }
      HStack {
        Spacer(minLength: 0)
        Button("Freigeben & einschalten") {
          Task { await skills.enable(mod.id, true, services: model.services, stopped: stopped, refresh: { await model.refresh(); model.react(.celebrate) }) }
        }
        .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        .disabled(stopped)
      }
      if stopped { Text(StopLogic.lockedMessage).font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
    }
    .padding(.vertical, 4)
  }

  /// Der Text der Anleitung im Zitatstrich; bei fremden Skills mit dem Hinweis, dass er von außen kommt.
  private var instruction: some View {
    VStack(alignment: .leading, spacing: 4) {
      if SkillsLogic.isInstalled(mod) { RuhigCap(text: "Dieser Text kommt von außen") }
      Text(m.prompt ?? "").font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 10)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.surface3).frame(width: 2) }
    }
  }

  private func exportSkill() {
    guard !snapshot else { return }
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Hier sichern"
    panel.message = "Lumi legt darin einen Ordner „\(SkillsLogic.command(mod))“ mit der Datei SKILL.md an."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { await skills.export(mod.id, to: url.path, services: model.services) }
  }
}
