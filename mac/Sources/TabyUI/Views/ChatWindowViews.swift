// Chat im großen Fenster (Plan X): ein Gerüst aus einer Leiste, einem ruhigen Kopf, der Lesespalte und dem Dock.
// Gilt nur, wenn `ChatView` im eigenen Fenster steht (`tabyDetached`); die Insel nutzt weiter `islandBody`.
// Nur Bausteine und Tokens aus „Ruhig (Flow)“, keine neuen Farben, Rahmen oder Karten.
import AppKit
import SwiftUI
import TabyCore

/// Messwerte des Verlaufs: Oberkante (Abstand nach oben gescrollt) und Unterkante des Inhalts im Rahmen des Scrollbereichs.
struct ChatScrollMetrics: Equatable { var top: CGFloat = 0; var bottom: CGFloat = 0 }

private struct ChatScrollMetricsKey: PreferenceKey {
  static let defaultValue = ChatScrollMetrics()
  static func reduce(value: inout ChatScrollMetrics, nextValue: () -> ChatScrollMetrics) {
    let n = nextValue()
    if n.top != 0 { value.top = n.top }
    if n.bottom != 0 { value.bottom = n.bottom }
  }
}

extension ChatView {
  // MARK: Gerüst

  @ViewBuilder var windowBody: some View {
    GeometryReader { geo in
      let w = geo.size.width
      let mode = ChatWindowLogic.railMode(width: w, sidebarOn: sidebarOn)
      let reading = ChatWindowLogic.readingWidth(window: w, mode: mode)
      ZStack(alignment: .topLeading) {
        HStack(alignment: .top, spacing: 0) {
          if mode == .fixed { windowRail }
          VStack(spacing: 0) {
            if chat.extensionsTab != nil {
              // Seite „Erweiterungen“ statt Kopf und Chat; die Leiste bleibt, der Chat dahinter unverändert.
              ExtensionsPage(state: state, chat: chat, preview: extensionsPreview)
                .padding(.horizontal, mode == .overlay ? 20 : ChatWindowLogic.sideMargin)
                .padding(.top, 10)
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
              windowHeader(mode: mode, rootWidth: w)
              windowMain(reading: reading)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        if mode == .overlay, railOpen {
          Color.black.opacity(0.42).ignoresSafeArea()
            .onTapGesture { withAnimation(Theme.snappy) { railOpen = false } }
            .transition(.opacity).accessibilityHidden(true)
          windowRail
            .shadow(color: .black.opacity(0.55), radius: 32, y: 24)
            .transition(.move(edge: .leading))
            .accessibilityAddTraits(.isModal)
          // Esc schließt zuerst die Leiste (danach würde es die Antwort abbrechen).
          Button("Verlauf schließen") { withAnimation(Theme.snappy) { railOpen = false } }
            .keyboardShortcut(.escape, modifiers: []).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
        overlays
      }
      .coordinateSpace(name: "chatRoot")
      .environment(\.tabyPageWidth, reading)
      .environment(\.tabyReadingWidth, reading)
      .environment(\.chatAreaDefs, state.settings.taskCategories)
      .animation(Theme.spring, value: mode == .fixed)
      .animation(Theme.snappy, value: railOpen)
      .onChange(of: mode) { _, m in if m != .overlay { railOpen = false } }
      .onAppear { history.noteVisible(threads, active: activeId) }
      .onChange(of: threads) { _, t in history.noteVisible(t, active: activeId) }
      .onChange(of: activeId) { _, a in history.noteVisible(threads, active: a); railOpen = false }
    }
  }

  var windowRail: some View {
    ChatHistorySidebar(threads: threads, activeId: activeId, now: nowText, ui: history, previewHover: previewHover,
                       rail: true, retentionDays: state.settings.chatHistoryDays, showPreview: state.settings.chatListPreview,
                       onExtensions: { chat.open(extensions: .skills) }, extensionsOpen: chat.extensionsTab != nil,
                       extensionsCount: ExtensionsLogic.activeSkillCount(state.mods))
  }

  // MARK: Kopf

  /// Titel 17/600, Zeile darunter, Modell rechts (immer), Abbrechen, Notaus, Verlauf, Neuer Chat (nur ohne sichtbare Leiste), „…“.
  /// Hier ist Platz für weitere stille Knöpfe zwischen „Neuer Chat“ und „…“.
  func windowHeader(mode: ChatWindowLogic.RailMode, rootWidth: CGFloat) -> some View {
    let badge = ChatLogic.connectionBadge(model: state.settings.llmModel, baseUrl: state.settings.llmBaseUrl, localOnly: state.settings.localOnly)
    let title = ChatHistoryLogic.headerTitle(activeThread, isNew: isNewChat)
    let problem = chat.error != nil || !state.settings.hasApiKey
    let railVisible = mode == .fixed || (mode == .overlay && railOpen)
    return HStack(alignment: .center, spacing: 8) {
      if mode != .fixed { sidebarToggle(mode: mode, on: railOpen).padding(.trailing, 2) }
      VStack(alignment: .leading, spacing: 0) {
        Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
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
      Text(ChatWindowLogic.modelShort(model: state.settings.llmModel, badge: badge.text))
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        .layoutPriority(-1)
        .help("\(ChatLogic.modelLabel(state.settings.llmModel)) · \(badge.text)")
      if thinkingHere {
        Button("Abbrechen") { chat.cancel(model) }
          .buttonStyle(RuhigLinkStyle())
          .keyboardShortcut(railOpen || slashMenu != nil ? nil : KeyboardShortcut(.escape, modifiers: []))
          .transition(.opacity)
      }
      StopButton(center: model.stop)
      if mode == .fixed { sidebarToggle(mode: mode, on: true) }
      if !railVisible {
        Button { Task { await ChatThreadActions.newChat(model: model) } } label: { Image(systemName: "plus") }
          .buttonStyle(RoundIconButtonStyle(size: 28))
          .keyboardShortcut("n", modifiers: .command)
          .help("Neuer Chat (⌘N)")
          .accessibilityLabel("Neuer Chat")
      }
      Button { chat.open(extensions: .skills) } label: { Image(systemName: "puzzlepiece.extension") }
        .buttonStyle(RoundIconButtonStyle(size: 28))
        .help("Erweiterungen")
        .accessibilityLabel("Erweiterungen")
        .accessibilityHint("Öffnet Skills, Verbindungen und Mods")
      Button { if let t = activeThread { history.menu = .init(id: t.id, anchor: CGPoint(x: max(0, rootWidth - 290), y: 44)) } } label: { Image(systemName: "ellipsis") }
        .buttonStyle(RoundIconButtonStyle(size: 28))
        .disabled(activeThread == nil)
        .help("Mehr zu diesem Chat")
        .accessibilityLabel("Mehr zu diesem Chat")
    }
    .padding(.horizontal, mode == .overlay ? 20 : ChatWindowLogic.sideMargin)
    .frame(height: 56)
    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1).opacity(scrolledTop ? 1 : 0) }
    .animation(Theme.snappy, value: scrolledTop)
  }

  /// Verlauf ein/aus (⌘⇧H): ab 880 pt die Einstellung, darunter die Überlagerung.
  func sidebarToggle(mode: ChatWindowLogic.RailMode, on: Bool) -> some View {
    let open = mode == .overlay ? railOpen : sidebarOn
    return Button {
      if mode == .overlay { withAnimation(Theme.snappy) { railOpen.toggle() } }
      else { Task { await ChatThreadActions.setSidebar(!sidebarOn, model: model) } }
    } label: { Image(systemName: "sidebar.left") }
      .buttonStyle(RoundIconButtonStyle(size: 28, tint: open ? Theme.text : Theme.secondary))
      .background(Circle().fill(open ? Theme.surface3 : .clear))
      .keyboardShortcut("h", modifiers: [.command, .shift])
      .help(open ? "Verlauf ausblenden (⌘⇧H)" : "Verlauf einblenden (⌘⇧H)")
      .accessibilityLabel(open ? "Verlauf ausblenden" : "Verlauf einblenden")
  }

  // MARK: Hauptbereich

  func windowMain(reading: CGFloat) -> some View {
    VStack(spacing: 0) {
      windowHistory(reading: reading)
      VStack(alignment: .leading, spacing: 10) {
        cardsItems
        noticeItems
        windowDock
      }
      .frame(width: reading, alignment: .leading)
      .frame(maxWidth: .infinity)
      .padding(.bottom, 14)
      .background(alignment: .top) {
        // Weicher Übergang: Text verschwindet sanft unter dem Dock.
        LinearGradient(colors: [Theme.palette.window.opacity(0), Theme.palette.window], startPoint: .top, endPoint: .bottom)
          .frame(height: 34).offset(y: -34).allowsHitTesting(false)
      }
      .zIndex(1)
    }
    .frame(maxHeight: .infinity, alignment: .top)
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

  // MARK: Verlauf

  func windowHistory(reading: CGFloat) -> some View {
    let full = displayFull
    let all = full.items
    let entries = ChatWindowLogic.entries(all)
    let times = full.sources.map { ChatWindowLogic.time(at: $0, in: state.messageTimes) }
    let seps = ChatWindowLogic.separators(times: times, now: nowText)
    let empty = all.isEmpty && !thinkingHere && !meetingHere
    return ScrollViewReader { proxy in
      GeometryReader { vp in
        windowScroll(height: vp.size.height) {
          VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 1).background(topProbe)
            if empty { windowEmpty(reading: reading).frame(minHeight: max(0, vp.size.height - 40)) }
            if ChatHermesLogic.showBanner(hermesChat: isHermesChat, display: all) { hermesBanner.padding(.bottom, 14) }
            ForEach(Array(entries.enumerated()), id: \.offset) { n, entry in
              let first = firstIndex(entry)
              let prev: Int? = n > 0 ? lastIndex(entries[n - 1]) : nil
              Group {
                if let label = seps[first] { dateSeparator(label).padding(.bottom, 26) }
                windowEntry(entry, all: all, times: times, reading: reading)
              }
              .padding(.top, entryGap(prev: prev.map { all[$0] }, next: all[first], separated: seps[first] != nil, first: n == 0))
              .id(all[first].id)
              .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
            if let saved = activeThread?.savedPath, snapshot || FileManager.default.fileExists(atPath: vaultAbsolute(saved)) {
              ChatSavedLine(path: saved, onOpen: { ChatSaveUI.openFile(vaultAbsolute(saved)) }, onReveal: { ChatSaveUI.reveal(vaultAbsolute(saved)) })
                .padding(.top, 14)
            }
            if meetingHere { MeetingChatCard(session: meetingChat).id(Self.meetingId).padding(.top, 26).transition(.opacity) }
            if thinkingHere && waitOther == nil && chat.partialText == nil && !(all.last { !$0.queued }?.row.map { $0.phase == .running || $0.phase == .waiting } ?? false) {
              workingLine.padding(.top, 14).id("thinking").transition(.opacity)
            }
            if let err = chat.error, ownsRun { windowError(err).padding(.top, 14).id("error").transition(.opacity) }
            Color.clear.frame(height: 1).id(Self.bottomId).background(bottomProbe)
          }
          .frame(width: reading, alignment: .leading)
          .frame(maxWidth: .infinity)
          .padding(.top, 8).padding(.bottom, 18)
        }
        .coordinateSpace(name: "chatScroll")
        .onPreferenceChange(ChatScrollMetricsKey.self) { m in
          jumpDistance = max(0, m.bottom - vp.size.height)
          let shown = ChatWindowLogic.jumpVisible(distance: jumpDistance, wasVisible: jumpShown)
          if shown != jumpShown { jumpShown = shown }
          let scrolled = m.top < -2
          if scrolled != scrolledTop { scrolledTop = scrolled }
        }
      }
      .overlay(alignment: .bottom) { if jumpShown || previewJump { jumpPill(proxy) } }
      .onChange(of: all.count) { _, _ in if !jumpShown { scrollToEnd(proxy) } }
      .onChange(of: thinkingHere) { _, _ in if !jumpShown { scrollToEnd(proxy) } }
      .onChange(of: chat.pendingUserText) { _, t in if t != nil { scrollToEnd(proxy) } }
      .onChange(of: activeId) { _, _ in scrollToEnd(proxy, animated: false) }
      .onChange(of: meetingChat.phase) { _, _ in withAnimation(Theme.spring) { proxy.scrollTo(Self.meetingId, anchor: .top) } }
      .onChange(of: chat.partialText) { _, _ in if !jumpShown { scrollToEnd(proxy, animated: false) } }
      .onAppear { DispatchQueue.main.async { scrollToEnd(proxy, animated: false) } }
    }
    .frame(maxHeight: .infinity, alignment: .top)
  }

  /// Scrollbereich in voller Fensterbreite (die Leiste des Scrollbalkens am Rand); in Bildern ohne Scrollen, Inhalt unten bündig.
  @ViewBuilder func windowScroll<C: View>(height: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
    if snapshot {
      // Ohne Scrollen: der Inhalt behält seine volle Höhe (kein Zusammendrücken) und sitzt unten bündig wie im echten Verlauf.
      content().fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .bottom).clipped()
    } else {
      ScrollView(.vertical, showsIndicators: true) { content() }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.bottom)
    }
  }

  private var topProbe: some View {
    GeometryReader { g in Color.clear.preference(key: ChatScrollMetricsKey.self, value: ChatScrollMetrics(top: g.frame(in: .named("chatScroll")).minY, bottom: 0)) }
  }

  private var bottomProbe: some View {
    GeometryReader { g in Color.clear.preference(key: ChatScrollMetricsKey.self, value: ChatScrollMetrics(top: 0, bottom: g.frame(in: .named("chatScroll")).maxY)) }
  }

  private func firstIndex(_ e: ChatWindowLogic.Entry) -> Int {
    switch e { case .item(let i): return i; case .group(let g): return g[0] }
  }

  private func lastIndex(_ e: ChatWindowLogic.Entry) -> Int {
    switch e { case .item(let i): return i; case .group(let g): return g[g.count - 1] }
  }

  /// Leise Zeilen (Werkzeug, „Öffnen“, Hinweis) halten zusammen; zwischen Beiträgen sind es 26 pt, zwischen Zeile und Text 14.
  private func entryGap(prev: DisplayMessage?, next: DisplayMessage, separated: Bool, first: Bool) -> CGFloat {
    guard let prev, !first else { return 0 }
    if separated { return 26 }
    let a = isQuiet(prev), b = isQuiet(next)
    return a && b ? 2 : (a || b ? 14 : 26)
  }

  private func isQuiet(_ m: DisplayMessage) -> Bool { m.row != nil || m.show != nil || (m.isAction && m.skill == nil && m.document == nil) }

  private func dateSeparator(_ label: String) -> some View {
    HStack(spacing: 14) {
      Rectangle().fill(Theme.hairline).frame(height: 1)
      Text(label).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.5).foregroundStyle(Theme.tertiary).fixedSize()
      Rectangle().fill(Theme.hairline).frame(height: 1)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
    .accessibilityAddTraits(.isHeader)
  }

  @ViewBuilder private func windowEntry(_ e: ChatWindowLogic.Entry, all: [DisplayMessage], times: [String], reading: CGFloat) -> some View {
    switch e {
    case .item(let i):
      windowBubble(all[i], index: i, all: all, time: ChatWindowLogic.timeLabel(times[i]), reading: reading)
    case .group(let g):
      ToolGroupView(rows: g.compactMap { all[$0].row }) { row in
        ToolRowView(row: row, onUndo: {}, onRetry: {}, onCancel: {})
      }
    }
  }

  private var workingLine: some View {
    HStack(spacing: 8) {
      if isHermesChat { RuhigDot(kind: .accent) } else { TypingDots() }
      Text(isHermesChat ? ChatHermesLogic.workingText : (chat.step ?? ChatStep.thinking))
        .font(.system(size: 12)).foregroundStyle(Theme.secondary).contentTransition(.opacity)
      if isHermesChat { Button("Abbrechen") { chat.cancel(model) }.buttonStyle(RuhigLinkStyle()) }
    }
  }

  // MARK: Nachrichten

  @ViewBuilder func windowBubble(_ m: DisplayMessage, index: Int, all: [DisplayMessage], time: String?, reading: CGFloat) -> some View {
    if m.role == .user, !m.queued, m.row == nil, !m.isAction {
      VStack(alignment: .trailing, spacing: 3) {
        if m.toLumi { Text(ChatHermesLogic.toLumiHint).font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.trailing, 4) }
        HStack {
          Spacer(minLength: 0)
          Text(m.text).font(.system(size: 14)).lineSpacing(5).foregroundStyle(Theme.text).textSelection(.enabled)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface2))
            .frame(maxWidth: reading * ChatWindowLogic.userShare, alignment: .trailing)
        }
      }
    } else if m.hermes {
      // Hermes: Randspalte von 36 pt mit dem Zeichen; Name und Uhrzeit darüber, der Text bündig daneben, kein Kasten.
      HStack(alignment: .top, spacing: 0) {
        HermesMark(size: 22).frame(width: 36, alignment: .leading)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 8) {
            Text("Hermes").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.tertiary)
            if let time { Text(time).font(.system(size: 12)).foregroundStyle(Theme.tertiary).monospacedDigit() }
          }
          Text(m.text).font(.system(size: 14)).lineSpacing(5).foregroundStyle(Theme.text)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: ChatWindowLogic.answerMax, alignment: .leading)
    } else if m.role == .assistant, !m.isAction, m.row == nil, !m.queued, HermesChatBubbleCheck.isPlainLumi(m, all: all, index: index, hermesChat: isHermesChat, pending: !pendingHere.isEmpty) {
      VStack(alignment: .leading, spacing: 10) {
        if m.plain {
          Text(m.text).font(.system(size: 14)).lineSpacing(5).foregroundStyle(Theme.text).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        } else {
          ChatAnswerView(text: m.text, rows: m.lists, streaming: m.streaming, time: time)
        }
        if let line = interruptNotice.line(for: m.text), !speakingNow {
          Text(line).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
        if m.text == HermesChatRules.notSetUp {
          Button("Hermes einrichten") { chat.open(extensions: .connections, row: "hermes") }
            .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        }
      }
      .frame(maxWidth: ChatWindowLogic.answerMax, alignment: .leading)
    } else {
      // Zeilen, Karten, Hinweise, Fehler und Wartendes behalten ihre Ansicht (Insel und Fenster teilen sie).
      bubble(m, index: index, all: all)
    }
  }

  /// Fehler im Verlauf (Fenster, wie F-Plan): Warnpunkt vor Lumis Satz, „Nochmal versuchen“ primär, „Einstellungen öffnen“ als Link, X rechts, kein Kasten.
  /// Ohne Modell: derselbe Weg wie in der Insel (Apple Intelligence, Modell wählen) und der ehrliche Hilfesatz.
  func windowError(_ err: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        RuhigDot(kind: .warn).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
        Text(err).font(.system(size: 14)).lineSpacing(4).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button { withAnimation(Theme.snappy) { chat.dismissError() } } label: { Image(systemName: "xmark") }
          .buttonStyle(RoundIconButtonStyle(size: 22))
          .accessibilityLabel("Hinweis schließen")
      }
      HStack(spacing: 10) {
        if chat.canRetry {
          Button("Nochmal versuchen") { chat.retry(model) }.buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        }
        if noModel { noModelButtons } else {
          Button("Einstellungen öffnen") { model.onOpenTab?(.settings) }.buttonStyle(RuhigLinkStyle())
        }
      }
      .padding(.leading, 14)
      if noModel {
        Text(ChatLogic.noModelHelp).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true).padding(.leading, 14)
      }
    }
    .frame(maxWidth: 640, alignment: .leading)
  }

  // MARK: Nach unten

  func jumpPill(_ proxy: ScrollViewProxy) -> some View {
    let streaming = chat.partialText != nil || thinkingHere
    let label = ChatWindowLogic.jumpLabel(streaming: streaming)
    return Button {
      withAnimation(reduceMotion ? nil : Theme.spring) { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
    } label: {
      HStack(spacing: 8) {
        Image(systemName: "arrow.down").font(.system(size: 11, weight: .semibold))
        if streaming { Text(label).font(.system(size: 12, weight: .semibold)) }
      }
      .foregroundStyle(Theme.text)
      .padding(.horizontal, streaming ? 14 : 9).frame(height: 32)
      .background(Capsule().fill(Theme.surface3))
      .shadow(color: .black.opacity(0.28), radius: 12, y: 8)
    }
    .buttonStyle(.plain)
    .keyboardShortcut(chat.input.isEmpty ? KeyboardShortcut(.downArrow, modifiers: .command) : nil)
    .padding(.bottom, 14)
    .transition(.opacity.combined(with: .offset(y: 6)))
    .help("Nach unten (⌘↓)")
    .accessibilityLabel(streaming ? "Nach unten, neue Antwort" : "Nach unten")
  }

  // MARK: Leerer Chat

  func windowEmpty(reading: CGFloat) -> some View {
    let lead = activeThread?.kind == .main || (isNewChat && threads.count <= 1) ? "Woran arbeiten wir?" : "Neuer Chat. Frag Lumi, was du willst."
    let context = ChatWindowLogic.contextLine(events: state.overview.eventsToday.count, openTasks: state.tasks.filter { !$0.done }.count)
    let narrow = reading < 560
    return VStack(spacing: 0) {
      Spacer(minLength: 0)
      VStack(spacing: 0) {
        LumiFigure(mood: chat.error != nil && ownsRun ? .error : .idle, size: 64, waving: !snapshot, time: snapshot ? 0 : nil)
        Text(lead).font(.system(size: narrow ? 22 : 26, weight: .regular)).kerning(-0.2).foregroundStyle(Theme.text)
          .multilineTextAlignment(.center).padding(.top, 18)
        Text(context).font(.system(size: 13)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
          .frame(maxWidth: 460).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
        if noModel {
          VStack(spacing: 12) {
            Text("Lumi braucht einen KI-Zugang, z. B. OpenRouter oder Apple Intelligence.")
              .font(.system(size: 12)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            windowNoModelButtons
            Text("Aufgaben, Notizen und Termine gehen auch ohne.").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          }
          .padding(.top, 22)
        }
        let groups = HStack(alignment: .top, spacing: 28) {
          exampleColumn(ChatWindowLogic.questionsTitle, Self.examplePrompts, symbols: ["sun.max", "calendar", "exclamationmark.triangle"])
          exampleColumn(ChatWindowLogic.doTitle, Self.morePrompts, symbols: ["arrow.uturn.right", "pin", "plus.circle"])
        }
        let stacked = VStack(alignment: .leading, spacing: 14) {
          exampleColumn(ChatWindowLogic.questionsTitle, Self.examplePrompts, symbols: ["sun.max", "calendar", "exclamationmark.triangle"])
          exampleColumn(ChatWindowLogic.doTitle, Self.morePrompts, symbols: ["arrow.uturn.right", "pin", "plus.circle"])
        }
        Group { if narrow { stacked } else { groups } }
          .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 30)
          .opacity(noModel ? 0.7 : 1)
        if isNewChat && threads.count > 1 {
          Text("Der Chat erscheint im Verlauf, sobald du etwas schreibst.")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary).multilineTextAlignment(.center).padding(.top, 18)
        }
      }
      .frame(maxWidth: .infinity)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity)
  }

  /// Ohne Modell: „Apple Intelligence nutzen“ primär (wenn der Mac es kann), „Modell wählen“ daneben; ändert nur Einstellungen.
  var windowNoModelButtons: some View {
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
        .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        .accessibilityHint("Stellt Chat und Briefing auf das Modell um, das auf diesem Mac läuft")
      }
      Button("Modell wählen") { model.onOpenTab?(.settings) }
        .buttonStyle(PillButtonStyle(kind: state.appleIntelligenceAvailable ? .secondary : .primary, compact: true))
    }
  }

  private func exampleColumn(_ title: String, _ prompts: [String], symbols: [String]) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      RuhigCap(text: title).padding(.bottom, 4)
      ForEach(Array(prompts.enumerated()), id: \.offset) { i, p in
        ExampleRow(text: p, symbol: symbols[i]) { chat.input = p; focusTick += 1 }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  // MARK: Dock

  /// Eingabe als Dock in Spaltenbreite, darüber die Befehlsliste, darunter die Hinweiszeile.
  var windowDock: some View {
    VStack(spacing: 8) {
      inputRow
        .overlay(alignment: .bottomLeading) {
          if let menu = slashMenu {
            SlashMenuView(menu: menu, onPick: { pickSlash($0) }, onHover: { slashSelected = $0 }).padding(.bottom, 64)
          }
        }
        .zIndex(1)
      if let hint = ChatWindowLogic.hint(hermesChat: isHermesChat, slashOpen: slashMenu != nil, listening: listeningNow, locked: model.stop.locked) {
        Text(hint).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .center)
          .accessibilityHidden(true)
      }
    }
  }

  /// Büroklammer: Dateidialog für Bilder und Dateien; sie gehen denselben Weg wie das Ziehen (`ingestFiles`), Bilder höchstens 4.
  func attachFiles() {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.message = "Dateien oder Bilder für Lumi wählen"
    panel.prompt = "Anhängen"
    guard panel.runModal() == .OK else { return }
    takeChosen(panel.urls.map(\.path))
  }

  /// Gewählte Pfade in die Ablage übernehmen (Grenze des Dialogs; ohne Dialog prüfbar).
  func takeChosen(_ paths: [String]) {
    let r = ChatWindowLogic.attach(existing: model.droppedFiles, chosen: paths)
    model.droppedFiles = r.files
    if r.skippedImages > 0 {
      model.showFlash(TabyNotification(title: "Höchstens \(ImageEncoder.maxImages) Bilder", body: "Weitere Bilder habe ich nicht angehängt."))
    }
  }
}

/// Zeile im leeren Chat: Symbol, Satz, beim Darüberfahren „⏎ übernehmen“.
private struct ExampleRow: View {
  let text: String
  let symbol: String
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Theme.tertiary).frame(width: 16)
        Text(text).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
        Spacer(minLength: 8)
        if hover { Text(ChatWindowLogic.applyHint).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1) }
      }
      .padding(.horizontal, 10)
      .frame(minHeight: 38)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.surface2 : .clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, -10)
    .onHover { hover = $0 }
    .accessibilityHint("Setzt den Text ins Eingabefeld")
  }
}

/// Eine Zeile für mehrere fertige Schritte: „✓ 3 Schritte: …“; aufgeklappt stehen die Einzelzeilen wie sonst darunter.
struct ToolGroupView<Row: View>: View {
  let rows: [ToolRow]
  @ViewBuilder var row: (ToolRow) -> Row
  @State private var open = false

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Button { withAnimation(Theme.snappy) { open.toggle() } } label: {
        HStack(spacing: 6) {
          Image(systemName: "checkmark.circle").font(.system(size: 11)).foregroundStyle(Theme.tertiary).frame(width: 18)
          Text(ChatWindowLogic.groupTitle(rows)).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
          Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .semibold))
            .foregroundStyle(Theme.tertiary).frame(width: 16, height: 16)
          Spacer(minLength: 0)
        }
        .frame(minHeight: 22)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(ChatWindowLogic.groupTitle(rows))
      .accessibilityHint(open ? "Einklappen" : "Einzelne Schritte zeigen")
      if open {
        VStack(alignment: .leading, spacing: 2) { ForEach(rows) { row($0) } }
          .padding(.leading, 6)
      }
    }
  }
}

/// Entscheidet, ob eine Assistenten-Zeile Lumis Antwort ist (und nicht Hermes-Fehlerzeile).
enum HermesChatBubbleCheck {
  static func isPlainLumi(_ m: DisplayMessage, all: [DisplayMessage], index: Int, hermesChat: Bool, pending: Bool) -> Bool {
    ChatHermesLogic.failureLine(in: all, at: index, hermesChat: hermesChat) == nil
  }
}
