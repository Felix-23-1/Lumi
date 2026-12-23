// Einstellungen: Gerüst mit Seitenleiste, Speichern und Meldungen. Jede Seite
// liegt in Views/Settings/Settings<Seite>Page.swift als Erweiterung dieser View.
// Im eigenen Fenster (layout: .window) mit Seitenleiste; speichert automatisch.
// Der gespeicherte Schlüssel wird nie angezeigt.
import AppKit
import SwiftUI
import TabyCore

struct SettingsView: View {
  let settings: TabySettings
  let sources: [CalendarSourceConfig]
  let jobs: [Job]
  let layout: SettingsLayout
  @EnvironmentObject var model: AppModel

  @State var form: TabySettings
  /// Stand, auf dem dieser Entwurf aufbaut: gespeichert wird nur, was dieser Ort selbst geändert hat (zwei Orte, ein Kern: kein Überschreiben).
  @State var base: TabySettings
  @State var apiKey = ""
  /// Notion-Quelle, deren Entfernen bestätigt werden muss.
  @State var notionRemoval: NotionSource?
  @State var notionError: String?
  @State var models: [String] = []
  /// Modellliste wird nur geladen, wenn der Nutzer die Auswahl öffnet oder „Modelle laden“ drückt.
  @State var loadingModels = false
  @State var modelsNote: String?
  @State var testResult: LlmTestResult?
  @State var testing = false
  @State var status: String?
  @State var error: String?
  @State var health: [String: HealthResult] = [:]
  @State var addKind: CalendarSourceKind?
  /// Antwort auf „Bereich?“ beim Hinzufügen (leer = ohne Bereich, nichts vorbelegt).
  @State var addArea = ""
  @State var icsUrl = ""
  @State var imapPassword = ""
  @State var imapHasPassword = false
  @State var imapNote: String?
  @State var imapTesting = false
  @State var notionToken = ""
  @State var notionDatabaseId = ""
  @State var caldavUrl = ""
  @State var caldavUser = ""
  @State var caldavPassword = ""
  @State var caldavTest: HealthResult?
  @State var notionTitleField = "Name"
  @State var notionStartField = "Datum"
  @State var notionEndField = ""
  @State var reminderLists: [ReminderListInfo] = []
  @State var remindersMessage: (ok: Bool, text: String)?
  @State var syncingReminders = false
  @State var notionTasksToken = ""
  @State var notionOAuthPaste = ""
  @State var notionTasksConnecting = false
  @State var notionTasksSyncing = false
  @State var notionTasksMessage: (ok: Bool, text: String)?
  @State var newMemory = ""
  @State var exportMessage: (ok: Bool, text: String)?
  @State var exporting = false
  @State var updateChecking = false
  @State var updateInstalling = false
  @State var updateMessage: (ok: Bool, text: String)?
  @State var mcpPath: String?
  @State var mcpTesting: String?
  @State var mcpTestResults: [String: String] = [:]
  @State var copied: String?
  @State var voices: [VoiceInfo] = []
  @State var page: SettingsPage = .general
  /// Suche über alle Seiten (Titel, Stichworte, Beschreibung).
  @State var settingsQuery = ""
  @State var shortcutNames: [String] = []
  @State var apps: [AppInfo] = []
  @State var appSearch = ""
  /// Geburtstag wie getippt (nur gültige Eingaben gehen in `form.birthday`).
  @State var birthdayDraft: String?
  /// Automatisch speichern: offene Änderung (Debounce) und Anzeige „Gespeichert“.
  @State var saveTask: Task<Void, Never>?
  @State var saveScheduled = false
  /// Ungültige Endpunkt-URL nach dem Bestätigen (rot unter dem Feld; wird nicht gespeichert).
  @State var urlError: String?
  @State var statusTask: Task<Void, Never>?
  @State var showAdvanced = false
  /// „Eigener Anbieter“ gewählt: keine Voreinstellung markieren, auch wenn die URL eine trifft.
  @State var customProvider = false
  /// Seite „Verbindungen“: Suchtext, aufgeklappter Bereich, Hermes-Status für die Zeile.
  @State var hubQuery = ""
  @State var hubOpen: String?
  @State var hermesInfo = HermesInfo()

  /// Gewünschte Seite übernehmen.
  private func applyRequestedPage() {
    guard layout != .embedded, let wanted = SettingsPage.requested else { return }
    page = wanted
    SettingsPage.requested = nil
  }
  /// Bestätigungen für Aktionen ohne Rückgängig: Auftrag stoppen, MCP-Server entfernen, Notion trennen.
  @State var pendingJob: Job?
  @State var pendingMcpId: String?
  @State var confirmNotionDisconnect = false
  @Environment(\.tabyNow) var nowEnv
  @Environment(\.tabySnapshot) var snapshot
  /// Höhe des scrollbaren Bereichs je Thema (Vorschauen dürfen höher sein).
  /// shortcut: 200 statt 220, damit die 4 Gruppenreihen der Themenleiste unter das 380-pt-Limit passen.
  /// shortcut: 176 statt 200, weil die Gruppe "Verbindungen" jetzt umbricht (+24 pt); bei mehr Platz wieder 200.
  var pageHeight: CGFloat = 200
  /// Zustand für die Datenschutz-Tabelle; nur Vorschau setzt ihn, sonst kommt er aus dem Modell.
  var privacyState: AppState?
  /// Nur Vorschau: Hermes-Zustand statt Dateien und Schlüsselbund.
  var hubPreview: HermesPreview?
  /// Eingebettet (Erweiterungen): Zeile, die von außen aufgeklappt werden soll (z. B. „hermes“).
  var hubRequest: Binding<String?>?

  /// `shortcuts`/`apps`: nur Vorschau (Snapshots laden keine Aufgaben); sonst kommen sie vom Kern.
  init(settings: TabySettings, sources: [CalendarSourceConfig], jobs: [Job], addKind: CalendarSourceKind? = nil,
       page: SettingsPage? = nil, shortcuts: [String] = [], apps: [AppInfo] = [],
       layout: SettingsLayout = .compact, privacyState: AppState? = nil,
       hubOpen: String? = nil, hubPreview: HermesPreview? = nil, hubRequest: Binding<String?>? = nil, hubQuery: String = "") {
    _hubQuery = State(initialValue: hubQuery)
    self.hubRequest = hubRequest
    self.settings = settings
    self.sources = sources
    self.jobs = jobs
    self.layout = layout
    self.privacyState = privacyState
    self.hubPreview = hubPreview
    _hubOpen = State(initialValue: hubOpen ?? hubRequest?.wrappedValue ?? (addKind != nil ? "cal-apple" : nil))
    if let hubPreview { _hermesInfo = State(initialValue: HermesInfo(found: hubPreview.found, connected: hubPreview.connected)) }
    _form = State(initialValue: settings)
    _base = State(initialValue: settings)
    _addKind = State(initialValue: addKind)
    _page = State(initialValue: page ?? (addKind != nil ? .connections : .general))
    _shortcutNames = State(initialValue: shortcuts)
    _apps = State(initialValue: apps)
  }

  /// Formular weicht von den gespeicherten Einstellungen ab (gespeichert wird automatisch).
  var dirty: Bool { !SettingsLogic.isEmpty(SettingsDraftSync.patch(base: base, target: form)) }

  var body: some View {
    Group {
      switch layout {
      case .window: windowLayout
      case .compact: compactLayout
      case .embedded: embeddedLayout
      }
    }
    .environment(\.tabyCardStyle, .plain)
    .calm(Theme.spring, value: status)
    .calm(Theme.spring, value: error)
    .calm(Theme.spring, value: addKind)
    .calm(Theme.spring, value: sources)
    .calm(Theme.spring, value: jobs)
    .onChange(of: settings) { _, s in
      // Neuer Stand von außen (Kern, anderer Ort): ohne offene Änderung übernehmen, sonst bleibt der Entwurf stehen
      // und `base` auch, damit nur die eigene Änderung gespeichert wird. Riskante Felder bleiben im Entwurf stehen.
      let r = SettingsDraftSync.external(form: form, base: base, new: s, pending: saveScheduled)
      form = r.form; base = r.base
    }
    .onChange(of: hubRequest?.wrappedValue) { _, row in
      if let row { withAnimation(Theme.spring) { hubOpen = row }; hubRequest?.wrappedValue = nil }
    }
    .onChange(of: form) { _, _ in scheduleSave() }
    .onAppear { applyRequestedPage() }
    .onReceive(NotificationCenter.default.publisher(for: SettingsPage.openNotification)) { _ in applyRequestedPage() }
    .onDisappear {
      // Fenster schließen: offene Änderungen, riskante Felder und der Schlüssel werden jetzt bestätigt.
      Task { await commitRisky(); await saveKeyNow() }
    }
    .task {
      if case .ok(let list) = await model.services.listShortcuts() { shortcutNames = list }
      apps = await model.services.installedApps()
    }
  }

  /// Eigenes Fenster: Seitenleiste mit allen Themen links, Inhalt rechts (Spalte mit 640 pt, zentriert).
  var windowLayout: some View {
    HStack(spacing: 0) {
      // Seitenleiste aus Zeilen statt List: eine List rendert in den Snapshots nicht.
      SettingsScroll {
        VStack(alignment: .leading, spacing: 18) {
          settingsSearchField
          if settingsQuery.trimmingCharacters(in: .whitespaces).isEmpty {
            ForEach(SettingsPage.sections, id: \.label) { section in
              VStack(alignment: .leading, spacing: 2) {
                RuhigCap(text: section.label).padding(.leading, 10).padding(.bottom, 2)
                ForEach(section.pages) { p in
                  SidebarRow(title: p.title, symbol: p.symbol, selected: page == p) {
                    withAnimation(Theme.snappy) { page = p }
                  }
                }
              }
            }
          } else {
            settingsSearchResults
          }
        }
        .padding(8)
      }
      .frame(width: 196, alignment: .top).frame(maxHeight: .infinity, alignment: .top)
      .overlay(alignment: .trailing) { Rectangle().fill(Theme.hairline).frame(width: 1) }
      VStack(alignment: .leading, spacing: 10) {
        // Der Seitentitel steht schon in der Seitenleiste: hier nur der Satz dazu und der Speicherstand.
        HStack(alignment: .top, spacing: 8) {
          Text(page.summary).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("\(page.title). \(page.summary)")
          Spacer(minLength: 0)
          savedNote
        }
        if let error { Banner(symbol: "exclamationmark.circle.fill", text: error, tint: Theme.warn) }
        SettingsScroll {
          VStack(alignment: .leading, spacing: 10) { pageContent }
            .id(page)
            .transition(.opacity)
            .padding(.bottom, 12)
        }
      }
      .frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading)
      .padding(28)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .frame(minWidth: 720, minHeight: 520)
  }

  /// Eingebettet in „Erweiterungen › Verbindungen“: nur die Verbindungsansicht, ohne Seitenleiste und ohne eigenen Kopf.
  var embeddedLayout: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 8) {
        Spacer(minLength: 0)
        savedNote
      }
      if let error { Banner(symbol: "exclamationmark.circle.fill", text: error, tint: Theme.warn) }
      pageContent
    }
  }

  var settingsSearchField: some View {
    RuhigField(placeholder: "Einstellungen durchsuchen", text: $settingsQuery, icon: "magnifyingglass", showsReturn: false) { EmptyView() }
  }

  /// Treffer der Suche; ein Klick öffnet die Seite. Das gefundene Stichwort steht vorn, die Seite dahinter.
  var settingsSearchResults: some View {
    let hits = SettingsPage.search(settingsQuery)
    return VStack(alignment: .leading, spacing: 2) {
      if hits.isEmpty {
        Text("Nichts gefunden").font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.leading, 10)
      }
      ForEach(hits, id: \.page) { h in
        SidebarRow(title: h.hit == h.page.title ? h.page.title : "\(h.hit) · \(h.page.title)", symbol: h.page.symbol,
                   selected: page == h.page) {
          withAnimation(Theme.snappy) { page = h.page }
        }
      }
    }
  }

  /// Kompakt in der Insel: Chip-Leiste oben, Bereich darunter; ganze Fenster öffnet der Knopf.
  var compactLayout: some View {
    VStack(alignment: .leading, spacing: 10) {
      PageHeader(title: "Einstellungen") {
        savedNote
        if let openWindow = model.onDetach, !snapshot {
          Button("Im Fenster öffnen") { openWindow(.settings) }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        }
      }
      if let error { Banner(symbol: "exclamationmark.circle.fill", text: error, tint: Theme.warn) }
      // Ein Menü statt Chip-Wolke: die Insel bleibt niedrig, alle Themen sind trotzdem da.
      settingsSearchField
      if settingsQuery.trimmingCharacters(in: .whitespaces).isEmpty { pageMenu } else { settingsSearchResults }
      CappedScroll(maxHeight: pageHeight) {
        VStack(alignment: .leading, spacing: 10) { pageContent }
          .id(page)
          .transition(.opacity)
      }
    }
  }

  var pageMenu: some View {
    let label = HStack(spacing: 6) {
      Image(systemName: page.symbol).font(.system(size: 11))
      Text(page.title).font(.system(size: 12, weight: .semibold))
      Image(systemName: "chevron.up.chevron.down").font(.system(size: 9))
    }
    .foregroundStyle(Theme.text)
    .padding(.horizontal, 10).padding(.vertical, 5)
    .background(Capsule().fill(Theme.surface2))
    return HStack(spacing: 0) {
      if snapshot {
        label
      } else {
        Menu {
          ForEach(SettingsPage.sections, id: \.label) { section in
            Section(section.label) {
              ForEach(section.pages) { p in
                Button { withAnimation(Theme.snappy) { page = p } } label: { Label(p.title, systemImage: p.symbol) }
              }
            }
          }
        } label: { label }
        .menuStyle(.borderlessButton)
        .fixedSize()
      }
      Spacer(minLength: 0)
    }
  }

  @ViewBuilder var savedNote: some View {
    if let error = model.state?.saveError {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        RuhigDot(kind: .warn)
        Text(error).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      }
      .transition(.opacity)
    } else if let status {
      RuhigMeta(text: status, dot: .accent)
        .transition(.opacity)
    }
  }

  @ViewBuilder var pageContent: some View {
    VStack(alignment: .leading, spacing: 10) {
      // Im eigenen Fenster steht der Untertitel schon unter dem Seitentitel.
      if layout == .compact {
        Text(page.summary)
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
      }
      switch page {
      case .general:
        appearanceSection
        lightSection
        generalSection
        chatsSection
        LicenseSection(trialStartedOn: $form.connections.trialStartedOn)
        BackupsCard(retentionDays: $form.backupRetentionDays)
        DiagnosticsCard()
      case .notch: notchSection
      case .model:
        if !settings.hasApiKey && !LlmConnection.isLocalEndpoint(settings.llmBaseUrl) { welcomeCard }
        modelSection
        usageSection
      case .agents: agentsSection
      case .tasks:
        TaskCategoriesCard(categories: $form.taskCategories)
        TodayAreasCard(show: $form.showAreasInToday, mode: $form.todayAreaMode, follows: $form.todayAreaFollowsFocus)
      case .rhythm:
        planningSection
        reminderLeadSection
        dayRhythmSection
        WorkHoursCard(hours: $form.workHours)
        FreeDaysCard(freeDays: $form.freeDays, categories: form.taskCategories, mailAccounts: mailAccountNames)
        focusEnvironmentSection
      case .assistant:
        voiceSection
        assistantSection
        memoryRemindSection
        memorySection
      case .privacy:
        privacyRouteBanner
        PrivacyCard(form: $form, state: privacyState ?? model.state ?? AppState(), onRevoke: commit)
        AuditCard(services: model.services, retentionDays: $form.auditRetentionDays)
      case .connections: connectionsSection
      case .music: musicSection
      case .network: networkSection
      case .connect:
        if layout != .embedded { exportSection }
        mcpSection
        externalServersSection
      case .jobs: jobsSection
      case .shortcuts: shortcutsSection
      case .updates: updateSection
      }
    }
    .overlay(alignment: .top) { if page == .general { chatDeleteOverlay } }
    .confirmationDialog("Auftrag stoppen?", isPresented: Binding(get: { pendingJob != nil }, set: { if !$0 { pendingJob = nil } }),
                        titleVisibility: .visible, presenting: pendingJob) { job in
      Button(job.enabled ? "Stoppen" : "Entfernen", role: .destructive) { cancelJob(job) }
      Button("Abbrechen", role: .cancel) {}
    } message: { job in
      Text("„\(job.name)“ wird nicht mehr ausgeführt. Rückgängig geht nicht.")
    }
    .confirmationDialog("Notion trennen?", isPresented: $confirmNotionDisconnect, titleVisibility: .visible) {
      Button("Trennen", role: .destructive) { disconnectNotion() }
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Lumi verliert den Zugang zu Notion. Die Aufgaben bleiben in Lumi; Notion-Quellen werden ausgeschaltet.")
    }
    .confirmationDialog("MCP-Server entfernen?", isPresented: Binding(get: { pendingMcpId != nil }, set: { if !$0 { pendingMcpId = nil } }),
                        titleVisibility: .visible) {
      Button("Entfernen", role: .destructive) { removeMCPServer() }
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Der Server wird aus der Liste entfernt. Die Programme selbst bleiben auf deinem Mac.")
    }
  }

  /// Schließt einen Dienst-Aufruf ab: Zustand neu laden, dann Erfolg oder Fehler anzeigen (jeder Knopf meldet sich).
  func done(_ error: String?, success: String = "Erledigt") async {
    notify(await ViewActions.finish(model, error, success: nil), success: success)
  }

  /// Flash nach einem Dienst-Aufruf: Fehler bleibt als Banner stehen, Erfolg verschwindet nach kurzer Zeit.
  func notify(_ failure: String?, success: String = "Erledigt") {
    if let failure {
      withAnimation(Theme.ease(0.32)) { error = failure }
      return
    }
    error = nil
    statusTask?.cancel()
    withAnimation(Theme.spring) { status = success }
    statusTask = Task {
      try? await Task.sleep(nanoseconds: 2_500_000_000)
      guard !Task.isCancelled else { return }
      withAnimation(Theme.spring) { status = nil }
    }
  }

  // MARK: Automatisch speichern

  /// Nach dem letzten Edit 0,6 s warten, dann sichere Felder speichern. Riskante Felder bleiben
  /// beim letzten bestätigten Wert, bis sie per Enter, Fokuswechsel oder Fenster schließen bestätigt sind.
  func scheduleSave() {
    saveTask?.cancel()
    guard dirty else { saveScheduled = false; return }
    saveScheduled = true
    saveTask = Task {
      try? await Task.sleep(nanoseconds: 600_000_000)
      guard !Task.isCancelled else { return }
      await persist(SettingsLogic.autosaveTarget(form: form, committed: settings))
    }
  }

  /// Bestätigt alle Felder: Enter, Fokus weg, Menüwahl, Fenster schließen, vor „Verbindung testen“.
  /// Eine ungültige URL wird nicht gespeichert; die übrigen Felder schon.
  func commitRisky() async {
    saveTask?.cancel()
    let r = SettingsLogic.commitTarget(form: form, committed: settings)
    urlError = r.urlError
    await persist(r.target)
  }

  /// Fasst `commitRisky` für Eingabefelder und Menüs zusammen (läuft als Task).
  func commit() { Task { await commitRisky() } }

  func persist(_ target: TabySettings) async {
    saveScheduled = false
    let patch = SettingsDraftSync.patch(base: base, target: target)
    guard !SettingsLogic.isEmpty(patch) else { return }
    // Scheitert das Speichern, bleibt der Stand gleich; der Kern meldet den Grund per Hinweis.
    let updated = await model.services.updateSettings(patch, apiKey: nil)
    base = SettingsDraftSync.saved(base: base, updated: updated, patch: patch)
    await model.refresh()
    if updated != settings && model.state?.saveError == nil { showSaved() }
  }

  /// Der API-Schlüssel geht nur bei Enter, Fokuswechsel, Fenster schließen oder vor dem Test – nie pro Tastendruck.
  func saveKey() { Task { await saveKeyNow() } }

  func saveKeyNow() async {
    let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { return }
    // Der Schlüssel bleibt im Feld, bis er gespeichert ist (hasApiKey nach dem Speichern).
    let updated = await model.services.updateSettings(SettingsPatch(), apiKey: key)
    await model.refresh()
    if updated.hasApiKey && model.state?.saveError == nil {
      apiKey = ""
      showSaved()
    }
  }

  func showSaved() {
    statusTask?.cancel()
    withAnimation(Theme.spring) { status = "Gespeichert" }
    statusTask = Task {
      try? await Task.sleep(nanoseconds: 1_800_000_000)
      guard !Task.isCancelled else { return }
      withAnimation(Theme.spring) { status = nil }
    }
  }
}
