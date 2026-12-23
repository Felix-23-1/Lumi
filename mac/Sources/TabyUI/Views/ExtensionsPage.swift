// Seite „Erweiterungen“ im Chat (Insel und großes Fenster): Kopf mit Zurück, Reiter Skills | Verbindungen | Mods, Inhalt.
// Sie ersetzt nur den Chat-Bereich; Eingabe, Verlauf und laufende Antwort bleiben im `ChatController`, die Rückkehr zeigt dasselbe.
// Esc schließt in Schichten: Vorschau → Formular → Seite. Nur Bausteine aus „Ruhig (Flow)“.
import SwiftUI
import TabyCore

/// Nur Vorschau (Bilder): vorbelegter Zustand der Seite statt Dienste und Dateien.
struct ExtensionsPreview {
  var skills: SkillsPageModel?
  var catalog: [CatalogMod] = []
  var vault: [VaultEntry] = []
  var hub: HermesPreview?
  var hubQuery = ""
}

struct ExtensionsPage: View {
  let state: AppState
  @ObservedObject var chat: ChatController
  @StateObject private var skills: SkillsPageModel
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyDetached) private var detached
  @Environment(\.tabyPageWidth) private var pageWidth
  @Environment(\.tabySnapshot) private var snapshot
  /// Nur Vorschau: vorbelegte Bibliothek, Gedächtnis-Skills und Hermes-Zustand.
  private let catalog: [CatalogMod]
  private let vault: [VaultEntry]
  private let hubPreview: HermesPreview?
  private let hubQuery: String

  @MainActor init(state: AppState, chat: ChatController, preview: ExtensionsPreview? = nil) {
    self.state = state; self.chat = chat
    self.catalog = preview?.catalog ?? []; self.vault = preview?.vault ?? []; self.hubPreview = preview?.hub; self.hubQuery = preview?.hubQuery ?? ""
    _skills = StateObject(wrappedValue: preview?.skills ?? SkillsPageModel())
  }

  private var tab: ExtensionTab { chat.extensionsTab ?? .skills }
  private var inForm: Bool { tab == .skills && skills.mode != .list }
  private var wide: Bool { ExtensionsLogic.isWide(width: pageWidth, detached: detached) }

  var body: some View {
    StopLockReader(center: model.stop) { stopped in content(stopped: stopped) }
  }

  private func content(stopped: Bool) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      header
      if !inForm { tabBar(stopped: stopped) }
      CappedScroll(maxHeight: 300) {
        tabContent(stopped: stopped)
          .id(tab)
          .transition(.opacity)
          .padding(.bottom, 56)
      }
      .calm(Theme.spring, value: tab)
    }
    .frame(maxWidth: detached ? max(pageWidth, 0) : .infinity, alignment: .topLeading)
    .frame(maxWidth: .infinity, maxHeight: detached ? .infinity : nil, alignment: .top)
    .padding(.horizontal, detached ? 0 : 0)
    .overlay(alignment: .bottom) { bottomNote.padding(.bottom, 10) }
    .background(escapeKey)
    .onAppear { consumeIntent() }
    .onChange(of: chat.extensionsIntent) { _, _ in consumeIntent() }
    .task(id: skills.toast?.id) {
      // Der Hinweis bleibt kurz stehen; Rückgängig wird dadurch nicht schwerer (der Papierkorb bleibt).
      guard skills.toast != nil, !snapshot else { return }
      try? await Task.sleep(nanoseconds: 9_000_000_000)
      if !Task.isCancelled { withAnimation(Theme.spring) { skills.toast = nil } }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(ExtensionsLogic.title)
  }

  // MARK: Kopf

  private var header: some View {
    HStack(alignment: .center, spacing: 8) {
      Button { back() } label: { Image(systemName: "chevron.left") }
        .buttonStyle(RoundIconButtonStyle(size: 28))
        .help(inForm ? "Zurück zur Liste (Esc)" : "Zurück zum Chat (Esc)")
        .accessibilityLabel(inForm ? "Zurück zur Liste" : "Zurück zum Chat")
      VStack(alignment: .leading, spacing: 0) {
        Text(ExtensionsLogic.title).font(.system(size: detached ? 17 : 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
          .accessibilityAddTraits(.isHeader)
        Text(inForm ? ExtensionTab.skills.title : ExtensionsLogic.subtitle)
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
      }
      Spacer(minLength: 8)
      StopButton(center: model.stop)
    }
    .frame(minHeight: 36)
  }

  // MARK: Reiter

  private func tabBar(stopped: Bool) -> some View {
    HStack(spacing: 8) {
      RuhigSeg(items: ExtensionsLogic.tabs.map { ($0, $0.title) }, selected: tab) { t in
        withAnimation(Theme.spring) { chat.extensionsTab = t }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Reiter")
      Spacer(minLength: 4)
      if tab == .skills {
        Button("Neu") { withAnimation(Theme.spring) { skills.start(.new) } }
          .buttonStyle(RuhigButtonStyle())
          .accessibilityLabel("Neuen Skill anlegen")
        Button("Installieren") { withAnimation(Theme.spring) { skills.start(.install) } }
          .buttonStyle(RuhigButtonStyle(primary: true))
          .accessibilityLabel("Skill installieren")
      }
    }
  }

  @ViewBuilder private func tabContent(stopped: Bool) -> some View {
    switch tab {
    case .skills:
      ExtensionsSkillsTab(state: state, skills: skills, wide: wide, stopped: stopped, catalog: catalog, vault: vault)
    case .connections:
      VStack(alignment: .leading, spacing: 10) {
        ConnectionHubView(state: state, row: Binding(get: { chat.extensionsRow }, set: { chat.extensionsRow = $0 }), preview: hubPreview, query: hubQuery)
        Text(ExtensionTab.connections.whatIsIt).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
      }
    case .mods:
      VStack(alignment: .leading, spacing: 18) {
        ModsView(state: state, embedded: true, onNewSkill: {
          withAnimation(Theme.spring) { chat.open(extensions: .skills, skills: .new) }
        })
        VStack(alignment: .leading, spacing: 4) {
          RuhigCap(text: ExtensionsLogic.moreTitle)
          Text(ExtensionsLogic.moreText).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  // MARK: Hinweis unten

  @ViewBuilder private var bottomNote: some View {
    if let toast = skills.toast {
      SkillsToastView(toast: toast, onUndo: {
        Task { await skills.undoInstall(services: model.services, refresh: { await model.refresh() }) }
      })
      .transition(.opacity)
    } else if let label = model.undoBannerLabel, ViewSupportLogic.undoVisible(label) {
      UndoBanner(label: label).transition(.opacity)
    }
  }

  // MARK: Wege zurück

  private func back() {
    withAnimation(Theme.spring) {
      switch ExtensionsLogic.escape(tab: tab, skills: skills.mode, previewOpen: skills.previewOpen) {
      case .closePreview: skills.closePreview()
      case .closeForm: skills.backToList()
      case .leavePage: chat.closeExtensions()
      }
    }
  }

  /// Esc: dieselbe Schichtung wie der Pfeil.
  private var escapeKey: some View {
    Button("Zurück") { back() }
      .keyboardShortcut(.escape, modifiers: [])
      .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
  }

  private func consumeIntent() {
    guard let m = chat.extensionsIntent else { return }
    skills.start(m)
    chat.extensionsIntent = nil
  }
}
