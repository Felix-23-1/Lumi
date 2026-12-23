// Reiter "Chat": Modell-Kapsel, Verlauf (Nutzer rechts als graue Kapsel,
// Assistent links als Text, Aktionen als kleine graue Zeilen), Tipp-Punkte,
// Eingabekapsel mit rundem weißem Senden-Knopf, Abbrechen, Verlauf leeren.
import AppKit
import SwiftUI
import TabyCore

struct ChatView: View {
  let state: AppState
  @EnvironmentObject var model: AppModel
  @StateObject var chat: ChatController
  @ObservedObject var voice = VoiceChat.shared
  /// „Meeting zusammenfassen“: Lumi fragt hier, was Aufgaben sind (Karte unter dem Verlauf).
  @ObservedObject var meetingChat = MeetingChatSession.shared
  /// Verlaufsleiste: Suche, Menü, Umbenennen, Löschen (Bauplan O, Paket 5).
  @ObservedObject var history: ChatHistoryUI
  /// In den Vault sichern, Ordnerwahl, Konfliktfrage, Toast (Bauplan O, Pakete 6 und 7).
  @ObservedObject var saveUI: ChatSaveUI
  @State var expandedDocs: Set<String> = []
  @State var focusTick = 0
  @State var showMore = false
  /// Großes Fenster (Plan X): Leiste als Überlagerung offen, Abstand zum Ende des Verlaufs (für „Nach unten“), Verlauf unter den Kopf gescrollt.
  @State var railOpen = false
  @State var jumpDistance: CGFloat = 0
  @State var jumpShown = false
  /// Nur für Bilder: „Nach unten“ zeigen, auch wenn nichts gescrollt ist.
  var previewJump = false
  /// Nur für Bilder: vorbelegter Zustand der Seite „Erweiterungen“.
  var extensionsPreview: ExtensionsPreview?
  @State var scrolledTop = false
  @FocusState var inputFocused: Bool
  @Environment(\.tabyPageWidth) var pageWidth
  @Environment(\.tabyNow) var nowEnv
  @Environment(\.tabySnapshot) var snapshot
  @Environment(\.islandIdleStill) var idleStill
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  @Environment(\.lumiHandoff) var lumiHandoff
  @Environment(\.tabyDetached) var detached
  /// Nur für Snapshots: Fokusring zeigen (FocusState lässt sich dort nicht setzen).
  var previewFocus = false

  /// Graue Zeile „Vorlesen unterbrochen“ unter der abgeschnittenen Antwort.
  @ObservedObject var interruptNotice = SpeechInterruptNotice.shared
  /// Lumi spricht gerade (Vorlesen, Briefing, Gespräch): Die Pille zeigt dann „Unterbrechen“.
  var speakingNow: Bool { SpeechInterruptLogic.isSpeaking(state: state, voiceSpeaking: voice.speaking) }

  /// Lumi hört gerade zu (Diktat oder Gespräch, nicht beim Vorlesen/Antworten).
  var listeningNow: Bool {
    model.listening && !(voice.active && (voice.speaking || chat.thinking))
  }

  /// Figur ruht im Snapshot oder nach Ruhe der Insel; beim Antworten bleibt sie lebendig.
  static func mascotStill(snapshot: Bool, idleStill: Bool, thinking: Bool, listening: Bool = false) -> Bool {
    snapshot || (idleStill && !thinking && !listening)
  }
  /// Eigenes Fenster: der Verlauf füllt die Höhe statt der Insel-Deckelung.
  @Environment(\.tabyFillHeight) var fillHeight
  @Environment(\.tabyContentCap) var contentCap

  /// Nur für Snapshots: Zeile, die überfahren aussieht.
  var previewHover: String?
  /// Nur für Snapshots: das „…“ im Kopf zeigt sich gedrückt.
  var previewMenuButton = false
  /// Nur für Snapshots: Hermes eingerichtet (sonst aus Adresse und Schlüsselbund) und gewählter Eintrag der Befehlsliste.
  var previewHermesReady: Bool?
  var previewSlashSelected = 0
  @State var hermesKey = false
  /// Ergebnis von „Verbindung prüfen“ unter der Fehlerzeile (nur Anzeige).
  @State var hermesCheck: HermesCheckShown?
  @State var slashSelected = 0
  /// Eingabe, bei der die Befehlsliste mit Esc geschlossen wurde (Text bleibt); weiteres Tippen öffnet sie wieder.
  @State var slashDismissed: String?

  init(state: AppState, controller: ChatController? = nil, previewFocus: Bool = false, history: ChatHistoryUI? = nil,
       previewHover: String? = nil, save: ChatSaveUI? = nil, hermesReady: Bool? = nil, slashSelected: Int = 0,
       railOpen: Bool = false, jump: Bool = false, extensions: ExtensionsPreview? = nil) {
    self.state = state
    self.extensionsPreview = extensions
    _railOpen = State(initialValue: railOpen)
    self.previewJump = jump
    self.previewHermesReady = hermesReady
    self.previewSlashSelected = slashSelected
    self.previewFocus = previewFocus
    self.previewHover = previewHover
    _chat = StateObject(wrappedValue: controller ?? ChatController.shared)
    _history = ObservedObject(wrappedValue: history ?? ChatHistoryUI.shared)
    _saveUI = ObservedObject(wrappedValue: save ?? ChatSaveUI.shared)
  }

  // MARK: Chats (Bauplan O, Paket 5)

  var nowText: String { NowResolver.now(nowEnv) }
  var threads: [ChatThread] { state.chatThreads }
  var activeId: String { state.activeChatThreadId }
  var activeThread: ChatThread? { threads.first { $0.id == activeId } }
  /// Der aktive Chat hat noch keine Zeile: er entsteht mit der ersten Nachricht.
  var isNewChat: Bool { activeThread == nil }
  var noModel: Bool { ChatLogic.modelLabel(state.settings.llmModel) == "Kein Modell" }
  var inline: Bool { ChatHistoryLogic.isInline(pageWidth: pageWidth, detached: detached) }
  var sidebarOn: Bool { state.settings.chatHistorySidebar }
  /// Breit: Leiste neben dem Chat. Schmal: die Liste steht statt des Chats (Zurück über den Chat-Knopf).
  var showSidebar: Bool { sidebarOn && inline }
  var showListOnly: Bool { sidebarOn && !inline && history.narrowListOpen }
  /// Gehört die laufende Anzeige (Antwort, Tipp-Punkte, Fehler) zu diesem Chat?
  var ownsRun: Bool { chat.owns(activeId) }
  var thinkingHere: Bool { chat.thinking && ownsRun }
  /// Die Meeting-Sitzung steht nur im Chat zu ihrem Meeting; Wegwechseln lässt sie stehen („wartet auf dich“).
  var meetingHere: Bool { meetingChat.shows(in: activeId) }
  var waitingHere: [ChatController.Waiting] { chat.waiting.filter { $0.thread == activeId } }
  /// Der Chat, in dem Lumi rechnet, während dieser wartet.
  var waitOther: ChatThread? {
    if let t = ChatHistoryLogic.busyElsewhere(threads, active: activeId) { return t }
    guard chat.thinking, !ownsRun, !waitingHere.isEmpty else { return nil }
    return threads.first { $0.id == chat.turnThread }
  }
  var isHermesChat: Bool { activeThread?.kind == .hermes }
  /// `hermesKey` = Kern-Regel „Hermes bereit“ (erlaubte Adresse und Schlüssel), nicht nur „Schlüssel da“.
  var hermesReadyNow: Bool { previewHermesReady ?? (hermesKey && !state.settings.connections.hermesApiURL.trimmingCharacters(in: .whitespaces).isEmpty) }
  var slashContext: SlashMenuLogic.Context {
    SlashMenuLogic.Context(hermesReady: hermesReadyNow, inHermesChat: isHermesChat, isNewChat: isNewChat,
                           skills: SlashMenuLogic.skills(from: state.mods), teamReady: TaskTeamLogic.isActive(state))
  }
  /// Die Befehlsliste: offen, solange das Feld mit „/“ beginnt und kein Leerzeichen folgt (Esc schließt sie).
  var slashMenu: SlashMenuLogic.Menu? {
    guard slashDismissed != chat.input else { return nil }
    return SlashMenuLogic.menu(input: chat.input, slashContext, selected: snapshot ? previewSlashSelected : slashSelected)
  }
  var chatColumnWidth: CGFloat { showSidebar && !detached ? ChatHistoryLogic.chatWidth(pageWidth: pageWidth) : pageWidth }

  /// Beispiele im leeren Chat. Ein Tipp füllt nur das Eingabefeld und setzt den Cursor hinein; abgeschickt wird vom Nutzer.
  static let examplePrompts = [
    "Was steht heute an?",
    "Was steht diese Woche an?",
    "Habe ich heute Konflikte im Kalender?",
  ]
  /// Weitere Beispiele, sichtbar nach „Mehr Beispiele“.
  static let morePrompts = [
    "Verschieb alles Offene auf morgen",
    "Merk dir: Mittagspause von 12 bis 13 Uhr",
    "Neue Aufgabe: Angebot schreiben morgen 10 Uhr",
  ]

  static let bottomId = "chat-bottom"
  static let meetingId = "chat-meeting"

  /// Karten, die in diesem Chat entstanden sind (ohne Chat = Hauptchat).
  var pendingHere: [PendingConfirmation] { ConfirmationCards.visible(state.pendingConfirmations, in: activeId) }

  var display: [DisplayMessage] { displayFull.items }

  /// Die Zeilen des Verlaufs und je Zeile die Nachricht, aus der sie kam (-1 = nicht aus dem Verlauf: laufende Antwort, wartende Nachricht).
  var displayFull: (items: [DisplayMessage], sources: [Int]) {
    let base = ChatLogic.displaySourced(state.messages, rows: true, running: thinkingHere, pending: pendingHere,
                                        undoLabel: state.undoLabel, undone: chat.undone, hermesChat: isHermesChat, now: nowText)
    var d = base.items
    // Zeilen einer Runde, deren Antwort noch nicht fertig ist: hängen an der streamenden Antwort (oder stehen allein, wenn nichts mehr kommt).
    let trailing = isHermesChat ? nil : ChatLists.collect(state.messages, now: nowText).trailing
    if ownsRun, let p = chat.pendingUserText {
      // Im neuen Chat steht „/hermes“ nie in der Nachricht; im Hermes-Chat steht „/lumi“ nicht im Text.
      let shown = SlashMenuLogic.shownUserText(p, hermesChat: isHermesChat, isNewChat: isNewChat, hermesReady: hermesReadyNow)
      d.append(DisplayMessage(id: d.count, role: .user, text: shown.text, toLumi: shown.toLumi))
    }
    if ownsRun, let partial = chat.partialText, !partial.isEmpty {
      if isHermesChat, partial.hasPrefix(ChatLogic.hermesPrefix) {
        d.append(DisplayMessage(id: d.count, role: .assistant, text: String(partial.dropFirst(ChatLogic.hermesPrefix.count)), hermes: true))
      } else {
        d.append(DisplayMessage(id: d.count, role: .assistant, text: partial, lists: trailing, streaming: true, plain: partial.hasPrefix(ChatLogic.hermesPrefix)))
      }
    } else if let trailing, !thinkingHere {
      d.append(DisplayMessage(id: d.count, role: .assistant, text: "", lists: trailing))
    }
    // Eine Nachricht, die auf Lumi in einem anderen Chat wartet, steht schon hier (der Kern schickt sie später ab).
    for w in waitingHere { d.append(DisplayMessage(id: d.count, role: .user, text: w.text)) }
    if ownsRun { for n in chat.notices { d.append(DisplayMessage(id: d.count, role: .assistant, text: n, isAction: true)) } }
    if ownsRun, let q = chat.queued { d.append(DisplayMessage(id: d.count, role: .user, text: q, queued: true)) }
    return (d, base.sources + Array(repeating: -1, count: d.count - base.sources.count))
  }

  var body: some View {
    // Großes Fenster: eigenes Gerüst (eine Leiste, Lesespalte, Dock); die Insel bleibt, wie sie ist.
    if detached { windowBody } else { islandBody }
  }

  var islandBody: some View {
    ZStack(alignment: .topLeading) {
      if chat.extensionsTab != nil {
        // Seite „Erweiterungen“ statt des Chats; Eingabe und Verlauf bleiben im Controller.
        ExtensionsPage(state: state, chat: chat, preview: extensionsPreview)
      } else {
      VStack(alignment: .leading, spacing: 10) {
        header
        if showListOnly {
          ChatHistorySidebar(threads: threads, activeId: activeId, now: nowText, ui: history, previewHover: previewHover, full: true)
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
          HStack(alignment: .top, spacing: 0) {
            if showSidebar {
              ChatHistorySidebar(threads: threads, activeId: activeId, now: nowText, ui: history, previewHover: previewHover, height: columnHeight)
                .frame(maxHeight: fillHeight ? .infinity : nil, alignment: .top)
                .overlay(alignment: .trailing) { Rectangle().fill(Theme.hairline).frame(width: 1) }
              Spacer().frame(width: ChatHistoryLogic.gap)
            }
            chatColumn
              .environment(\.tabyPageWidth, chatColumnWidth)
              .environment(\.chatAreaDefs, state.settings.taskCategories)
          }
        }
      }
      }
      overlays
    }
    .coordinateSpace(name: "chatRoot")
    .animation(Theme.spring, value: showSidebar)
    .onAppear { history.noteVisible(threads, active: activeId) }
    .onChange(of: threads) { _, t in history.noteVisible(t, active: activeId) }
    .onChange(of: activeId) { _, a in history.noteVisible(threads, active: a) }
  }

  /// Höhe des Chat-Bereichs unter dem Kopf (Insel: Deckel der Insel; eigenes Fenster: so viel wie da ist).
  var columnHeight: CGFloat? { fillHeight ? nil : max(200, contentCap - 2 * Theme.pad - 48) }

  var chatColumn: some View {
    VStack(alignment: .leading, spacing: 10) {
      history_
      cardsItems
      // Die Eingabepille sitzt unten auf der Seite; die Nachrichten scrollen darüber.
      if !fillHeight { Spacer(minLength: 0) }
      noticeItems
      // Befehlsliste schwebt über der Eingabe statt sie aus dem sichtbaren Bereich zu schieben.
      inputRow
        .overlay(alignment: .bottomLeading) {
          if let menu = slashMenu {
            SlashMenuView(menu: menu, onPick: { pickSlash($0) }, onHover: { slashSelected = $0 }).padding(.bottom, 62)
          }
        }
        .zIndex(1)
    }
    .frame(minHeight: columnHeight, alignment: .top)
    .frame(maxHeight: fillHeight ? .infinity : nil, alignment: .top)
    .frame(maxWidth: .infinity, alignment: .leading)
    .animation(Theme.spring, value: display.count)
    .animation(Theme.spring, value: thinkingHere)
    .animation(Theme.spring, value: chat.error)
    .animation(Theme.spring, value: chat.step)
    .animation(Theme.spring, value: SlashMenuLogic.announcesHermesChat(input: chat.input, isNewChat: isNewChat, hermesReady: hermesReadyNow))
    .task(id: state.settings.connections.hermesApiURL + (state.settings.localOnly ? "|lokal" : "")) { await refreshHermesKey() }
    .onChange(of: chat.input.hasPrefix("/")) { _, on in if on { Task { await refreshHermesKey() } } }
    .onChange(of: chat.input) { _, _ in slashSelected = 0 }
    .background(alignment: .bottom) {
      ListenGlowView(listening: listeningNow, level: model.listenLevel, reduceMotion: reduceMotion, snapshot: snapshot)
    }
  }

  /// Karten zwischen Verlauf und Eingabe: Rückgängig, Rückfragen, Einwilligung, Nur-lokal, Bilder, Dateien (Insel und Fenster).
  @ViewBuilder var cardsItems: some View {
      if let label = model.undoBannerLabel, ViewSupportLogic.undoVisible(label) {
        UndoBanner(label: label).transition(.opacity)
      }
      if !pendingHere.isEmpty { ConfirmationCards(pending: pendingHere) }
      if chat.consentRetry != nil, ownsRun { consentCard }
      if state.settings.localOnly && !state.appleIntelligenceAvailable { localOnlyCard }
      if model.droppedFiles.contains(where: ImageEncoder.isImage) { imageStrip }
      if !model.droppedFiles.isEmpty { fileCard }
  }

  /// Hinweise direkt über der Eingabe: Wartezeile, „/hermes“-Hinweise (Insel und Fenster).
  @ViewBuilder var noticeItems: some View {
      if let other = waitOther {
        ChatWaitLine(text: ChatHistoryLogic.waitLine(other),
                     onCancelThere: chat.thinking ? { chat.cancel(model) } : nil,
                     onGo: { Task { await ChatThreadActions.switchTo(other.id, model: model) } })
          .transition(.opacity)
      }
      // Hinweis beim Tippen von „/hermes “ im neuen Chat: was gleich passiert.
      if SlashMenuLogic.announcesHermesChat(input: chat.input, isNewChat: isNewChat, hermesReady: hermesReadyNow) {
        HStack(spacing: 8) {
          RuhigDot(kind: .accent)
          Text(SlashMenuLogic.hermesAnnounce).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        .padding(.leading, 6).transition(.opacity)
      }
      // „/hermes “ in einem laufenden Chat (z. B. dem Hauptchat) ist nur ein Auftrag: ein Weg zum eigenen Hermes-Chat, mit demselben Text.
      if SlashMenuLogic.offersOwnHermesChat(input: chat.input, isNewChat: isNewChat, inHermesChat: isHermesChat, hermesReady: hermesReadyNow) {
        HStack(spacing: 8) {
          RuhigDot(kind: .accent)
          Text(SlashMenuLogic.hermesSingle).font(.system(size: 12)).foregroundStyle(Theme.secondary)
          Button(SlashMenuLogic.hermesOwnChatButton) { startOwnHermesChat() }
            .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
        }
        .padding(.leading, 6).transition(.opacity)
      }
  }

  // MARK: Menü und Dialoge

  @ViewBuilder var overlays: some View {
    if let m = history.menu, let t = threads.first(where: { $0.id == m.id }) {
      ChatScrim { history.menu = nil }.opacity(0.01)
      StopLockReader(center: model.stop) { locked in
        ChatMenuPalette(thread: t, saveState: ChatSaveLogic.state(vaultPath: state.settings.markdownVaultPath, locked: locked),
                        onPick: { pickMenu($0, t) }, onClose: { history.menu = nil })
      }
      .offset(x: max(0, min(m.anchor.x + 24, pageWidth - 290)), y: m.anchor.y + 2)
      .transition(.opacity)
    }
    if saveUI.request != nil, saveUI.choosing == nil, saveUI.conflict == nil {
      ChatScrim { saveUI.close() }
      StopLockReader(center: model.stop) { locked in
        ChatSaveDialog(ui: saveUI, state: ChatSaveLogic.state(vaultPath: state.settings.markdownVaultPath, locked: locked),
                       backupDays: state.settings.backupRetentionDays,
                       onChooseFolder: { Task { await saveUI.chooseFolder(.chat, current: saveUI.folder, model: model) } },
                       onToggleTools: { Task { await saveUI.refreshPreview(model: model) } },
                       onSave: { Task { await saveUI.save(model: model, chat: chat) } },
                       onSetupVault: { saveUI.close(); model.onOpenTab?(.settings) })
      }
      .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 36)
      .transition(.opacity)
    }
    if let target = saveUI.choosing, !target.isSetting {
      ChatScrim { saveUI.choosing = nil }
      StopLockReader(center: model.stop) { locked in
        ChatFolderPalette(ui: saveUI, title: folderTitle(target), defaultFolder: target == .chat ? ChatSaveLogic.chatFolder(state.settings) : ChatSaveLogic.documentFolder(state.settings),
                          locked: locked, onApply: { Task { await saveUI.applyFolder(model: model) } },
                          onCreate: { Task { await saveUI.createFolder(model: model) } })
      }
        .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 36)
        .transition(.opacity)
    }
    if saveUI.conflict != nil {
      ChatScrim { saveUI.conflict = nil }
      ChatConflictDialog(ui: saveUI) { Task { await saveUI.resolveConflict(model: model, chat: chat) } }
        .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 48)
        .transition(.opacity)
    }
    if history.backToast != nil {
      HermesBackToast(onUndo: { Task { await history.undoContinueNormal(model: model) } }, onClose: { history.dismissBackToast() })
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 18)
        .transition(.opacity.combined(with: .offset(y: 6)))
    }
    if let t = saveUI.toast {
      ChatSaveToast(toast: t, onOpen: { openToast(t) }, onReveal: { if let p = t.path { ChatSaveUI.reveal(p) } },
                    onUndo: { saveUI.undoSave(model: model) }, onClose: { saveUI.dismissToast() })
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 18)
        .transition(.opacity.combined(with: .offset(y: 6)))
    }
    if let req = history.delete {
      ChatScrim { history.cancelDelete() }
      ChatDeleteDialog(text: deleteText(req), ui: history) { Task { await history.confirmDelete(model: model, chat: chat) } }
        .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 48)
        .transition(.opacity)
    }
    if let r = saveUI.deleteResult {
      ChatScrim { saveUI.deleteResult = nil }
      ChatResultDialog(result: r) { saveUI.deleteResult = nil }
        .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 48)
        .transition(.opacity)
    }
    if let r = history.result {
      ChatScrim { history.result = nil }
      ChatResultDialog(result: r) { history.result = nil }
        .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 48)
        .transition(.opacity)
    }
    if let r = meetingChat.replaceRequest {
      ChatScrim { meetingChat.keepCurrent() }
      MeetingReplaceDialog(request: r, onKeep: { meetingChat.keepCurrent() }, onReplace: { meetingChat.confirmReplace(model: model) })
        .padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 48)
        .transition(.opacity)
    }
  }

  func deleteText(_ req: ChatDeleteRequest) -> ChatHistoryLogic.DeleteText {
    let vaultOn = !state.settings.markdownVaultPath.isEmpty
    switch req {
    case .one(let t): return ChatHistoryLogic.deleteText(t, backupDays: state.settings.backupRetentionDays, vaultOn: vaultOn)
    case .all(let chats, let messages):
      return ChatHistoryLogic.deleteAllText(count: chats, messages: messages, backupDays: state.settings.backupRetentionDays, vaultOn: vaultOn)
    }
  }

  func pickMenu(_ kind: ChatMenuPalette.Item.Kind, _ t: ChatThread) {
    switch kind {
    case .rename: history.startRename(t)
    case .continueNormal: Task { await history.continueNormal(t, model: model) }
    case .delete: history.askDelete(.one(t))
    case .clear:
      history.menu = nil
      Task { await chat.clear(model) }
    case .saveVault:
      history.menu = nil
      saveUI.open(t, model: model)
    case .saveFile:
      history.menu = nil
      Task { await saveUI.saveChatAsFile(t, model: model) }
    case .copy:
      history.menu = nil
      Task { await saveUI.copyChat(t.id, model: model) }
    }
  }

  func folderTitle(_ target: ChatSaveUI.Target) -> String {
    switch target {
    case .chat: return "„\(ChatHistoryLogic.shortTitle(saveUI.request?.title ?? "", limit: 40))“"
    case .document(let id): return "„\(ChatHistoryLogic.shortTitle(state.chatDocuments.first { $0.id == id }?.title ?? "Dokument", limit: 40))“"
    case .settingChat, .settingDocument: return ""
    }
  }

  func openToast(_ t: ChatSaveUI.Toast) {
    if let p = t.path { ChatSaveUI.openFile(p) }
    else if let id = t.noteId { model.show(ShowTarget(kind: .note, id: id, title: "Notiz")) }
  }

  var vaultAbsolute: (String) -> String { { ChatSaveLogic.absolute(vault: state.settings.markdownVaultPath, relative: $0) } }

  /// Fehler im Verlauf, dort wo die Antwort käme: ein Satz in Lumis Worten, Nochmal versuchen, Einstellungen, Schließen.
  func errorLine(_ err: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(err)
          .font(.system(size: 13)).foregroundStyle(Theme.text)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button { withAnimation(Theme.snappy) { chat.dismissError() } } label: { Image(systemName: "xmark") }
          .buttonStyle(RoundIconButtonStyle(size: 22))
          .accessibilityLabel("Hinweis schließen")
      }
      HStack(spacing: 8) {
        if chat.canRetry {
          Button("Nochmal versuchen") { chat.retry(model) }
            .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        }
        if noModel {
          noModelButtons
        } else {
          Button("Einstellungen öffnen") { model.onOpenTab?(.settings) }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        }
      }
      if noModel {
        Text(ChatLogic.noModelHelp).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.trailing, 30)
  }

  /// Ohne Modell: Apple Intelligence mit einem Klick (wenn der Mac es kann) oder ein Modell wählen. Beides ändert nur Einstellungen, nichts sonst.
  @ViewBuilder var noModelButtons: some View {
    HStack(spacing: 10) {
      if state.appleIntelligenceAvailable {
        Button("Apple Intelligence nutzen") {
          Task {
            let apple = TabySettings.appleIntelligenceModel
            _ = await model.services.updateSettings(SettingsPatch(llmModel: apple, briefingModel: apple), apiKey: nil)
            await model.refresh()
            chat.dismissError()
          }
        }
        .buttonStyle(RuhigLinkStyle(muted: true))
        .accessibilityHint("Stellt Chat und Briefing auf das Modell um, das auf diesem Mac läuft")
      }
      Spacer(minLength: 0)
      Button("Modell wählen") { model.onOpenTab?(.settings) }
        .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
    }
  }

  /// Einwilligung für das Cloud-Modell: vor dem ersten Senden fragen, der Text wartet.
  var consentCard: some View {
    let host = PrivacyLogic.host(state.settings.llmBaseUrl)
    let target = LlmProviders.preset(forBaseUrl: state.settings.llmBaseUrl).map { "\($0.name) (\(host))" } ?? host
    return VStack(alignment: .leading, spacing: 8) {
      Text("Lumi schickt deine Chat-Nachrichten und dazu Aufgaben/Termine an \(target). Einverstanden?")
        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 6) {
        Button("Einverstanden") { chat.consent(model, localOnly: false, now: NowResolver.now(nowEnv)) }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        Button("Nur lokal nutzen") { chat.consent(model, localOnly: true, now: NowResolver.now(nowEnv)) }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      }
    }
    .tabyCard()
    .transition(.move(edge: .bottom).combined(with: .opacity))
  }

  /// Kleine Vorschau der Bilder über dem Eingabefeld (Fenster: 52 pt); × nimmt ein Bild wieder heraus.
  var thumb: CGFloat { detached ? 52 : 48 }

  var imageStrip: some View {
    HStack(spacing: 8) {
      ForEach(model.droppedFiles.filter(ImageEncoder.isImage), id: \.self) { path in
        ZStack(alignment: .topTrailing) {
          if let img = NSImage(contentsOfFile: path) {
            Image(nsImage: img).resizable().scaledToFill().frame(width: thumb, height: thumb)
              .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
          } else {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(detached ? Theme.surface3 : Theme.capsule).frame(width: thumb, height: thumb)
              .overlay { if detached { Image(systemName: "photo").font(.system(size: 18)).foregroundStyle(Theme.tertiary) } }
          }
          Button { Self.discardPasted([path]); model.droppedFiles.removeAll { $0 == path } } label: { Image(systemName: "xmark") }
            .buttonStyle(RoundIconButtonStyle(size: 18))
            .offset(x: 6, y: -6)
            .accessibilityLabel("Bild entfernen")
        }
      }
      Spacer(minLength: 0)
    }
    .padding(.top, 6)
  }

  /// Abgelegte Dateien: Lumi fragt, was damit passieren soll. Eigene Bitte geht über das Eingabefeld.
  var fileCard: some View {
    let names = model.droppedFiles.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
    let events = Array((state.overview.eventsToday + state.overview.eventsUpcoming).prefix(8))
    return VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "doc.text").foregroundStyle(Theme.secondary)
        Text("„\(names)“ – was soll ich damit machen?")
          .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button { Self.discardPasted(model.droppedFiles); model.droppedFiles = [] } label: { Image(systemName: "xmark") }
          .buttonStyle(RoundIconButtonStyle(size: 22))
          .accessibilityLabel("Dateien verwerfen")
      }
      WrapLayout(spacing: 4) {
        Button("Zusammenfassen") {
          chat.ask("Fasse sie in 2–4 Sätzen zusammen. Wenn darin klare Aufgaben, Fristen oder Termine stehen, lege sie an und sag, was du angelegt hast.", model)
        }
        Button("Als Notiz") { Task { await model.saveDroppedFilesAsNotes(titlePrefix: nil) } }
        if ObsidianLogic.isConnected(state) {
          Button("In Obsidian") { Task { await ObsidianActions.saveDroppedFiles(model) } }
        }
        if !events.isEmpty {
          // Snapshots: das Menü rendert als gelbes Verbotsschild, dort steht ein Knopf mit demselben Text.
          if snapshot {
            Button("Zu Termin") {}
          } else {
            Menu("Zu Termin") {
              ForEach(events, id: \.id) { e in
                Button(e.title) { Task { await model.saveDroppedFilesAsNotes(titlePrefix: e.title) } }
              }
            }
            .menuStyle(.borderlessButton).fixedSize()
          }
        }
        Button("Mail-Entwurf") {
          chat.ask("Schreib daraus einen kurzen Mail-Entwurf mit draft_mail (nur Entwurf, nichts senden). Fehlt der Empfänger, frag mich danach.", model)
        }
        Button("Aufgaben daraus") {
          chat.ask("Lege für jede klare Aufgabe oder Frist darin eine Aufgabe an und nenne sie kurz.", model)
        }
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      Text("Oder schreib unten, was ich damit tun soll.")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
    }
    .tabyCard()
    .transition(.move(edge: .bottom).combined(with: .opacity))
  }

  /// Nur-lokal ohne Apple Intelligence: Lumi kann nicht antworten, der Knopf führt zum Datenschutz.
  var localOnlyCard: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Nur-lokal-Modus – kein Modell verfügbar")
        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text)
      Button("Datenschutz-Einstellungen öffnen") {
        SettingsPage.requested = .privacy
        model.onDetach?(.settings)
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
    }
    .tabyCard()
  }

  /// Kopf des Chats: Name und Zeile darunter links; rechts Abbrechen, Anhalten und die drei stillen Knöpfe (Verlauf ⌘⇧H,
  /// Neuer Chat ⌘N, „…“ zu diesem Chat).
  var header: some View {
    let badge = ChatLogic.connectionBadge(model: state.settings.llmModel, baseUrl: state.settings.llmBaseUrl,
                                          localOnly: state.settings.localOnly)
    let title = ChatHistoryLogic.headerTitle(activeThread, isNew: isNewChat)
    let problem = chat.error != nil || !state.settings.hasApiKey
    return HStack(alignment: .center, spacing: 8) {
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
        HStack(spacing: 6) {
          if problem { StatusDot(color: Theme.warn) }
          Text(ChatHistoryLogic.subtitle(activeThread, isNew: isNewChat, now: nowText, noModel: noModel))
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        }
      }
      .help("\(ChatLogic.modelLabel(state.settings.llmModel)) · \(badge.text)")
      .accessibilityElement(children: .combine)
      .accessibilityLabel("\(title), Modell: \(ChatLogic.modelLabel(state.settings.llmModel)), \(badge.text)")
      Spacer(minLength: 8)
      // Ruhige Meta-Zeile: Modell · Verbindung in t3; bei geöffnetem Verlauf nur noch als Hinweis am Titel (Platz).
      if !showSidebar && !showListOnly {
        // Passt der Text nicht ganz neben die Knöpfe, entfällt er (steht weiter in der Hilfe am Titel) statt auf ein Zeichen zu schrumpfen.
        ViewThatFits(in: .horizontal) {
          Text("\(ChatLogic.modelLabel(state.settings.llmModel)) · \(badge.text)")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).fixedSize()
          Color.clear.frame(width: 0, height: 0)
        }
        .layoutPriority(-1)
      }
      if thinkingHere {
        Button("Abbrechen") { chat.cancel(model) }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          .keyboardShortcut(.escape, modifiers: [])
          .transition(.opacity)
      }
      StopButton(center: model.stop)
      Button { toggleSidebar() } label: { Image(systemName: "sidebar.left") }
        .buttonStyle(RoundIconButtonStyle(size: 28, tint: sidebarOn ? Theme.text : Theme.secondary))
        .background(Circle().fill(sidebarOn ? Theme.surface3 : .clear))
        .keyboardShortcut("h", modifiers: [.command, .shift])
        .help(sidebarOn ? "Verlauf ausblenden (⌘⇧H)" : "Verlauf einblenden (⌘⇧H)")
        .accessibilityLabel(sidebarOn ? "Verlauf ausblenden" : "Verlauf einblenden")
      Button { Task { await ChatThreadActions.newChat(model: model) } } label: { Image(systemName: "plus") }
        .buttonStyle(RoundIconButtonStyle(size: 28))
        .keyboardShortcut("n", modifiers: .command)
        .help("Neuer Chat (⌘N)")
        .accessibilityLabel("Neuer Chat")
      Button { chat.open(extensions: .skills) } label: { Image(systemName: "puzzlepiece.extension") }
        .buttonStyle(RoundIconButtonStyle(size: 28))
        .help("Erweiterungen")
        .accessibilityLabel("Erweiterungen")
        .accessibilityHint("Öffnet Skills, Verbindungen und Mods")
      Button { if let t = activeThread { history.menu = .init(id: t.id, anchor: CGPoint(x: max(0, pageWidth - 290), y: 40)) } } label: { Image(systemName: "ellipsis") }
        .buttonStyle(RoundIconButtonStyle(size: 28))
        .disabled(activeThread == nil)
        .help("Mehr zu diesem Chat")
        .accessibilityLabel("Mehr zu diesem Chat")
    }
  }

  /// Breit: Leiste ein/aus (gemerkt in den Einstellungen). Schmal: die Liste öffnet an Stelle des Chats.
  func toggleSidebar() {
    if inline { Task { await ChatThreadActions.setSidebar(!sidebarOn, model: model) } }
    else { history.narrowListOpen.toggle() }
  }

  var history_: some View {
    ScrollViewReader { proxy in
      CappedScroll(maxHeight: 252) {
        VStack(alignment: .leading, spacing: 8) {
          if display.isEmpty && !thinkingHere && !meetingHere {
            VStack(alignment: .leading, spacing: 6) {
              // Die Figur begrüßt groß; ab der ersten Nachricht sitzt sie klein in der Eingabe.
              HStack(spacing: 12) {
                LumiFigure(mood: chat.error != nil && ownsRun ? .error : .idle, size: 56, waving: !snapshot, time: snapshot ? 0 : nil)
                Text(activeThread?.kind == .main || (isNewChat && threads.count <= 1) ? "Woran arbeiten wir?" : "Neuer Chat. Frag Lumi, was du willst.")
                  .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
              }
              .padding(.bottom, 4)
              if isNewChat && threads.count > 1 {
                Text("Der Chat erscheint im Verlauf, sobald du etwas schreibst.")
                  .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                  .fixedSize(horizontal: false, vertical: true)
              }
              if ChatLogic.modelLabel(state.settings.llmModel) == "Kein Modell" {
                Text("Lumi braucht einen KI-Zugang, z. B. OpenRouter oder Apple Intelligence.")
                  .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                  .fixedSize(horizontal: false, vertical: true)
                noModelButtons
              }
              Text("Zum Beispiel:")
                .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
              ForEach(Self.examplePrompts, id: \.self) { prompt in
                exampleRow(prompt)
              }
              if showMore {
                ForEach(Self.morePrompts, id: \.self) { prompt in
                  exampleRow(prompt).transition(.opacity)
                }
              } else {
                Button("Mehr Beispiele") { withAnimation(Theme.spring) { showMore = true } }
                  .buttonStyle(.plain)
                  .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
                  .frame(minHeight: 28, alignment: .leading)
                  .contentShape(Rectangle())
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          if ChatHermesLogic.showBanner(hermesChat: isHermesChat, display: display) { hermesBanner }
          let all = display
          ForEach(Array(all.enumerated()), id: \.element.id) { i, m in
            bubble(m, index: i, all: all).id(m.id)
              .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
          }
          // Nach „Rückgängig“ (Datei im Papierkorb) gibt es nichts mehr zu öffnen: die Zeile bleibt dann weg.
          if let saved = activeThread?.savedPath, snapshot || FileManager.default.fileExists(atPath: vaultAbsolute(saved)) {
            ChatSavedLine(path: saved, onOpen: { ChatSaveUI.openFile(vaultAbsolute(saved)) }, onReveal: { ChatSaveUI.reveal(vaultAbsolute(saved)) })
          }
          if meetingHere {
            MeetingChatCard(session: meetingChat).id(Self.meetingId).transition(.opacity)
          }
          if thinkingHere && waitOther == nil && chat.partialText == nil && !(display.last { !$0.queued }?.row.map { $0.phase == .running || $0.phase == .waiting } ?? false) {
            HStack(spacing: 8) {
              if isHermesChat { RuhigDot(kind: .accent) } else { TypingDots() }
              Text(isHermesChat ? ChatHermesLogic.workingText : (chat.step ?? ChatStep.thinking))
                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                .contentTransition(.opacity)
            }
            .id("thinking").transition(.opacity)
          }
          if let err = chat.error, ownsRun {
            errorLine(err).id("error").transition(.opacity)
          }
          Color.clear.frame(height: 1).id(Self.bottomId)
        }
        .padding(.vertical, 2)
      }
      .defaultScrollAnchor(.bottom)
      .onChange(of: display.count) { _, _ in scrollToEnd(proxy) }
      .onChange(of: thinkingHere) { _, _ in scrollToEnd(proxy) }
      .onChange(of: activeId) { _, _ in scrollToEnd(proxy, animated: false) }
      // Neue Vorschlagsliste: oben anfangen zu lesen, nicht bei den Knöpfen.
      .onChange(of: meetingChat.phase) { _, _ in withAnimation(Theme.spring) { proxy.scrollTo(Self.meetingId, anchor: .top) } }
      .onChange(of: chat.partialText) { _, _ in scrollToEnd(proxy, animated: false) }
      .onAppear { DispatchQueue.main.async { scrollToEnd(proxy, animated: false) } }
    }
    .frame(maxHeight: fillHeight ? .infinity : nil, alignment: .top)
  }

  /// Vorschlag als Chip: ein Tipp setzt den Text ins Eingabefeld, abgeschickt wird vom Nutzer.
  func exampleRow(_ prompt: String) -> some View {
    Button { chat.input = prompt; focusTick += 1 } label: { Text(prompt) }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      .accessibilityHint("Setzt den Text ins Eingabefeld")
  }

  func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool = true) {
    // Immer der Anker unter der letzten Zeile – auch beim Streamen, wo es keine Tipp-Punkte gibt.
    if animated {
      withAnimation(Theme.spring) { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
    } else {
      proxy.scrollTo(Self.bottomId, anchor: .bottom)
    }
  }

  @ViewBuilder func bubble(_ m: DisplayMessage, index: Int = -1, all: [DisplayMessage] = []) -> some View {
    if let line = ChatHermesLogic.failureLine(in: all, at: index, hermesChat: isHermesChat) {
      hermesFailure(line, actions: ChatHermesLogic.showActions(in: all, at: index, busy: thinkingHere, cardsWaiting: !pendingHere.isEmpty))
    } else if m.queued {
      QueuedMessageView(text: m.text, pageWidth: pageWidth) { chat.withdrawQueued() }
    } else if let row = m.row {
      ToolRowView(row: row, onUndo: { Task { await chat.undoRow(row.id, model) } },
                  onRetry: { chat.retryRow(row, model) }, onCancel: { chat.cancel(model) })
        .padding(.vertical, -3)
    } else if let skill = m.skill {
      SkillCreatedCard(card: skill)
    } else if let docId = m.document {
      documentCard(docId)
    } else if let target = m.show {
      HStack(spacing: 8) {
        Image(systemName: ChatLogic.showSymbol(target.kind))
          .font(.system(size: 10, weight: .semibold))
          .frame(width: 14)
        Text(m.text).font(.system(size: 12)).lineLimit(1)
        Button(target.kind == .agentRun ? "Im Agenten ansehen" : "Öffnen") { model.show(target) }
          .buttonStyle(RuhigLinkStyle())
          .accessibilityLabel(target.kind == .agentRun ? "\(target.title) im Agenten ansehen" : "\(target.title) öffnen")
      }
      .foregroundStyle(Theme.secondary)
      .padding(.leading, 2)
    } else if m.isAction {
      HStack(spacing: 5) {
        Image(systemName: m.isFailure ? "xmark.circle" : "checkmark.circle")
          .font(.system(size: 10, weight: .semibold))
        Text(m.text).font(.system(size: 12)).lineLimit(2)
      }
      .foregroundStyle(m.isFailure ? Theme.red.opacity(0.85) : Theme.secondary)
      .padding(.leading, 2)
    } else if m.role == .user {
      // Nutzer: s2, Radius 14, rechts, höchstens 70 % der Breite.
      VStack(alignment: .trailing, spacing: 3) {
        if m.toLumi { Text(ChatHermesLogic.toLumiHint).font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.trailing, 4) }
      HStack {
        Spacer(minLength: 0)
        Text(m.text)
          .font(.system(size: 13))
          .foregroundStyle(Theme.text)
          .textSelection(.enabled)
          .padding(.horizontal, 14)
          .padding(.vertical, 8)
          .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface2))
          .frame(maxWidth: pageWidth * 0.7, alignment: .trailing)
      }
      }
    } else if m.hermes {
      // Hermes-Antwort im Hermes-Chat: schlichte Nachricht, Scheibe und kleiner Name als Absender, kein Kasten.
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 6) {
          HermesMark(size: 22)
          Text("Hermes").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.tertiary)
        }
        Text(m.text)
          .font(.system(size: 13)).foregroundStyle(Theme.text).lineSpacing(2)
          .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
          .padding(.leading, 28)
      }
      .padding(.trailing, 30)
    } else {
      // Lumi: Text ohne Sprechblase und ohne Figur – die Figur sitzt nur in der Eingabe.
      VStack(alignment: .leading, spacing: 8) {
        if m.plain {
          Text(m.text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.text)
            .lineSpacing(2)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        } else {
          ChatAnswerView(text: m.text, rows: m.lists, streaming: m.streaming)
        }
        if let line = interruptNotice.line(for: m.text), !speakingNow {
          Text(line).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
        // „/hermes“ ohne Einrichtung: der Weg dorthin ist ein Knopf (der Chat bleibt ein normaler Chat).
        if m.text == HermesChatRules.notSetUp {
          Button("Hermes einrichten") { chat.open(extensions: .connections, row: "hermes") }
            .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        }
      }
      .padding(.trailing, 30)
    }
  }

  /// Karte zu einem Dokument aus dem Chat; gibt es das Dokument nicht mehr, steht nur die leise Zeile.
  @ViewBuilder func documentCard(_ id: String) -> some View {
    if let doc = state.chatDocuments.first(where: { $0.id == id }) {
      StopLockReader(center: model.stop) { locked in
        ChatDocumentCard(doc: doc, state: ChatSaveLogic.state(vaultPath: state.settings.markdownVaultPath, locked: locked),
                         noteExists: doc.noteId.map { nid in state.notes.contains { $0.id == nid } } ?? false,
                         vaultRoot: state.settings.markdownVaultPath, expanded: expandedDocs.contains(id),
                         onToggle: { if expandedDocs.contains(id) { expandedDocs.remove(id) } else { expandedDocs.insert(id) } },
                         onVault: { choose in
                           if choose { Task { await saveUI.chooseFolder(.document(id), current: ChatSaveLogic.documentFolder(state.settings), model: model) } }
                           else { Task { await saveUI.saveDocumentToVault(id, folder: nil, mode: .ask, model: model) } }
                         },
                         onNotes: { Task { await saveUI.saveDocumentToNotes(id, mode: .ask, model: model) } },
                         onCopy: { Task { await saveUI.copyDocument(id, model: model) } },
                         onFile: { Task { await saveUI.saveDocumentAsFile(id, title: doc.title, model: model) } },
                         onOpenNote: { if let nid = doc.noteId { model.show(ShowTarget(kind: .note, id: nid, title: doc.title)) } },
                         onOpenFile: { ChatSaveUI.openFile($0) },
                         onSetupVault: { model.onOpenTab?(.settings) })
      }
    } else {
      HStack(spacing: 5) {
        Image(systemName: "doc.text").font(.system(size: 10, weight: .semibold))
        Text("Dokument angelegt").font(.system(size: 12))
      }
      .foregroundStyle(Theme.secondary).padding(.leading, 2)
    }
  }

  /// Hermes-Fehler (Mockup 6c): der Satz als Werkzeugzeile in Warnfarbe, darunter „Nachricht bleibt erhalten.“ mit zwei stillen Links.
  func hermesFailure(_ line: String, actions: Bool) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Image(systemName: "xmark.circle").font(.system(size: 10, weight: .semibold)).frame(width: 18)
        Text(line).font(.system(size: 12)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
      }
      .foregroundStyle(Theme.warn)
      if actions {
        WrapLayout(spacing: 2) {
          if let c = hermesCheck, c != .checking {
            Text(c.text).font(.system(size: 12)).foregroundStyle(c.failed ? Theme.warn : Theme.tertiary).padding(.leading, 6)
          } else {
            Text(ChatHermesLogic.keptText).font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.leading, 6)
          }
          Button(ChatHermesLogic.resendText) { hermesCheck = nil; chat.resendHermes(model) }
            .buttonStyle(RuhigLinkStyle())
          if hermesCheck == .checking {
            Text(ChatHermesLogic.checkingText).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.tertiary).padding(.horizontal, 6)
          } else {
            Button(ChatHermesLogic.checkText) { Task { await checkHermesConnection() } }
              .buttonStyle(RuhigLinkStyle(muted: true))
          }
        }
        .padding(.leading, 12)
      }
    }
    .padding(.leading, 2)
  }

  func checkHermesConnection() async {
    hermesCheck = .checking
    switch await model.services.checkHermes() {
    case .notSetUp:
      hermesCheck = nil
      chat.open(extensions: .connections, row: "hermes")
    case let r:
      hermesCheck = ChatHermesLogic.checkLine(r).map { .result($0.text, failed: $0.failed) }
    }
  }

  /// Hinweisblock oben im frischen Hermes-Chat (Leiste wie bei Notaus); scrollt mit weg und wird nicht gespeichert.
  var hermesBanner: some View {
    HStack(alignment: .top, spacing: 10) {
      HermesMark(size: 22)
      VStack(alignment: .leading, spacing: 4) {
        Text(ChatHermesLogic.bannerTitle).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
        (Text(ChatHermesLogic.bannerBody + " ") + Text(ChatHermesLogic.bannerCommand).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
          + Text(" " + ChatHermesLogic.bannerBodyTail))
          .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        if let t = activeThread {
          Button(ChatHermesLogic.continueNormal) { Task { await history.continueNormal(t, model: model) } }.buttonStyle(RuhigLinkStyle())
        }
      }
    }
    .padding(.vertical, 8)
    .accessibilityElement(children: .contain)
  }

  /// Auswahl in der Befehlsliste: einfügen (nie senden) oder, ohne Hermes-Einrichtung, die Einstellungen öffnen.
  func pickSlash(_ e: SlashMenuLogic.Entry) {
    switch SlashMenuLogic.pick(e) {
    case .insert(let text): chat.input = text; focusTick += 1
    case .openSettings: chat.open(extensions: .connections, row: "hermes")
    case .openExtensions: chat.open(extensions: .skills)
    }
  }

  /// Der getippte Text zieht in einen neuen Chat um; abgeschickt wird erst dort (der erste Satz „/hermes …“ macht ihn zum Hermes-Chat).
  func startOwnHermesChat() {
    let text = chat.input
    chat.input = ""
    Task {
      await ChatThreadActions.newChat(model: model, chat: chat)
      chat.input = text; focusTick += 1
    }
  }

  func refreshHermesKey() async {
    let has = await model.services.hermesIsReady()
    if has != hermesKey { hermesKey = has }
  }

  /// Eingabe als Pille (Spec 7): 54 hoch, Kugel 32, Platzhalter, ⏎-Kapsel, Diktat, Gespräch und runder Senden-Knopf (28).
  var inputRow: some View {
    HStack(spacing: 10) {
      // Live figure (gaze, breathing, "denkt" while answering) instead of the static orb, per spec section 7.
      if isHermesChat {
        // Hermes-Chat: das Hermes-Zeichen (schwarze Scheibe) statt der Kugel; die Kugel bleibt Lumi.
        HermesMark(size: 32)
      } else if lumiHandoff {
        // In der Insel wohnt Lumi in einer eigenen Ebene und fliegt hierher; die Pille hält nur den Platz frei.
        Color.clear.frame(width: 32, height: 32)
          .background(GeometryReader { g in Color.clear.preference(key: LumiPillFrameKey.self, value: g.frame(in: .named("lumiIsland"))) })
      } else {
        if !(display.isEmpty && !thinkingHere) {
          LumiFigure(mood: chat.error != nil && ownsRun ? .error : thinkingHere ? .thinking : .idle, size: 32,
                     time: snapshot ? 0 : nil)
        }
      }
      ZStack(alignment: .leading) {
        if chat.input.isEmpty && speakingNow && !listeningNow {
          HStack(spacing: 8) {
            SpeakingBars(still: snapshot)
            Text(SpeechInterruptLogic.pillText)
          }
          .foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.85).allowsHitTesting(false)
          .accessibilityLabel("Lumi spricht")
        } else if chat.input.isEmpty && !(listeningNow && !model.transcript.isEmpty) {
          Text(SlashMenuLogic.placeholder(
                 hermesChat: isHermesChat, locked: model.stop.locked, queued: thinkingHere || waitOther != nil, lockedText: StopLogic.chatPlaceholder,
                 other: meetingChat.listOpen(in: activeId) ? "Antworte Lumi … z. B. „Aufgabe 2 lieber Dienstag“"
                   : display.isEmpty ? "Frag Lumi ..." : "Weiterschreiben ..."))
            .foregroundStyle(Theme.tertiary).lineLimit(1).allowsHitTesting(false)
        }
        if listeningNow && !model.transcript.isEmpty {
          // Live-Diktat: getippter Text, danach die gehörten Wörter (Zwischenstand t2, endgültig weiß).
          let p = LiveText.parts(typed: chat.input, heard: model.transcript)
          (Text(p.head) + Text(p.live).foregroundStyle(model.transcriptFinal ? Theme.text : Theme.secondary))
            .lineLimit(6).frame(maxWidth: .infinity, alignment: .leading)
        } else if snapshot {
          Text(chat.input).lineLimit(6).frame(maxWidth: .infinity, alignment: .leading)
        } else {
          TextField("", text: $chat.input, axis: .vertical).lineLimit(1...6).textFieldStyle(.plain).focused($inputFocused)
            .disabled(model.stop.locked)
            .onKeyPress(phases: .down) { slashKey($0) }
        }
      }
      .font(.system(size: 14))
      .foregroundStyle(Theme.text)
      if speakingNow {
        InterruptButton { SpeechInterrupt.stop(model) }.transition(.opacity)
      }
      // Großes Fenster: Büroklammer öffnet den Dateidialog (Bilder und Dateien, gleiche Grenzen wie Ziehen und Einfügen).
      if detached {
        Button { attachFiles() } label: { Image(systemName: "paperclip") }
          .buttonStyle(RoundIconButtonStyle(size: 26, tint: Theme.secondary))
          .disabled(model.stop.locked)
          .help("Datei oder Bild anhängen")
          .accessibilityLabel("Datei oder Bild anhängen")
      }
      // Diktat: Text landet im Eingabefeld, abgeschickt wird erst mit Senden.
      Button {
        Task {
          if model.listening {
            await model.stopListening(submit: false)
            if let draft = model.captureDraft {
              chat.input = chat.input.isEmpty ? draft : chat.input + " " + draft
              chat.dictated = true
              model.captureDraft = nil
            }
            focusTick += 1
          } else {
            await model.startListening()
          }
        }
      } label: { Image(systemName: model.listening ? "waveform" : "mic.fill") }
        .buttonStyle(RoundIconButtonStyle(size: 26, tint: model.listening ? Theme.red : Theme.secondary))
        .symbolEffect(.variableColor.iterative, isActive: model.listening)
        .help(model.listening ? "Diktat beenden" : "Diktieren")
        .accessibilityLabel(model.listening ? "Diktat beenden" : "Diktieren")
      // Gespräch: Lumi hört zu, antwortet laut und hört danach wieder zu („Stopp“ beendet).
      Button { voice.toggle(chat, model) } label: {
        Image(systemName: voice.active ? "stop.circle.fill" : "person.wave.2.fill")
      }
        .buttonStyle(RoundIconButtonStyle(size: 26, tint: voice.active ? Theme.red : Theme.secondary))
        .symbolEffect(.pulse, isActive: voice.active)
        .help(voice.active ? "Sprachgespräch beenden" : "Sprachgespräch: sprechen und Antwort hören")
        .accessibilityLabel(voice.active ? "Sprachgespräch beenden" : "Sprachgespräch")
      if model.stop.locked {
        Button("Freigeben") { Task { await model.stop.release() } }.buttonStyle(RuhigLinkStyle())
      } else if !speakingNow && (!detached || !chat.input.isEmpty) {
        Text("⏎")
          .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiary)
          .padding(.horizontal, 5)
          .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.cardStroke, lineWidth: 1))
          .accessibilityHidden(true)
      }
      Button { chat.send(model) } label: { Image(systemName: model.stop.locked ? "lock.fill" : "arrow.up") }
        .buttonStyle(RoundIconButtonStyle(size: 28, filled: true))
        .disabled(!chat.canSend || model.stop.locked)
        .help(model.stop.locked ? "Gesperrt: erst freigeben" : "Senden")
        .accessibilityLabel(model.stop.locked ? "Gesperrt, erst freigeben" : "Senden")
    }
    .padding(.leading, 11)
    .padding(.trailing, 13)
    .frame(minHeight: 54)
    .background(
      // Material (Blur) zeichnet ImageRenderer als gelbe Fläche; in Snapshots nur die Farbe.
      Capsule().fill(snapshot ? AnyShapeStyle(Theme.palette.island) : AnyShapeStyle(.ultraThinMaterial))
        .overlay(Capsule().fill(Theme.pillFill))
    )
    .overlay {
      // Lumi spricht: ein dünner Akzentring (wie im Mockup), solange nichts zuhört.
      Capsule().strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1)
        .opacity(speakingNow && !listeningNow ? 1 : 0).allowsHitTesting(false)
        .animation(Theme.snappy, value: speakingNow)
    }
    .overlay {
      PillRing(listening: listeningNow, focused: inputFocused || previewFocus,
               level: model.listenLevel, reduceMotion: reduceMotion, snapshot: snapshot)
    }
    .onChange(of: focusTick) { _, _ in inputFocused = true }
    .onSubmit { if !model.stop.locked { chat.send(model) } }
    .onChange(of: chat.input) { _, new in if new.isEmpty { chat.dictated = false } }
    .background {
      // Snapshots: ImageRenderer zeichnet NSView-Hintergründe als gelbe Fläche.
      if !snapshot {
        ImagePasteCatcher { path in
          // Höchstens 4 Bilder; zuerst die schon abgelegten behalten.
          if model.droppedFiles.filter(ImageEncoder.isImage).count < ImageEncoder.maxImages { model.droppedFiles.append(path) } else { Self.discardPasted([path]) }
        }
      }
    }
  }

  /// Tasten der Befehlsliste, solange sie offen ist: ↑ ↓ wählen, ⏎ und Tab einfügen, Esc schließt (der Text bleibt).
  /// Ohne Liste (oder ohne Treffer) bleibt ⏎ das Senden.
  func slashKey(_ press: KeyPress) -> KeyPress.Result {
    guard let menu = slashMenu, !menu.noHit else {
      if press.key == .escape, slashMenu != nil { slashDismissed = chat.input; return .handled }
      return .ignored
    }
    switch press.key {
    case .downArrow: slashSelected = SlashMenuLogic.move(menu.selected, by: 1, count: menu.entries.count); return .handled
    case .upArrow: slashSelected = SlashMenuLogic.move(menu.selected, by: -1, count: menu.entries.count); return .handled
    case .return, .tab:
      if press.modifiers.contains(.shift) { return .ignored }
      if let e = menu.current { pickSlash(e) }
      return .handled
    case .escape: slashDismissed = chat.input; return .handled
    default: return .ignored
    }
  }

  /// Nur eigene eingefügte Bilder im Temp-Ordner löschen, nie andere Dateien.
  static func discardPasted(_ paths: [String]) {
    let prefix = NSTemporaryDirectory() + "lumi-paste-"
    paths.filter { $0.hasPrefix(prefix) }.forEach { try? FileManager.default.removeItem(atPath: $0) }
  }
}

/// ⌘V mit einem Bild in der Zwischenablage (ohne Text): speichert es kurz im Temp-Ordner und meldet den Pfad.
/// Text einfügen bleibt unberührt.
struct ImagePasteCatcher: NSViewRepresentable {
  let onImage: (String) -> Void

  final class Coordinator { var monitor: Any? }
  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak view] event in
      guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
            event.charactersIgnoringModifiers == "v", event.window === view?.window,
            let path = Self.imageFromPasteboard() else { return event }
      onImage(path)
      return nil
    }
    return view
  }

  func updateNSView(_ nsView: NSView, context: Context) {}

  static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
    if let m = coordinator.monitor { NSEvent.removeMonitor(m) }
  }

  private static func imageFromPasteboard() -> String? {
    let pb = NSPasteboard.general
    guard pb.string(forType: .string) == nil, let img = NSImage(pasteboard: pb),
          let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    else { return nil }
    let path = NSTemporaryDirectory() + "lumi-paste-\(UUID().uuidString).png"
    return (try? png.write(to: URL(fileURLWithPath: path))) != nil ? path : nil
  }
}

/// Leise Textzeile für ein Beispiel; ein Tipp setzt den Text ins Eingabefeld.
/// Karte nach einem angelegten Skill: aus, bis der Nutzer ihn im Reiter „Mods“ freigibt.
private struct SkillCreatedCard: View {
  let card: SkillCard
  @EnvironmentObject private var model: AppModel
  @State private var busy = false
  @State private var approved = false
  @State private var showDetails = false

  /// Der Skill, den das Modell angelegt hat: seine Anleitung und Werkzeuge sieht man vor dem Übernehmen.
  private var manifest: ModManifest? {
    model.state?.mods.first { $0.id == card.id || $0.manifest.command == card.command }?.manifest
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Neuer Skill · /\(card.command)")
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      Text(approved ? "Freigegeben. Er läuft jetzt." : "Ist aus. Erst nach deiner Freigabe läuft er.")
        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
      if !approved, showDetails, let m = manifest {
        Text("Anleitung").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.tertiary)
        CappedScroll(maxHeight: 120) {
          Text(m.prompt ?? "").font(.system(size: 12)).foregroundStyle(Theme.text).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        Text("Werkzeuge: " + ((m.tools ?? []).isEmpty ? "nur lesende" : (m.tools ?? []).joined(separator: ", ")))
          .font(.system(size: 12)).foregroundStyle(Theme.secondary)
        if let times = m.schedule, !times.isEmpty {
          Text("Zeitplan: " + times.map(\.time).joined(separator: ", "))
            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
      }
      if !approved {
        HStack(spacing: 8) {
          Button(showDetails ? "Verbergen" : "Anzeigen") { showDetails.toggle() }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          Button("Ansehen") { model.onOpenTab?(.mods) }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          // Erst nach dem Aufklappen: wer übernimmt, hat Anleitung und Werkzeuge gesehen.
          Button("Übernehmen", action: approve)
            .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
            .disabled(busy || !showDetails)
        }
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.purple.opacity(0.12)))
    .accessibilityElement(children: .contain)
  }

  private func approve() {
    busy = true
    Task {
      let id = card.id ?? model.state?.mods.first { $0.manifest.command == card.command }?.id
      guard let id else {
        busy = false
        model.showFlash(TabyNotification(title: "Skill nicht gefunden", body: "Im Reiter „Mods“ suchen und freigeben."))
        return
      }
      let r = await model.services.setModEnabled(id, true)
      await model.refresh()
      busy = false
      switch r {
      case .ok:
        approved = true
        model.react(.celebrate)
      case .failure(_, let e):
        model.showFlash(TabyNotification(title: "Freigabe fehlgeschlagen", body: e))
      }
    }
  }
}
