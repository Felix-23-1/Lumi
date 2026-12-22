// Reiter "Heute" (Konzept 3c, Zeitleiste ruhiger): Gruß mit einer Zeile, Briefing nur am Morgen, überfällig und Vorbei
// als leise Zeilen, darunter der Ablauf des Tages mit Jetzt-Linie. Reihenfolge und Zählung stehen in `TodayTimeline`.
import AppKit
import SwiftUI
import TabyCore

struct TodayView: View {
  let state: AppState
  @EnvironmentObject var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @Environment(\.tabySnapshot) var snapshot
  @State var completing: Set<String> = []
  @State private var acknowledging = false
  /// Tag, an dem das Briefing zu Ende gehört oder als gelesen markiert wurde (nur Bequemlichkeit, pro Mac).
  @AppStorage("taby.briefingDoneOn") private var storedBriefingDone = ""
  @State private var briefingOpen = false
  @AppStorage("taby.licenseHintDay") private var licenseHintDay = ""
  @State private var licenseKey: String?
  @State private var customTimerOpen = false
  @State private var reading = false
  @State var overdueOpen: Bool
  @State var pastOpen: Bool
  @State var meeting: MeetingBrief?
  @State var listenFirst = false
  @State var error: String?
  @State private var planPicking = false
  /// Bereichswahl (Plan Y): Oberflächen-Zustand mit Zeitpunkt; der Fokus-Timer setzt sie beim Start.
  @AppStorage(TodayAreaStore.key) private var storedArea = ""
  @AppStorage(TodayAreaStore.focusSeenKey) private var focusSeen = ""
  @State private var paneWidth: CGFloat = TabLayout.contentWidth
  @State private var areaKeys = TodayAreaKeys()
  /// Nur für Snapshots: fester Stand statt der gespeicherten Einstellung.
  private let snapshotBriefingDone: String?
  private let snapshotArea: (selection: String, hint: String?, width: CGFloat?)?

  init(state: AppState, briefingDoneOn: String? = nil, overdueOpen: Bool = false, pastOpen: Bool = false,
       snapshotArea: (selection: String, hint: String?, width: CGFloat?)? = nil) {
    self.state = state
    self.snapshotArea = snapshotArea
    snapshotBriefingDone = briefingDoneOn
    _overdueOpen = State(initialValue: overdueOpen)
    _pastOpen = State(initialValue: pastOpen)
  }

  var overview: Overview { state.overview.forDisplay(settings: state.settings, now: now) }
  var now: String { NowResolver.now(nowEnv) }
  private var today: String { LocalTime.datePart(now) }
  private var briefingDoneOn: String { snapshot ? (snapshotBriefingDone ?? "") : storedBriefingDone }

  // MARK: Bereiche (Plan Y)

  private var areaResolved: TodayAreaLogic.Resolved {
    if snapshot, let a = snapshotArea { return .init(selection: a.selection, origin: .manual, hint: a.hint) }
    return TodayAreaLogic.resolve(choice: TodayAreaStore.decode(storedArea), settings: state.settings, now: now,
                                  focusTitle: state.focus.flatMap { $0.phase == .work ? $0.title : nil })
  }
  private var areaContext: TodayAreaLogic.Context {
    TodayAreaLogic.context(overview, settings: state.settings, now: now, selection: areaResolved.selection)
  }
  var areaWidth: CGFloat { snapshotArea?.width ?? paneWidth }
  private func areaName(_ ctx: TodayAreaLogic.Context) -> String? {
    ctx.selected == TodayAreaLogic.all ? nil : TodayAreaLogic.name(ctx.selected, defs: state.settings.taskCategories)
  }
  /// Der Filter ist nur Anzeige: Briefing, Vorschlag, Konflikt-Prüfung und Zähler sehen immer alles (`overview`).
  private func timeline(_ ctx: TodayAreaLogic.Context) -> TodayTimeline.Model {
    TodayTimeline.build(overview: TodayAreaLogic.filter(overview, settings: state.settings, selection: ctx.selected),
                        settings: state.settings, now: now, briefingDoneOn: briefingDoneOn, areaName: areaName(ctx))
  }

  private func chooseArea(_ id: String) {
    guard !snapshot else { return }
    TodayAreaStore.choose(id, now: now)
  }

  /// Fokus-Timer wählt den Bereich der Fokus-Aufgabe (nur beim Start eines neuen Arbeits-Fokus).
  private func followFocus() {
    guard !snapshot, let f = state.focus, f.phase == .work else { return }
    var area: String?
    if let id = f.taskId, let t = state.tasks.first(where: { $0.id == id }) {
      area = TaskCategoryRules.effective(t, folders: state.taskFolders, defs: state.settings.taskCategories,
                                         notionCategories: state.notionTaskCategories)
    }
    if let c = TodayAreaLogic.choiceForFocus(f, area: area, seenId: focusSeen, settings: state.settings, now: now) {
      storedArea = TodayAreaStore.encode(c)
    }
    focusSeen = f.id
  }

  private func newTask(inArea id: String?) {
    TasksView.focusInputOnAppear = true
    TasksView.presetCategory = id.flatMap { $0 == TodayAreaLogic.all || $0 == TodayAreaLogic.none ? nil : $0 }
    model.onOpenTab?(.tasks)
  }

  /// Die Testphase beginnt beim ersten Lesen; der Schlüssel kommt aus dem Schlüsselbund.
  private func startLicense() async {
    guard !snapshot else { return }
    let store = KeychainApiKeyStore(account: LicenseConfig.keychainAccount)
    if store.hasKey() { licenseKey = try? store.get() }
    var c = state.settings.connections
    guard c.trialStartedOn.isEmpty else { return }
    c.trialStartedOn = today
    _ = await model.services.updateSettings(SettingsPatch(connections: c), apiKey: nil)
  }
  private var licenseState: LicenseState {
    LicenseRules.state(trialStartedOn: state.settings.connections.trialStartedOn, today: today,
                       key: licenseKey, publicKey: LicenseConfig.publicKey)
  }

  private var proposal: DayProposal.Today? {
    DayProposal.today(tasks: state.tasks, events: overview.eventsToday, plan: state.plan, settings: state.settings,
                      priority: state.taskPriority, now: now)
  }

  @ViewBuilder var body: some View {
    if planPicking, let p = proposal {
      PlanPickerView(tasks: state.tasks.filter { !$0.done }, plan: nil, events: overview.eventsToday,
                     initialStep: .times, initialItems: PlanPickerLogic.items(from: p.blocks),
                     notionSourceLinks: state.notionSourceLinks, notionSources: state.notionSources,
                     notionTaskGroups: state.notionTaskGroups, onClose: { planPicking = false })
    } else {
      mainBody
    }
  }

  @ViewBuilder private var mainBody: some View {
    let ctx = areaContext
    let tl = timeline(ctx)
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(tl.lead)
          .font(.system(size: 26)).tracking(-0.2)
          .foregroundStyle(Theme.text)
          .lineLimit(1).minimumScaleFactor(0.7)
        Spacer(minLength: 0)
        let level = UsageLogic.level(state.usage)
        if let text = UsageLogic.chipText(level) {
          Chip(text: text, symbol: level == .reached ? "pause.circle.fill" : "exclamationmark.triangle.fill",
               tint: level == .reached ? Theme.red : Theme.amber)
        }
        Group {
          if snapshot {
            // Vorschau: das Menü rendert dort mit Verbotssymbol; ein schlichtes Symbol genügt.
            Image(systemName: "ellipsis").font(.system(size: 11)).frame(width: 28, height: 28)
          } else {
            moreMenu
          }
        }
        // Der Takt unten holt das Ende der Ansage ab; zu Ende gehört = Briefing für heute erledigt.
        .task(id: reading) {
          guard reading else { return }
          try? await Task.sleep(nanoseconds: 800_000_000)
          while !Task.isCancelled {
            await model.refresh()
            if model.state?.speaking != true { storedBriefingDone = today; reading = false; break }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
          }
        }
      }
      Text(tl.summary)
        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
        .lineLimit(1).truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { await startLicense() }
      if ctx.barVisible {
        TodayAreaSwitcher(segments: ctx.segments, selected: ctx.selected, compact: areaWidth < 520, width: areaWidth,
                          hint: areaResolved.hint, showsMenu: !snapshot, onSelect: chooseArea)
          .padding(.top, 6)
      }
      nowPlayingCaption(state.nowPlaying)
      CappedScroll(maxHeight: 290) {
        VStack(alignment: .leading, spacing: 0) {
          notices(ctx)
          if tl.showsBriefing { briefingRow.padding(.top, 14).transition(Theme.rowTransition) }
          if tl.showsBriefing, let p = proposal {
            PlanProposalCard(proposal: p, onChange: { planPicking = true }).padding(.top, 14)
              .transition(Theme.rowTransition)
          }
          if let pick = NextUpLogic.pick(state, now: now) { nextUpRow(pick).padding(.top, 14).transition(Theme.rowTransition) }
          if !tl.overdue.isEmpty { overdueBlock(tl.overdue, ctx).padding(.top, 14) }
          if let meeting {
            MeetingCardView(meeting: meeting, saved: nil, onSaved: { _ in }, onDone: { self.meeting = nil },
                            listenOpen: listenFirst)
              .id(meeting.id).padding(.top, 14)
          }
          timelineView(tl, ctx).padding(.top, 18)
          if !tl.loose.isEmpty { looseBlock(tl.loose, ctx).padding(.top, 26) }
          if tl.isEmpty {
            if ctx.selected != TodayAreaLogic.all, ctx.elsewhere > 0 { areaEmptyBlock(ctx) } else { emptyBlock }
          }
          if !ctx.hidden.isEmpty {
            AreaHiddenLine(hidden: ctx.hidden, onShowAll: { chooseArea(TodayAreaLogic.all) }).padding(.top, 22)
          }
        }
        .animation(Theme.spring, value: tl)
      }
      if let error { Banner(symbol: "exclamationmark.circle.fill", text: error, tint: Theme.red) }
      if let label = model.undoBannerLabel, ViewSupportLogic.undoVisible(label) {
        UndoBanner(label: label).transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(GeometryReader { Color.clear.preference(key: PaneWidthKey.self, value: $0.size.width) })
    .onPreferenceChange(PaneWidthKey.self) { if $0 > 0 { paneWidth = $0 } }
    .onAppear {
      areaKeys.segments = ctx.segments; areaKeys.selected = ctx.selected; areaKeys.onSelect = chooseArea
      if !snapshot { areaKeys.install() }
      followFocus()
    }
    .onChange(of: ctx.segments) { _, new in areaKeys.segments = new }
    .onChange(of: ctx.selected) { _, new in areaKeys.selected = new }
    .onChange(of: state.focus?.id) { _, _ in followFocus() }
    .onDisappear { areaKeys.remove() }
  }

  private func areaEmptyBlock(_ ctx: TodayAreaLogic.Context) -> some View {
    let def = state.settings.taskCategories.first { $0.id == ctx.selected }
    return AreaEmptyBlock(name: areaName(ctx) ?? "", symbol: def?.symbol ?? "tray", elsewhere: ctx.elsewhere,
                          onCreate: { newTask(inArea: ctx.selected) }, onShowAll: { chooseArea(TodayAreaLogic.all) })
  }

  // MARK: Hinweise (selten, nur wenn etwas anliegt)

  @ViewBuilder private func notices(_ ctx: TodayAreaLogic.Context) -> some View {
    let items = VStack(alignment: .leading, spacing: 12) {
      if LicenseRules.showsHint(licenseState, dismissedOn: licenseHintDay, today: today) {
        HStack(spacing: 8) {
          Text(LicenseConfig.trialOverHint)
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          Spacer(minLength: 0)
          Button { licenseHintDay = today } label: { Image(systemName: "xmark").font(.system(size: 9)) }
            .buttonStyle(.plain).foregroundStyle(Theme.tertiary)
            .accessibilityLabel("Hinweis ausblenden")
        }
      }
      if customTimerOpen { CustomTimerRow(onStart: startTimer).transition(Theme.rowTransition) }
      if !state.timers.isEmpty { RunningTimersList(timers: state.timers, now: nowEnv, onCancel: cancelTimer) }
      if !state.pendingConfirmations.isEmpty { ConfirmationCards(pending: state.pendingConfirmations) }
      if !state.weeklyGoals.isEmpty { WeeklyGoalsCard(goals: state.weeklyGoals) }
      ForEach(state.birthdaysToday) { BirthdayRow(card: $0) }
      if !overview.missed.isEmpty { missedCard.transition(Theme.rowTransition) }
      let chatInbox = ViewSupportLogic.hiddenMessagesInbox(settings: state.settings, inbox: state.inbox)
      if !chatInbox.isEmpty { inboxSection(chatInbox) }
      // Mit Bereichen: je Konflikt eine Zeile, die der Filter nie verdeckt (3 Fälle); Konflikte anderer Tage bleiben im Banner.
      let bannerConflicts = ctx.barVisible ? overview.conflicts.filter { LocalTime.datePart($0.with.start) != today } : overview.conflicts
      ForEach(ctx.lines) { line in
        AreaConflictLineView(line: line, defs: state.settings.taskCategories, onOpen: { model.onOpenTab?(.calendar) })
      }
      if !bannerConflicts.isEmpty {
        Banner(symbol: "exclamationmark.triangle.fill",
               text: "Überschneidet sich mit " + bannerConflicts.map { CalendarLogic.describe($0.with, today: today) }
                 .joined(separator: ", "),
               tint: Theme.red)
      }
      let fixes = DayProposal.fixes(plan: state.plan, events: overview.eventsToday, settings: state.settings, now: now)
      ForEach(fixes, id: \.block.id) { PlanConflictFixRow(fix: $0) }
      if !overview.conflicts.isEmpty && fixes.isEmpty {
        Text("Termine aus deinem Kalender verschiebe ich nicht.").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
      if let msg = CalendarLogic.unreachableMessage(overview.unreachableCalendarSources) {
        Banner(symbol: "wifi.exclamationmark", text: "Kalender " + msg.prefix(1).lowercased() + msg.dropFirst(),
               tint: Theme.amber)
      }
    }
    if hasNotices { items.padding(.bottom, 4) }
  }

  private var hasNotices: Bool {
    !areaContext.lines.isEmpty || LicenseRules.showsHint(licenseState, dismissedOn: licenseHintDay, today: today) || customTimerOpen
      || !state.timers.isEmpty || !state.pendingConfirmations.isEmpty || !state.weeklyGoals.isEmpty
      || !state.birthdaysToday.isEmpty || !overview.missed.isEmpty || !overview.conflicts.isEmpty
      || !DayProposal.fixes(plan: state.plan, events: overview.eventsToday, settings: state.settings, now: now).isEmpty
      || CalendarLogic.unreachableMessage(overview.unreachableCalendarSources) != nil
      || !ViewSupportLogic.hiddenMessagesInbox(settings: state.settings, inbox: state.inbox).isEmpty
  }

  // MARK: Briefing (nur morgens, bis gehört oder gelesen)

  private var briefingRow: some View {
    let text = model.briefing?.text ?? TodayLogic.fallbackBriefing(state.overview)
    let playing = reading || state.speaking
    return RuhigRow(minHeight: 42, spacing: 9) {
      Button(action: toggleReading) {
        Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 11))
      }
      .buttonStyle(RoundIconButtonStyle(size: 28, tint: Theme.accent))
      .help(playing ? "Briefing anhalten" : "Briefing vorlesen")
      .accessibilityLabel(playing ? "Briefing anhalten" : "Briefing vorlesen")
      (Text("Briefing ").fontWeight(.semibold).foregroundColor(Theme.text)
        + Text(text).foregroundColor(Theme.secondary))
        .font(.system(size: 13))
        .lineLimit(briefingOpen ? nil : 1).truncationMode(.tail)
        .fixedSize(horizontal: false, vertical: briefingOpen)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(Theme.spring) { briefingOpen.toggle() } }
        .help(briefingOpen ? "Einklappen" : "Ganz lesen")
      Button("Gelesen") { markBriefingDone() }
        .buttonStyle(RuhigLinkStyle(muted: true))
        .accessibilityLabel("Briefing als gelesen markieren")
    }
  }

  /// „Als Nächstes“: ein ruhiger Vorschlag, ein Tipp startet den Fokus.
  private func nextUpRow(_ pick: WhatNowPick) -> some View {
    RuhigRow(minHeight: 42, spacing: 9) {
      Image(systemName: "arrow.right.circle").font(.system(size: 13)).foregroundStyle(Theme.accent)
      HStack(spacing: 5) {
        Text("Als Nächstes").fontWeight(.semibold).foregroundColor(Theme.text).fixedSize()
        Text(pick.task.title).foregroundColor(Theme.text).lineLimit(1).truncationMode(.tail)
        Text("· \(pick.reason)").foregroundColor(Theme.secondary).lineLimit(1).fixedSize()
      }
      .font(.system(size: 13))
      .frame(maxWidth: .infinity, alignment: .leading)
      Button("Starten") { startFocus(pick.task.id) }
        .buttonStyle(RuhigLinkStyle())
        .help("Startet den Fokus mit dieser Aufgabe")
        .accessibilityLabel("Fokus mit \(pick.task.title) starten")
    }
  }

  private func markBriefingDone() {
    withAnimation(Theme.spring) { storedBriefingDone = today }
    if reading || state.speaking { Task { await model.services.stopSpeaking(); reading = false; await model.refresh() } }
  }

  // MARK: Kopfzeilen-Menü

  /// Selten Gebrauchtes: Timer, Briefing noch einmal, Pause, Meeting, Wochenrückblick, Einstellungen.
  private var moreMenu: some View {
    let speaking = reading || state.speaking
    return Menu {
      ForEach(TodayLayoutLogic.menuEntries(focusMinutesToday: state.focusMinutesToday, musicIdle: state.nowPlaying == nil),
              id: \.self) { entry in
        switch entry {
        case .timer:
          Menu("Timer") {
            ForEach(ViewSupportLogic.timerPresets, id: \.self) { m in
              Button("\(m) Min") { startTimer(m) }.accessibilityLabel("\(m) Minuten Timer starten")
            }
            Divider()
            Button("Eigene Dauer…") { withAnimation(Theme.spring) { customTimerOpen.toggle() } }
          }
        case .readAloud:
          Button(TodayLayoutLogic.readAloudTitle(speaking: speaking), action: toggleReading)
        case .pause:
          Menu("Pause machen") {
            ForEach(PauseMenu.steps, id: \.self) { m in
              Button("\(m) Min") {
                Task { _ = await model.services.startBreak(minutes: m); await model.refresh() }
              }
            }
          }
        case .meeting:
          Button("Meeting mitschreiben") { startMeeting(nil, listen: true) }
        case .newTask:
          Button("Aufgabe anlegen …") {
            newTask(inArea: areaContext.selected)
          }
        case .weeklyReview:
          Button("Wochenrückblick") { Task { await model.services.openWeeklyReview() } }
        case .settings:
          Button("Arbeitszeiten und Kalender …") { model.onOpenTab?(.settings) }
        case .music:
          Button("Musik abspielen/pausieren") { mediaControl(.playPause) }
        case .focusStats:
          if let line = FocusLogic.todayLine(state.focusMinutesToday) { Text(line) }
        }
      }
    } label: {
      Image(systemName: "ellipsis")
        .font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary)
        .frame(width: 28, height: 28)
        .contentShape(Circle())
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .help("Mehr: Timer, Briefing, Pause, Meeting, Wochenrückblick")
    .accessibilityLabel("Mehr")
  }

  /// Während Lumi spricht, wird der Eintrag zum Stopp.
  private func toggleReading() {
    Task {
      if reading || state.speaking {
        await model.services.stopSpeaking()
        reading = false
      } else {
        reading = true
        await model.services.speakOverview()
      }
      await model.refresh()
    }
  }

  func startMeeting(_ e: CalendarEvent?, listen: Bool) {
    listenFirst = listen
    meeting = e.map(MeetingEntryLogic.brief) ?? MeetingEntryLogic.adhocBrief(now: now)
  }

  func complete(_ t: TabyTask) {
    withAnimation(Theme.pop) { _ = completing.insert(t.id) }
    Task {
      try? await Task.sleep(nanoseconds: 380_000_000)
      error = await ViewActions.setTaskDone(model, id: t.id, done: true)
      completing.remove(t.id)
    }
  }

  func startFocus(_ taskId: String?) {
    Task {
      let r = await model.services.startFocus(taskId: taskId, minutes: nil)
      await model.refresh()
      error = r.errorMessage
    }
  }

  // MARK: Timer

  /// Chat-Eingang kompakt, wenn der Reiter „Nachrichten“ ausgeblendet ist.
  private func inboxSection(_ items: [InboxItem]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      SectionHeader(symbol: "tray", title: "Eingang", count: items.count)
      ForEach(items) { item in
        HStack(spacing: 8) {
          Image(systemName: item.kind == .needsReply ? "arrowshape.turn.up.left.fill" : "clock")
            .font(.system(size: 11))
            .foregroundStyle(item.kind == .needsReply ? Theme.blue : Theme.tertiary)
            .frame(width: 16)
          VStack(alignment: .leading, spacing: 1) {
            Text(item.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
            Text("\(item.from) · \(item.channel)").font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
          }
          Spacer(minLength: 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
      }
    }
  }

  private func startTimer(_ minutes: Int) {
    customTimerOpen = false
    error = nil
    Task {
      let r = await model.services.startTimer(minutes: minutes, label: ViewSupportLogic.timerLabel)
      await model.refresh()
      error = r.errorMessage
    }
  }

  private func cancelTimer(_ id: String) {
    Task {
      await model.services.cancelTimer(id)
      await model.refresh()
    }
  }

  // MARK: Musik

  /// Solange etwas läuft: eine schmale Zeile mit Titel, Pause und Weiter; Tipp auf den Titel öffnet den Musik-Reiter.
  /// Läuft nichts Erkanntes, liegt „Musik abspielen/pausieren“ im „…“-Menü.
  @ViewBuilder private func nowPlayingCaption(_ np: NowPlaying?) -> some View {
    if let np {
      HStack(spacing: 6) {
        Button { model.onOpenTab?(.music) } label: {
          HStack(spacing: 6) {
            Image(systemName: np.playing ? "music.note" : "pause.fill").font(.system(size: 10, weight: .semibold))
            Text(np.artist.isEmpty ? np.title : "\(np.title) – \(np.artist)").lineLimit(1)
            Spacer(minLength: 0)
          }
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Musik öffnen")
        mediaButton(np.playing ? "pause.fill" : "play.fill", np.playing ? "Pause" : "Abspielen", .playPause)
        mediaButton("forward.fill", "Weiter", .next)
      }
      .padding(.horizontal, 4)
      .task { await model.services.musicRefreshNowPlaying() }
    } else {
      Color.clear.frame(width: 0, height: 0).task { await model.services.musicRefreshNowPlaying() }
    }
  }

  private func mediaControl(_ command: MediaCommand) {
    Task {
      let r = await model.services.mediaControl(command)
      error = r.errorMessage
      await model.refresh()
    }
  }

  private func mediaButton(_ symbol: String, _ label: String, _ command: MediaCommand) -> some View {
    Button { mediaControl(command) } label: { Image(systemName: symbol).font(.system(size: 10)) }
      .buttonStyle(RoundIconButtonStyle(size: 18))
      .help(label)
      .accessibilityLabel(label)
  }

  // MARK: Verpasst

  private var missedCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        StatusDot(color: Theme.amber)
        Text("Verpasst").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
        Text("während der Mac aus war").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        Spacer()
        Button {
          acknowledging = true
          Task {
            await ViewActions.acknowledgeMissed(model, ids: overview.missed.map(\.id))
            acknowledging = false
          }
        } label: {
          Label("Gesehen", systemImage: "checkmark")
        }
        .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        .disabled(acknowledging)
      }
      ForEach(overview.missed) { r in
        HStack(spacing: 8) {
          Image(systemName: icon(for: r.reminder.source)).font(.system(size: 11)).foregroundStyle(Theme.amber)
          Text(r.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
          Spacer()
          Text(GermanDate.time(r.reminder.dueAt) ?? GermanDate.short(r.reminder.dueAt))
            .font(.system(size: 11, design: .rounded)).foregroundStyle(Theme.tertiary)
        }
      }
    }
    .tabyCard()
  }

  private func icon(for s: ReminderSource) -> String {
    switch s {
    case .task: "checkmark.circle"
    case .event: "calendar"
    case .job: "clock.arrow.circlepath"
    }
  }
}

private struct PaneWidthKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Fälligkeits-Chip in Farbe der Dringlichkeit.
struct DueChipView: View {
  let info: DueChipInfo
  var body: some View {
    switch info.kind {
    case .overdue: Chip(text: info.label, symbol: "exclamationmark", tint: Theme.red)
    case .today: Chip(text: info.label, symbol: "clock", tint: Theme.amber)
    case .soon: Chip(text: info.label, tint: Theme.blue)
    case .later: Chip(text: info.label, tint: Theme.secondary)
    }
  }
}

/// Einfacher Umbruch-Layout (Kapseln in Zeilen).
struct WrapLayout: Layout {
  var spacing: CGFloat = 6

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 400
    var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
    for s in subviews {
      let sz = s.sizeThatFits(.unspecified)
      if x > 0 && x + sz.width > width { x = 0; y += rowH + spacing; rowH = 0 }
      x += sz.width + spacing
      maxX = max(maxX, x - spacing)
      rowH = max(rowH, sz.height)
    }
    return CGSize(width: proposal.width ?? maxX, height: y + rowH)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
    for s in subviews {
      let sz = s.sizeThatFits(.unspecified)
      if x > bounds.minX && x + sz.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
      s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
      x += sz.width + spacing
      rowH = max(rowH, sz.height)
    }
  }
}
