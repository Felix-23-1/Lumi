// Die Insel als reines SwiftUI (kein AppKit-Steuerelement), damit sie sich
// mit ImageRenderer fotografieren lässt. Eine schwarze Form (IslandShape)
// wächst federnd zwischen den Zuständen; das Maskottchen fliegt per
// matchedGeometryEffect vom Flügel in die Karte und zurück.
import SwiftUI
import TabyCore

/// Füllt das (übergroße, durchsichtige) Panel; die Insel sitzt oben mittig.
struct IslandRootView: View {
  @ObservedObject var store: IslandStore
  var animateEntrance = true

  var body: some View {
    IslandThemeHost(store: store, model: store.model) {
      ZStack(alignment: .top) {
        Color.clear
        IslandView(store: store, model: store.model, animateEntrance: animateEntrance)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .ignoresSafeArea()
    .environmentObject(store.model)
    .environment(\.mascotClock, store.now)
    .environment(\.islandIdleStill, store.mascotStill)
    .environment(\.mascotContextProvider, store.mascotContext)
  }
}

/// Setzt das Thema aus den Einstellungen (auch aus dem Vorschauzustand) und baut die Insel bei einem Wechsel neu.
private struct IslandThemeHost<Content: View>: View {
  @ObservedObject var store: IslandStore
  @ObservedObject var model: AppModel
  @ViewBuilder let content: () -> Content
  var body: some View {
    let s = store.appState?.settings
    return content().lumiTheme(ThemePalette.activate(s), insetCard: s?.insetCard ?? false)
      .environment(\.lumiSettings, s)
  }
}

struct IslandView: View {
  @ObservedObject var store: IslandStore
  @ObservedObject var model: AppModel
  var animateEntrance = true
  @Namespace private var ns
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.lumiInsetCard) private var insetCard

  /// Geschlossen bleibt die Notch schwarz; offen trägt die Insel das Thema (mit Karte: Rahmen s2).
  private var fill: Color {
    switch store.mode {
    case .closed, .peek: .black
    case .open where insetCard: Theme.palette.insetFrame
    default: Theme.palette.island
    }
  }

  var body: some View {
    let mode = store.mode
    let size = store.targetSize
    let ear = IslandMetrics.earRadius(mode)
    let shape = IslandShape(width: size.width, height: size.height,
                            bottomRadius: IslandMetrics.bottomRadius(mode), ear: ear)
    let light = LumiLightState.of(mood: store.mood, listening: store.appState?.listening != nil || model.listening
                                    || SpeechInterruptLogic.isSpeaking(state: store.appState, voiceSpeaking: VoiceChat.shared.speaking),
                                  focus: store.appState?.focus != nil)
    ZStack(alignment: .top) {
      if mode == .closed || mode == .peek {
        LumiSaum(shape: shape, state: light, settings: store.appState?.settings)
      }
      shape.fill(fill)
        .shadow(color: .black.opacity(mode == .closed ? 0 : 0.45), radius: 18, y: 8)
      ZStack(alignment: .top) {
        switch mode {
        case .closed, .peek:
          ClosedWings(store: store, model: model, ns: ns)
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.12)),
                                    removal: .opacity.animation(.easeIn(duration: 0.1))))
        case .greeting:
          GreetingCard(store: store, ns: ns)
            .transition(.opacity.animation(.easeOut(duration: 0.25)))
        case .capture:
          CaptureCard(store: store, ns: ns)
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.05)),
                                    removal: .opacity.animation(.easeIn(duration: 0.12))))
        case .flash:
          FlashCard(store: store, note: store.machine.flash ?? model.flash, ns: ns)
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.06)),
                                    removal: .opacity.animation(.easeIn(duration: 0.12))))
        case .open:
          OpenBoard(store: store, model: model, ns: ns, animateEntrance: animateEntrance)
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.05)),
                                    removal: .opacity.animation(.easeIn(duration: 0.12))))
        }
      }
      .frame(width: size.width, height: size.height, alignment: .top)
      .overlay(alignment: .bottom) {
        if mode == .open, let l = store.appState?.listening {
          ListeningStrip(listening: l, model: model).padding(.bottom, 6).transition(.opacity)
        }
      }
      .overlay {
        if store.dropTargeted { DropOverlay().transition(.opacity) }
      }
      .overlay(alignment: .top) {
        if mode == .open, store.appState?.settings.lightInside == true { LumiLamp(state: light, settings: store.appState?.settings).padding(.top, store.geometry.notchHeight) }
      }
      .overlay { if mode == .open { PaletteOverlay(store: store) } }
      .clipShape(shape)
    }
    .frame(width: size.width + 2 * ear, height: size.height, alignment: .top)
    .scaleEffect(mode == .open ? store.openScale : 1, anchor: .top)
    .contentShape(shape)
    .onTapGesture {
      if store.mode != .open && store.mode != .capture { store.click() }
    }
    .modifier(FileDrop(enabled: !snapshot, store: store))
  }
}

/// Datei-Drop auf die Insel. In Snapshots aus: ImageRenderer zeichnet `onDrop` als gelbe Fläche über den Rahmen (die „Ohren“).
private struct FileDrop: ViewModifier {
  let enabled: Bool
  let store: IslandStore
  func body(content: Content) -> some View {
    if enabled {
      content.onDrop(of: [.fileURL], isTargeted: Binding(get: { store.dropTargeted }, set: { store.setDropTargeted($0) })) { providers in
      guard !providers.isEmpty else { return false }
      Task { @MainActor in
        var paths: [String] = []
        for provider in providers.prefix(DropLogic.maxFiles) {
          if let url = await IslandDrop.fileURL(from: provider) { paths.append(url.path) }
        }
        store.handleDrop(paths: paths)
      }
      return true
    }
    } else { content }
  }
}

/// Lädt eine Datei-URL aus einem Drop (NSItemProvider → async).
private enum IslandDrop {
  static func fileURL(from provider: NSItemProvider) async -> URL? {
    await withCheckedContinuation { continuation in
      _ = provider.loadObject(ofClass: URL.self) { url, _ in
        continuation.resume(returning: url)
      }
    }
  }
}

/// Overlay beim Ziehen einer Datei über die Insel.
private struct DropOverlay: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .fill(Color.black.opacity(0.6))
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .strokeBorder(MascotMood.idle.color, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
      VStack(spacing: 6) {
        Image(systemName: "doc.badge.plus")
          .font(.system(size: 26, weight: .medium))
          .foregroundStyle(MascotMood.idle.color)
        Text("Datei loslassen – Lumi liest sie")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(.white)
      }
    }
    .padding(10)
    .allowsHitTesting(false)
  }
}

// MARK: - Geschlossen / Peek

private struct ClosedWings: View {
  @ObservedObject var store: IslandStore
  @ObservedObject var model: AppModel
  @ObservedObject private var voice = VoiceChat.shared
  let ns: Namespace.ID

  var body: some View {
    let g = store.geometry
    let peek = store.mode == .peek
    let wing = store.closedBare ? 0 : (peek ? IslandMetrics.peekWing : IslandMetrics.closedWing) + (store.bumped ? IslandMetrics.bumpWidth / 2 : 0)
    let lines = store.tickerLines
    let controls = peek ? store.peekActions : nil
    // Die Flügel bleiben in Notch-Höhe; Laufband und Bedienzeile liegen darunter, mittig unter der Notch.
    let rows = (lines.isEmpty ? 0 : IslandMetrics.tickerHeight) + (controls == nil ? 0 : IslandMetrics.tickerHeight)
    let h = store.targetSize.height - rows
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        // Links sitzt keine Figur mehr: Lumi ist der Saum an der Notch (LumiLight.swift).
        Color.clear
          .frame(width: wing, height: h)
        Spacer(minLength: g.notchWidth)
        indicatorSlot(peek: peek)
          .frame(width: wing, height: h)
      }
      if !lines.isEmpty {
        TickerStrip(lines: lines, large: peek)
          .frame(height: IslandMetrics.tickerHeight)
      }
      if let controls {
        PeekControls(actions: controls, model: model)
          .frame(height: IslandMetrics.tickerHeight)
      }
    }
  }

  /// Rechter Flügel. Läuft ein Timer, tickt die Anzeige jede Sekunde neu; sonst reicht der Stand.
  @ViewBuilder private func indicatorSlot(peek: Bool) -> some View {
    // Laufende Mitschrift hat Vorrang: die Aufnahme muss immer sichtbar sein.
    if let l = store.appState?.listening {
      ListeningBadge(listening: l, large: peek)
    } else if voice.active {
      // Gesprächsmodus läuft: Lumi hört zu, auch bei geschlossener Notch.
      VoiceListeningDot()
    } else if store.appState?.timers.isEmpty == false {
      TimelineView(.periodic(from: .now, by: 1)) { _ in indicator(peek: peek) }
    } else {
      indicator(peek: peek)
    }
  }

  private func indicator(peek: Bool) -> some View {
    ClosedIndicatorView(indicator: StatusRules.indicator(state: store.appState,
                                                         agentPending: !model.agentRequests.isEmpty,
                                                         isThinking: model.isThinking, now: store.wallClock()),
                        mood: store.mood, large: peek)
  }
}

/// Bedienzeile der Peek-Ansicht: Musik (Zurück, Abspielen/Pause, Weiter) und "Beitreten".
private struct PeekControls: View {
  let actions: PeekActions
  let model: AppModel

  var body: some View {
    HStack(spacing: 14) {
      if actions.media {
        mediaButton("backward.fill", "Zurück", .previous)
        mediaButton("playpause.fill", "Abspielen/Pause", .playPause)
        mediaButton("forward.fill", "Weiter", .next)
      }
      if let url = actions.join {
        Button { NSWorkspace.shared.open(url) } label: {
          Label("Beitreten", systemImage: "video.fill")
        }
        .help("Konferenz beitreten")
      }
    }
    .font(.system(size: 11, weight: .semibold, design: .rounded))
    .foregroundStyle(.white.opacity(0.9))
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity)
  }

  private func mediaButton(_ symbol: String, _ label: String, _ command: MediaCommand) -> some View {
    Button { Task { _ = await model.services.mediaControl(command) } } label: {
      Image(systemName: symbol)
        .frame(width: 24, height: 22)
        .contentShape(Rectangle())
    }
    .accessibilityLabel(label)
    .help(label)
  }
}

private struct ClosedIndicatorView: View {
  let indicator: ClosedIndicator
  let mood: MascotMood
  let large: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let font = Font.system(size: large ? 13 : 11, weight: .bold, design: .rounded)
    switch indicator {
    case .attention:
      Image(systemName: "exclamationmark.circle.fill")
        .font(.system(size: large ? 18 : 15, weight: .bold))
        .foregroundStyle(.white, MascotMood.alert.color)
        .symbolEffect(.pulse, isActive: !reduceMotion)
        .shadow(color: MascotMood.alert.color.opacity(0.8), radius: 6)
    case .thinking:
      Image(systemName: "ellipsis")
        .font(.system(size: large ? 16 : 13, weight: .heavy))
        .foregroundStyle(MascotMood.thinking.color)
        .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
    case .count(let n, let overdue):
      let c = overdue ? MascotMood.error.color : MascotMood.happy.color
      HStack(spacing: 4) {
        Circle().fill(c).frame(width: 6, height: 6).shadow(color: c, radius: 4)
        Text("\(n)").font(font).foregroundStyle(.white.opacity(0.9)).monospacedDigit()
      }
      .padding(.horizontal, 7).padding(.vertical, 3)
      .background(Capsule().fill(c.opacity(0.16)))
    case .calm:
      Circle().fill(mood.color).frame(width: 7, height: 7)
        .shadow(color: mood.color.opacity(0.9), radius: 5)
    case .focus(let session):
      FocusCountdown(session: session, large: large)
    case .timer(let remaining):
      HStack(spacing: 4) {
        Image(systemName: "timer").font(.system(size: large ? 12 : 10.5, weight: .bold))
        Text(FocusClock.format(remaining)).font(font).monospacedDigit()
      }
      .foregroundStyle(.white.opacity(0.92))
      .padding(.horizontal, 7).padding(.vertical, 3)
      .background(Capsule().fill(MascotMood.thinking.color.opacity(0.22)))
    }
  }
}

/// Laufband unter der Notch: eine Zeile mittig (optional mit SF-Symbol), alle 3,5 s rückt die nächste
/// von oben nach, die alte verschwindet nach unten. Bei einer Zeile statisch; bei Reduce Motion nur Überblendung.
private struct TickerStrip: View {
  let lines: [TickerLine]
  let large: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var index = 0

  var body: some View {
    // Die Uhr läuft am äußeren Container: `.id(index)` am Text würde sonst bei jedem Wechsel
    // die Aufgabe neu starten und den Zähler auf 0 zurücksetzen (Laufband stand still).
    let line = lines[index % lines.count]
    ZStack {
      HStack(spacing: 6) {
        if let symbol = line.symbol { Image(systemName: symbol) }
        Text(line.text)
      }
      .font(.system(size: large ? 14 : 13, weight: .semibold, design: .rounded))
      .foregroundStyle(.white.opacity(0.92))
      .lineLimit(1)
      .minimumScaleFactor(0.85)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .padding(.horizontal, 14)
      .id(index % lines.count)
        .transition(reduceMotion ? .opacity : .asymmetric(
          insertion: .move(edge: .top).combined(with: .opacity),
          removal: .move(edge: .bottom).combined(with: .opacity)))
    }
    .clipped()
    .task(id: lines.count) {
      guard lines.count > 1 else { return }
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(3.5))
        if Task.isCancelled { break }
        withAnimation(.smooth(duration: 0.7)) { index = (index + 1) % max(lines.count, 1) }
      }
    }
  }
}

// MARK: - Begrüßung

private struct GreetingCard: View {
  @ObservedObject var store: IslandStore
  let ns: Namespace.ID

  var body: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: store.geometry.notchHeight - 6)
      HStack(spacing: 16) {
        VStack(alignment: .leading, spacing: 3) {
          Text(store.greetingText)
            .font(.system(size: 20, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.ink)
          Text("Schön, dass du da bist.")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.ink.opacity(0.55))
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 30)
      .frame(maxHeight: .infinity)
    }
  }
}

// MARK: - Schnellerfassung

/// Maskottchen links, daneben das Erfassungsfeld (`QuickCaptureView`). Keine Reiterleiste;
/// die Höhe des Feldes wird gemessen und begrenzt (IslandMetrics.captureContentHeight).
private struct CaptureCard: View {
  @ObservedObject var store: IslandStore
  let ns: Namespace.ID

  var body: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: IslandMetrics.bandHeight(store.geometry))
      HStack(alignment: .center, spacing: 14) {
        Group {
          if let card = store.contextCard {
            ContextCaptureView(context: card, onDone: { store.close() })
          } else if store.researchOpen {
            ResearchCard(session: store.model.research, onDone: { store.close() }, onOpenNote: { id in
              store.model.focusedNoteId = id
              store.open(tab: .notes)
            })
          } else if let explain = store.explain {
            ExplainCard(state: explain, onAskInChat: {
              ChatController.shared.input = ExplainCardState.chatPrompt(for: explain.original)
              store.open(tab: .chat)
            }, onDone: { store.close() })
          } else {
            QuickCaptureView(onDone: { store.close() })
          }
        }
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(GeometryReader { geo in
            Color.clear.preference(key: CaptureHeightKey.self, value: geo.size.height)
          })
      }
      .padding(.horizontal, 22)
      .frame(maxHeight: .infinity)
      .onPreferenceChange(CaptureHeightKey.self) { v in
        MainActor.assumeIsolated { store.setCaptureHeight(v) }
      }
    }
  }
}

private struct CaptureHeightKey: PreferenceKey {
  static let defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: - Flash (Benachrichtigung)

private struct FlashCard: View {
  @ObservedObject var store: IslandStore
  let note: TabyNotification?
  let ns: Namespace.ID
  @State private var remaining: CGFloat = 1

  var body: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: store.geometry.notchHeight - 4)
      HStack(spacing: 14) {
        VStack(alignment: .leading, spacing: 3) {
          Text(note?.title ?? "Lumi")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .lineLimit(PostponeNudge.taskId(in: note) != nil ? 2 : 1)
          Text(note?.body ?? "")
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.ink.opacity(0.62))
            .lineLimit(2)
        }
        Spacer(minLength: 0)
        if note?.overrun == true {
          VStack(alignment: .trailing, spacing: 6) {
            Button("Fertig") { store.completeFlashTask() }
              .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
              .help("⌘⏎")
            HStack(spacing: 6) {
              Button("Noch 15 Min") { store.extendFlashTask(minutes: 15) }
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
              Button("Noch 30 Min") { store.extendFlashTask(minutes: 30) }
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
            }
          }
        } else if let meetingId = note?.meetingNotesId {
          HStack(spacing: 6) {
            Button("Weitermachen") { store.continueMeetingNotes(meetingId) }
              .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
              .help("Öffnet den Meeting-Chat mit der Liste, wie du sie verlassen hast")
            Button("Später") { store.snoozeMeetingNotes(meetingId) }
              .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
              .help("Lumi erinnert nach der eingestellten Zeit noch einmal")
          }
        } else if note?.mailReminder == true {
          VStack(alignment: .trailing, spacing: 6) {
            if store.mailReviewAllowed {
              Button("Mit Lumi durchgehen") { store.reviewMailsWithLumi() }
                .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
                .help("Öffnet den Chat und geht die Mails mit dir durch")
            }
            HStack(spacing: 6) {
              Button("Mails ansehen") { store.openMailFromFlash() }
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
              Button("Später") { store.dismissMailFlash() }
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
                .help("Lumi erinnert in 2 Stunden wieder")
            }
          }
        } else if let proposal = InboxActionRules.proposal(in: note) {
          VStack(alignment: .trailing, spacing: 6) {
            if proposal.kind == .event, let accept = InboxActionLogic.acceptLabel(proposal) {
              Button(accept) { store.acceptInboxProposal() }
                .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
                .help("Legt den Termin an, nachdem der Kalender noch einmal geprüft wurde")
            }
            HStack(spacing: 6) {
              Button("Antwort entwerfen") { store.draftInboxReply() }
                .buttonStyle(PillButtonStyle(kind: proposal.kind == .followUp ? .primary : .secondary, compact: true))
                .help("Öffnet einen Entwurf; gesendet wird erst nach deiner Bestätigung")
              Button("Später") { store.dismissMailFlash() }
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
            }
          }
        } else if PostponeNudge.isUndo(note) {
          Button("Rückgängig") { store.undoPostponeDrop() }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        } else if PostponeNudge.taskId(in: note) != nil {
          VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 6) {
              Button("Kleiner schneiden") { store.slicePostponed() }
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
                .fixedSize()
              Button("Fest einplanen") { store.schedulePostponed() }
                .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
                .fixedSize()
                .help("Legt die Aufgabe in die nächste freie Lücke")
            }
            HStack(spacing: 6) {
              Button("Nicht mehr fragen") { store.mutePostponed() }
                .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
                .fixedSize()
              Button("Streichen") { store.dropPostponed() }
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
                .fixedSize()
                .help("Löscht die Aufgabe; Rückgängig bleibt möglich")
            }
          }
        } else if NextUpLogic.isNextUp(note) {
          HStack(spacing: 6) {
            Button("Starten") { store.workOnFlashTask() }
              .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
              .help("Startet den Fokus mit dieser Aufgabe")
            Button("Später") { store.dismissMailFlash() }
              .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          }
        } else if note?.taskId != nil {
          VStack(alignment: .trailing, spacing: 6) {
            Button("Ich arbeite daran") { store.workOnFlashTask() }
              .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
              .help("Startet den Fokus mit dieser Aufgabe")
            HStack(spacing: 6) {
              Button("Erledigt") { store.completeFlashTask() }
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
                .help("⌘⏎")
              Button("In 10 Min") { store.snoozeFlashTask() }
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
            }
          }
        }
      }
      .padding(.horizontal, 24)
      .frame(maxHeight: .infinity)
      // Countdown bis zum Zuklappen (pausiert sichtbar, solange die Maus darauf liegt).
      GeometryReader { geo in
        Capsule().fill(store.mood.color.opacity(0.85))
          .frame(width: geo.size.width * remaining, height: 3)
      }
      .frame(height: 3)
      .padding(.horizontal, 26)
      .padding(.bottom, 10)
      .opacity(store.machine.mouseInside ? 0 : 1)
    }
    .onAppear {
      withAnimation(.linear(duration: store.machine.flashDuration)) { remaining = 0 }
    }
  }
}

// MARK: - Offen (Board)

/// Reiter der Seitenspalte (jeder Reiter genau einmal, siehe Prüfung).
enum OpenBoardTabs {
  /// Standardreihenfolge nach Gruppen: Täglich, Planen, Kommunikation, Extras; Einstellungen immer rechts.
  static let left: [TabyTab] = [.today, .chat, .activity, .tasks, .calendar, .notes, .mail, .messages]
  static let right: [TabyTab] = [.music, .agents, .mods, .notion, .network, .settings]

  /// Gespeicherte Reihenfolge; unbekannte und doppelte Namen fallen weg, fehlende Reiter
  /// (neue Versionen) hängen in Standardreihenfolge hinten an.
  static func ordered(_ saved: [String]) -> [TabyTab] {
    var seen = Set<TabyTab>()
    var out: [TabyTab] = []
    for raw in saved {
      guard let t = TabyTab(rawValue: raw), seen.insert(t).inserted else { continue }
      out.append(t)
    }
    for t in left + right where seen.insert(t).inserted { out.append(t) }
    return out
  }

  /// Alt+↑/↓: Nachbar von `current` in der Spalte, rundherum. Ist `current` nicht darin (unter „Mehr“),
  /// beginnt es vorn (abwärts) bzw. hinten (aufwärts). Leer: nil.
  static func adjacent(to current: TabyTab, in tabs: [TabyTab], step: Int) -> TabyTab? {
    guard !tabs.isEmpty else { return nil }
    let i = tabs.firstIndex(of: current) ?? (step > 0 ? -1 : 0)
    return tabs[((i + step) % tabs.count + tabs.count) % tabs.count]
  }

  /// Leiste: alle sichtbaren Reiter außer den ausgeblendeten; die liegen unter „Mehr“.
  /// Einstellungen lassen sich nicht ausblenden, damit man sie immer erreicht.
  static func bar(_ visible: [TabyTab], hidden: [String]) -> (primary: [TabyTab], more: [TabyTab]) {
    let h = Set(hidden).subtracting([TabyTab.settings.rawValue])
    return (visible.filter { !h.contains($0.rawValue) }, visible.filter { h.contains($0.rawValue) })
  }

  /// Gruppengrenze in der gespeicherten `tabOrder`: „group:N“ steht vor den Reitern der Gruppe N.
  static func marker(_ group: Int) -> String { "group:\(group)" }

  /// Gruppe eines Reiters nach der gespeicherten Reihenfolge: der letzte Marker davor. Ohne Marker (alte
  /// Reihenfolgen, neue Reiter) gilt die Spec-Gruppe. Einstellungen bleiben immer in System.
  static func group(_ t: TabyTab, saved: [String]) -> Int {
    guard t != .settings else { return 4 }
    var current: Int?
    for raw in saved {
      if raw.hasPrefix("group:"), let g = Int(raw.dropFirst(6)), movable(g) { current = g }
      else if raw == t.rawValue { return current ?? group(t) }
    }
    return group(t)
  }

  /// Reiter nach Gruppe (Tag, Kommunikation, Arbeit, Mehr, System), jede Gruppe einmal. Ein Reiter liegt in der
  /// Gruppe, in die er gezogen wurde (`saved`); die Reihenfolge von `tabs` bleibt innerhalb der Gruppe.
  static func grouped(_ tabs: [TabyTab], saved: [String]) -> [(group: Int, tabs: [TabyTab])] {
    Dictionary(grouping: tabs) { group($0, saved: saved) }.sorted { rank($0.key) < rank($1.key) }.map { (group: $0.key, tabs: $0.value) }
  }

  /// Reihenfolge, wie die Spalte sie zeigt (für ⌘1…⌘9 und Alt+↑/↓).
  static func columnOrder(_ tabs: [TabyTab], saved: [String]) -> [TabyTab] { grouped(tabs, saved: saved).flatMap(\.tabs) }

  /// Neue `tabOrder`, nachdem `from` vor `target` (bzw. ohne Ziel an den Anfang von `group`) gezogen wurde,
  /// mit Gruppenmarkern. nil: nichts zu tun (Einstellungen, auf sich selbst, System).
  static func move(_ from: TabyTab, before target: TabyTab?, group: Int, saved: [String]) -> [String]? {
    guard from != .settings, from != target, target != .settings, movable(group) else { return nil }
    var cols = Dictionary(grouping: ordered(saved).filter { $0 != from }) { self.group($0, saved: saved) }
    var dest = cols[group] ?? []
    dest.insert(from, at: target.flatMap { dest.firstIndex(of: $0) } ?? 0)
    cols[group] = dest
    return Set(Array(0...4) + cols.keys).sorted { rank($0) < rank($1) }
      .flatMap { g in [marker(g)] + (cols[g] ?? []).map(\.rawValue) }
  }

  /// Rechtsklick „Nach oben/unten“: eine Stelle innerhalb der eigenen Gruppe. nil: schon am Rand oder Einstellungen.
  /// shortcut: zählt ausgeblendete Reiter mit (unter „Mehr“), dann braucht es einen Klick mehr.
  static func shift(_ t: TabyTab, by step: Int, saved: [String]) -> [String]? {
    let g = group(t, saved: saved)
    let col = ordered(saved).filter { group($0, saved: saved) == g }
    guard let i = col.firstIndex(of: t) else { return nil }
    if step < 0 { return i > 0 ? move(t, before: col[i - 1], group: g, saved: saved) : nil }
    return i + 1 < col.count ? move(col[i + 1], before: t, group: g, saved: saved) : nil
  }

  /// Gruppen, in die man Reiter legen kann: die vier festen und eigene ab 5 (4 = System, fest).
  static func movable(_ g: Int) -> Bool { g >= 0 && g != 4 }
  /// Reihenfolge der Gruppen: feste, dann eigene, System zuletzt.
  static func rank(_ g: Int) -> Int { g == 4 ? Int.max : g }

  /// Titel der Gruppen (Index wie `group(_:)`); `names` aus `tabGroupNames` ("N=Name") überschreibt.
  static func groupTitle(_ group: Int, names: [String] = []) -> String {
    if let n = customName(group, names: names) { return n }
    return group <= 4 ? ["Tag", "Kommunikation", "Arbeit", "Mehr", "System"][max(group, 0)] : "Gruppe \(group - 4)"
  }

  static func customName(_ group: Int, names: [String]) -> String? {
    let prefix = "\(group)="
    return names.last { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }.flatMap { $0.isEmpty ? nil : $0 }
  }

  /// Eigene Gruppen (ab 5): benannt oder mit Reitern belegt.
  static func customGroups(names: [String], saved: [String]) -> [Int] {
    let named = names.compactMap { Int($0.split(separator: "=", maxSplits: 1).first ?? "") }
    let used = saved.compactMap { $0.hasPrefix("group:") ? Int($0.dropFirst(6)) : nil }
    return Set(named + used).filter { $0 >= 5 }.sorted()
  }

  /// Neue Gruppe: nächste freie Nummer ab 5, mit Namen.
  static func addGroup(_ name: String, names: [String], saved: [String]) -> (group: Int, names: [String]) {
    let g = (customGroups(names: names, saved: saved).max() ?? 4) + 1
    return (g, rename(g, to: name, names: names))
  }

  static func rename(_ group: Int, to name: String, names: [String]) -> [String] {
    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
    let kept = names.filter { !$0.hasPrefix("\(group)=") }
    return clean.isEmpty ? kept : kept + ["\(group)=\(String(clean.prefix(24)))"]
  }

  /// Eigene Gruppe löschen: ihre Reiter gehen in ihre Spec-Gruppe zurück, Name und Marker fallen weg.
  static func removeGroup(_ group: Int, names: [String], saved: [String]) -> (names: [String], order: [String]) {
    guard group >= 5 else { return (names, saved) }
    var order = saved
    for t in ordered(saved) where self.group(t, saved: order) == group {
      order = move(t, before: nil, group: self.group(t), saved: order) ?? order
    }
    return (names.filter { !$0.hasPrefix("\(group)=") }, order.filter { $0 != marker(group) })
  }

  /// Gruppe eines Reiters für die Gruppierung in der Seitenspalte: Tag, Kommunikation, Arbeit, Mehr, Einstellungen.
  static func group(_ t: TabyTab) -> Int {
    switch t {
    case .today, .chat, .activity: 0
    case .messages, .mail, .agents: 1
    case .tasks, .notes, .calendar: 2
    case .music, .mods, .network, .notion: 3
    case .settings: 4
    }
  }

  /// Kleiner Punkt am Reiter: dort wartet etwas („Antwort nötig“ im Eingang, ungelesene Chats, Update am Zahnrad).
  static func needsAttention(_ t: TabyTab, state: AppState?) -> Bool {
    guard let s = state else { return false }
    switch t {
    case .settings: return s.update != nil
    case .mail: return s.inbox.contains { $0.channel == "Mail" && $0.kind == .needsReply }
    case .messages:
      return s.inbox.contains { $0.channel != "Mail" && $0.kind == .needsReply }
        || s.messengerConversations.contains { $0.unread > 0 && !$0.muted }
    default: return false
    }
  }

  /// Zahl an der Kapsel: ungelesene Mails bzw. offene Antworten und ungelesene Chats (größerer Wert, damit nichts doppelt zählt).
  static func unreadCount(_ t: TabyTab, state: AppState?) -> Int {
    guard let s = state else { return 0 }
    switch t {
    case .mail:
      guard s.settings.mailEnabled else { return 0 }
      let replies = s.inbox.filter { $0.channel == "Mail" && $0.kind == .needsReply }.count
      return max(s.mail?.unread ?? 0, replies)
    case .messages:
      let replies = s.inbox.filter { $0.channel != "Mail" && $0.kind == .needsReply }.count
      let unread = s.messengerConversations.filter { !$0.muted }.reduce(0) { $0 + $1.unread }
      return max(replies, unread)
    default: return 0
    }
  }

  /// „Mehr“ ist hervorgehoben, wenn der gezeigte Reiter ausgeblendet ist.
  static func moreActive(current: TabyTab, hidden: [String], dayStartPrompt: Bool) -> Bool {
    current != .settings && hidden.contains(current.rawValue) && !dayStartPrompt
  }
}

/// Einheitlicher Symbolstil in der Leiste: nur Kontur-Symbole (Fill-Varianten fallen weg).
enum TabSymbol {
  static func name(_ t: TabyTab) -> String { t.symbol.replacingOccurrences(of: ".fill", with: "") }
}

private struct OpenBoard: View {
  @ObservedObject var store: IslandStore
  @ObservedObject var model: AppModel
  let ns: Namespace.ID
  let animateEntrance: Bool
  @State private var appeared: Bool
  @Namespace private var tabNS
  @Environment(\.tabyNow) private var nowEnv

  init(store: IslandStore, model: AppModel, ns: Namespace.ID, animateEntrance: Bool) {
    self.store = store; self.model = model; self.ns = ns; self.animateEntrance = animateEntrance
    _appeared = State(initialValue: !animateEntrance)
  }

  /// Reiter, über dem gerade ein gezogener Reiter schwebt (Hervorhebung).
  @State private var dropTarget: TabyTab?
  /// Verschiebung des Griffs beim Ziehen (folgt dem Zeiger mit Widerstand, federt zurück).
  /// Zeiger über der Seitenspalte bzw. Reiter unter dem Zeiger.
  @State private var hoverSidebar = false
  @State private var hoverTab: TabyTab?
  @State private var hoverHeader = false
  @FocusState private var focusedTab: TabyTab?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.lumiInsetCard) private var insetCard
  /// Pillen-Kugel des Chats (nil = Chat nicht sichtbar) und Flugfortschritt der einzigen Lumi (0 Seite, 1 Pille).
  @State private var pillFrame: CGRect?
  @State private var hop: CGFloat = 0

  private var docked: Bool {
    LumiSpot.of(chatShown: store.tab == .chat || store.splitTab == .chat, open: true, pillLaidOut: pillFrame != nil) == .pill
  }

  private func figure(still: Bool, low: Bool) -> some View {
    // Die Figur in der Chat-Pille; im leeren Chat begrüßt sie groß im Verlauf, hier bleibt dann nichts.
    let chatEmpty = (store.appState?.messages.isEmpty ?? true) && !model.isThinking
    // Im Hermes-Chat sitzt in der Pille die Scheibe von Hermes; die Kugel gehört Lumi und bleibt weg.
    let hermesChat = store.appState.map { st in st.chatThreads.first { $0.id == st.activeChatThreadId }?.kind == .hermes } ?? false
    return LumiFigure(mood: model.isThinking ? .thinking : store.mood == .error ? .error : .idle, size: 32,
                      time: snapshot ? 0 : nil)
      .opacity(chatEmpty || hermesChat ? 0 : 1)
      .frame(width: 38, height: 38)
      .padding(.leading, 13).padding(.top, 17)
  }

  /// Tagesstatus oben in der Spalte; Fokus und Timer ticken jede Sekunde.
  @ViewBuilder private func statusHead(expanded: Bool) -> some View {
    let ticks = store.appState?.focus != nil || store.appState?.timers.isEmpty == false
    if ticks {
      TimelineView(.periodic(from: .now, by: 1)) { _ in statusButton(expanded: expanded) }
    } else {
      statusButton(expanded: expanded)
    }
  }

  private func statusButton(expanded: Bool) -> some View {
    SidebarStatusView(
      status: SidebarStatus.make(state: store.appState, agentPending: !model.agentRequests.isEmpty,
                                 isThinking: model.isThinking, now: store.wallClock()),
      expanded: expanded) { store.selectTab($0) }
  }

  /// Die einzige Lumi: Trefferfläche 38 × 38 bei x 13 / y 17, gezeichnet 32 pt (Spec 3.2); über der Spalte, nie abgeschnitten.
  /// Im Chat fliegt sie in die Pille (Spec 1/9); der Platz oben links bleibt leer.
  @ViewBuilder private var lumi: some View {
    let t: CGFloat = snapshot ? (docked ? 1 : 0) : hop
    let c = pillFrame.map { CGPoint(x: $0.midX - 32, y: $0.midY - 36) } ?? .zero
    let dockedStill = ChatView.mascotStill(snapshot: snapshot, idleStill: store.mascotStill, thinking: model.isThinking, listening: model.listening)
    // Kein Flug von oben links mehr (dort sitzt der Tagesstatus): die Figur blendet in der Pille ein.
    figure(still: dockedStill, low: true).opacity(t).allowsHitTesting(t >= 0.5)
      .offset(x: c.x, y: c.y)
  }

  /// Breite der ersten Fläche: 680 allein, 470 neben einer zweiten Fläche.
  private var paneW: CGFloat { store.splitActive ? TabLayout.contentWidth : IslandMetrics.paneWidth }

  /// „Innenfläche als Karte“ (pfirsich-skizze.html): helle Karte mit Radius 18 und Haarlinie, links 68 / rechts 14 pt
  /// vom Inselrand; Seitenspalte und Notch-Streifen bleiben auf dem Rahmen.
  private var insetBackground: some View {
    RoundedRectangle(cornerRadius: 18, style: .continuous)
      .fill(Theme.palette.insetCard)
      .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
      .padding(.leading, -(IslandMetrics.cardInset - 4))
      .padding(.trailing, 14 - IslandMetrics.cardInset)
      .accessibilityHidden(true)
  }

  /// Flow-Kurve des Mockups (cubic-bezier .22,.7,.2,1).
  private func flow(_ seconds: Double) -> Animation { .timingCurve(0.22, 0.7, 0.2, 1, duration: seconds) }

  var body: some View {
    let g = store.geometry
    // Optionale Reiter (Netzwerk) erscheinen nur, wenn sie in den Einstellungen an sind.
    let settings = store.appState?.settings
    let visible = IslandExpansionRules.visible(OpenBoardTabs.ordered(settings?.tabOrder ?? []), settings: settings)
    let (primary, more) = OpenBoardTabs.bar(visible, hidden: settings?.hiddenTabs ?? [])
    ZStack(alignment: .topLeading) {
      VStack(spacing: 0) {
        // Streifen neben der Notch bleibt leer.
        Color.clear.frame(height: IslandMetrics.bandHeight(g))
        card
          .background { if insetCard { insetBackground } }
          .padding(.leading, IslandMetrics.sidebarWidth + IslandMetrics.cardInset)
          .padding(.trailing, IslandMetrics.cardInset)
          .padding(.top, IslandMetrics.cardTopGap)
          .environment(\.lumiHandoff, true)
        Spacer(minLength: 0)
      }
      .padding(.bottom, IslandMetrics.bottomInset)
      sidebar(primary: primary, more: more)
      lumi
    }
    .coordinateSpace(name: "lumiIsland")
    .onPreferenceChange(LumiPillFrameKey.self) { if pillFrame != $0 { pillFrame = $0 } }
    .onChange(of: docked) { _, d in
      withAnimation(Theme.ease(LumiSpot.duration(reduceMotion: reduceMotion))) { hop = d ? 1 : 0 }
    }
    .onAppear {
      guard !appeared else { return }
      appeared = true
    }
  }

  // MARK: Seitenspalte

  /// Seitenspalte links: 64 pt mit Symbolen; bei Hover oder Tastaturfokus 208 pt mit Namen, über dem Inhalt.
  private func sidebar(primary: [TabyTab], more: [TabyTab]) -> some View {
    let expanded = hoverSidebar || focusedTab != nil || store.previewSidebarExpanded
    let list = primary.filter { $0 != .settings }
    let saved = store.appState?.settings.tabOrder ?? []
    let bodyAnim: Animation = reduceMotion ? .easeInOut(duration: 0.18) : flow(0.32)
    return VStack(spacing: 0) {
      // Kopfzeile auf Höhe des Seitentitels: der Tagesstatus (schmal nur das Symbol).
      Color.clear.frame(height: 59)
      statusHead(expanded: expanded)
      let order = OpenBoardTabs.columnOrder(primary, saved: saved)
      let rows = VStack(spacing: 0) {
        ForEach(Array(OpenBoardTabs.grouped(list, saved: saved).enumerated()), id: \.element.group) { gi, g in
          headerDrop(groupHeader(g.group, expanded: expanded), group: g.group)
          ForEach(Array(g.tabs.enumerated()), id: \.element) { i, t in
            navItem(t, number: order.firstIndex(of: t).map { $0 + 1 }, expanded: expanded)
              .id(t)
              .stagger(appeared, gi * 3 + i)
          }
        }
      }
      if snapshot {
        // ImageRenderer kann keine ScrollView zeichnen.
        rows.frame(maxHeight: .infinity, alignment: .top)
      } else {
        ScrollViewReader { proxy in
          ScrollView(.vertical, showsIndicators: false) { rows }
            .onChange(of: store.tab) { _, t in
              withAnimation(bodyAnim) { proxy.scrollTo(t) }
            }
        }
      }
      // Unten: ausgeblendete Reiter („Mehr“) und Einstellungen.
      VStack(spacing: 0) {
        if !more.isEmpty { moreItem(more, expanded: expanded) }
        StopSideItem(center: model.stop, expanded: expanded, height: IslandMetrics.sidebarItemHeight)
        if primary.contains(.settings) {
          groupHeader(OpenBoardTabs.group(.settings), expanded: expanded)
          navItem(.settings, number: order.firstIndex(of: .settings).map { $0 + 1 }, expanded: expanded)
        }
      }
      .padding(.bottom, 20)
    }
    .padding(.horizontal, 12)
    .frame(width: expanded ? IslandMetrics.sidebarExpandedWidth : IslandMetrics.sidebarWidth, alignment: .leading)
    .frame(maxHeight: .infinity)
    .background(alignment: .leading) {
      // Fläche s1 (laut Spec) mit weichem Rand; die untere linke Ecke folgt der Insel.
      UnevenRoundedRectangle(bottomLeadingRadius: IslandMetrics.bottomRadius(.open), bottomTrailingRadius: 18,
                             topTrailingRadius: 18)
        .fill(Theme.card)
        .overlay(UnevenRoundedRectangle(bottomLeadingRadius: IslandMetrics.bottomRadius(.open), bottomTrailingRadius: 18,
                                        topTrailingRadius: 18).strokeBorder(Theme.cardStroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 14, x: 6)
        .opacity(expanded ? 1 : 0)
        .animation(reduceMotion ? .easeInOut(duration: 0.18) : flow(0.32), value: expanded)
    }
    .contentShape(Rectangle())
    .onHover { hoverSidebar = $0 }
    .animation(reduceMotion ? nil : flow(0.32), value: expanded)
    .animation(reduceMotion ? .easeInOut(duration: 0.18) : flow(0.24), value: store.tab)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Seiten")
  }

  /// Gruppenkopf als Ablage: der gezogene Reiter wird erster der Gruppe (in Snapshots aus, siehe Datei-Drop).
  @ViewBuilder private func headerDrop<V: View>(_ header: V, group: Int) -> some View {
    if snapshot { header } else {
      header.dropDestination(for: String.self) { items, _ in moveTab(items, onto: nil, group: group) }
        .contextMenu { if group != 4 { groupMenu(group) } }
    }
  }

  /// Gruppentitel (ausgefahren) bzw. feine Linie (eingefahren) über den Reitern einer Gruppe.
  private func groupHeader(_ group: Int, expanded: Bool) -> some View {
    let title = OpenBoardTabs.groupTitle(group, names: store.appState?.settings.tabGroupNames ?? [])
    return Text(title.uppercased())
      .font(.system(size: 10, weight: .semibold))
      .tracking(0.4)
      .foregroundStyle(Theme.tertiary)
      .lineLimit(1)
      .opacity(expanded ? 1 : 0)
      .padding(.horizontal, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(height: 24)
      .overlay(alignment: .leading) {
        Rectangle().fill(Theme.cardStroke).frame(width: 14, height: 1).offset(x: 13)
          .opacity(expanded ? 0 : 1)
      }
      .accessibilityLabel(title)
      .accessibilityAddTraits(.isHeader)
  }

  /// Gleitende Markierung des aktiven Reiters: Fläche mit 2-pt-Akzentbalken links.
  @ViewBuilder private func indicator(expanded: Bool) -> some View {
    let mark = ZStack(alignment: .leading) {
      RoundedRectangle(cornerRadius: 8, style: .continuous).fill(expanded || insetCard ? Theme.surface3 : Theme.surface2)
      if expanded { Capsule().fill(Theme.blue).frame(width: 2).padding(.vertical, 8) }
    }
    // Eingeklappt bleibt die Markierung innerhalb der Seitenspalte (kein Überstand auf die Karte).
    .frame(maxWidth: expanded ? .infinity : IslandMetrics.sidebarWidth - 20, alignment: .leading)
    if reduceMotion { mark.transition(.opacity) } else { mark.matchedGeometryEffect(id: "activeTab", in: tabNS) }
  }

  /// Zählkapsel neben dem Symbol (grau, ohne Akzentfarbe): Zahl, ab 100 „99+“.
  private func unreadCapsule(_ n: Int) -> some View {
    Text(n > 99 ? "99+" : "\(n)")
      .font(.system(size: 11, weight: .medium))
      .monospacedDigit()
      .foregroundStyle(Theme.text)
      .padding(.horizontal, 5)
      .frame(minWidth: 18, minHeight: 16)
      .background(Capsule().fill(Theme.surface3))
      .transition(.opacity)
  }

  @ViewBuilder private func navItem(_ t: TabyTab, number: Int?, expanded: Bool) -> some View {
    let active = store.tab == t && store.appState?.dayStartPrompt != true
    let agentsWaiting = t == .agents && !model.agentRequests.isEmpty
    let attention = agentsWaiting || (t != .agents && OpenBoardTabs.needsAttention(t, state: store.appState))
    let count = OpenBoardTabs.unreadCount(t, state: store.appState)
    let lit = active
    let item = Button {
      store.selectTab(t)
    } label: {
      HStack(spacing: 12) {
        // Runder Rahmen in der Symbolfarbe: alle Symbole gleich groß und mittig.
        Image(systemName: TabSymbol.name(t))
          .font(.system(size: 14))
          .foregroundStyle(lit ? Theme.text : Theme.tertiary)
          .frame(width: 28, height: 28)
          .background { if active && !expanded { Circle().fill(Theme.surface3) } }
          // Punkt rechts neben dem Symbol, mittig – nicht darüber gequetscht.
          .overlay(alignment: .trailing) {
            if attention && count == 0 {
              let c = agentsWaiting ? MascotMood.alert.color : MascotMood.idle.color
              Circle().fill(c).frame(width: 6, height: 6).shadow(color: c, radius: 3).offset(x: 6)
            }
          }
          .overlay(alignment: .topTrailing) { if count > 0 && !expanded { unreadCapsule(count).offset(x: 12, y: -6) } }
        Text(t.title)
          .font(.system(size: 13, weight: active ? .semibold : .regular))
          .foregroundStyle(lit ? Theme.text : Theme.secondary)
          .lineLimit(1)
          .opacity(expanded ? 1 : 0)
          .animation(reduceMotion ? .easeInOut(duration: 0.18) : flow(0.18), value: expanded)
        Spacer(minLength: 0)
        if count > 0 && expanded { unreadCapsule(count) }
      }
      .padding(.horizontal, 12)
      .frame(height: IslandMetrics.sidebarItemHeight)
      .background { if active && expanded { indicator(expanded: expanded) } }
      .overlay {
        if dropTarget == t { RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.tertiary, lineWidth: 1) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .focused($focusedTab, equals: t)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hoverTab == t && !active ? Theme.surface3 : Color.clear))
    .onHover { inside in if inside { hoverTab = t } else if hoverTab == t { hoverTab = nil } }
    .help((t == .settings && store.appState?.update != nil ? "Update verfügbar" : t.title) + (number.map { "  ⌘\($0)" } ?? ""))
    .accessibilityLabel(count > 0 ? "\(t.title), \(count) ungelesen" : attention ? "Hier ist etwas zu tun: \(t.title)" : t.title)
    .accessibilityAddTraits(active ? .isSelected : [])
    if snapshot {
      item
    } else {
      item
        .draggable(t.rawValue)
        .dropDestination(for: String.self) { items, _ in
          moveTab(items, onto: t, group: OpenBoardTabs.group(t, saved: store.appState?.settings.tabOrder ?? []))
        } isTargeted: { targeted in
          if targeted { dropTarget = t } else if dropTarget == t { dropTarget = nil }
        }
        .contextMenu { if t != .settings { arrangeMenu(t) } }
    }
  }

  /// Rechtsklick auf einen Reiter: verschieben ohne Ziehen.
  @ViewBuilder private func arrangeMenu(_ t: TabyTab) -> some View {
    let saved = store.appState?.settings.tabOrder ?? []
    let current = OpenBoardTabs.group(t, saved: saved)
    Button("Nach oben") { saveOrder(OpenBoardTabs.shift(t, by: -1, saved: saved)) }
      .disabled(OpenBoardTabs.shift(t, by: -1, saved: saved) == nil)
    Button("Nach unten") { saveOrder(OpenBoardTabs.shift(t, by: 1, saved: saved)) }
      .disabled(OpenBoardTabs.shift(t, by: 1, saved: saved) == nil)
    let names = store.appState?.settings.tabGroupNames ?? []
    Menu("In Gruppe") {
      ForEach([0, 1, 2, 3] + OpenBoardTabs.customGroups(names: names, saved: saved), id: \.self) { g in
        Button(OpenBoardTabs.groupTitle(g, names: names)) { saveOrder(OpenBoardTabs.move(t, before: nil, group: g, saved: saved)) }
          .disabled(g == current)
      }
      Divider()
      Button("Neue Gruppe") {
        let added = OpenBoardTabs.addGroup("Neue Gruppe", names: names, saved: saved)
        saveOrder(OpenBoardTabs.move(t, before: nil, group: added.group, saved: saved), names: added.names)
      }
    }
    Divider()
    Button("Gruppen bearbeiten …") { SettingsEntry.show(.notch); store.selectTab(.settings) }
  }

  /// Rechtsklick auf einen Gruppenkopf: umbenennen (in den Einstellungen, dort gibt es ein Textfeld), eigene löschen.
  @ViewBuilder private func groupMenu(_ group: Int) -> some View {
    Button("Umbenennen …") { SettingsEntry.show(.notch); store.selectTab(.settings) }
    if group >= 5 {
      Button("Gruppe auflösen", role: .destructive) {
        let r = OpenBoardTabs.removeGroup(group, names: store.appState?.settings.tabGroupNames ?? [],
                                          saved: store.appState?.settings.tabOrder ?? [])
        saveOrder(r.order, names: r.names)
      }
    }
  }

  /// „Mehr“: Menü mit den in den Einstellungen ausgeblendeten Reitern.
  @ViewBuilder private func moreItem(_ more: [TabyTab], expanded: Bool) -> some View {
    let active = OpenBoardTabs.moreActive(current: store.tab, hidden: store.appState?.settings.hiddenTabs ?? [],
                                          dayStartPrompt: store.appState?.dayStartPrompt == true)
    let label = moreLabel(active: active, expanded: expanded)
    if snapshot { label } else {
      // Das Menü malt seine Beschriftung selbst (gekürzt, ohne Innenabstand): nur als unsichtbare Klickfläche.
      label.overlay {
        Menu {
          ForEach(more) { t in
            Button { store.selectTab(t) } label: { Label(t.title, systemImage: TabSymbol.name(t)) }
          }
          Divider()
          Button {
            SettingsEntry.show(.notch)
            store.selectTab(.settings)
          } label: { Label("Reiter anordnen …", systemImage: "slider.horizontal.3") }
        } label: { Color.clear.frame(maxWidth: .infinity).frame(height: IslandMetrics.sidebarItemHeight) }
          .menuStyle(.borderlessButton)
          .menuIndicator(.hidden)
          .opacity(0.02)
          .help("Mehr")
          .accessibilityLabel("Mehr")
      }
    }
  }

  private func moreLabel(active: Bool, expanded: Bool) -> some View {
      HStack(spacing: 12) {
        Image(systemName: "ellipsis")
          .font(.system(size: 14))
          .foregroundStyle(active ? Theme.text : Theme.tertiary)
          .frame(width: 16)
        Text("Mehr")
          .font(.system(size: 13, weight: active ? .semibold : .regular))
          .foregroundStyle(active ? Theme.text : Theme.secondary)
          .opacity(expanded ? 1 : 0)
          .animation(reduceMotion ? .easeInOut(duration: 0.18) : flow(0.18), value: expanded)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 12)
      .frame(height: IslandMetrics.sidebarItemHeight)
      .background { if active { indicator(expanded: expanded) } }
      .contentShape(Rectangle())
  }

  /// Zieht einen Reiter vor den Ziel-Reiter (auch in eine andere Gruppe) bzw. auf einen Gruppenkopf (erster der Gruppe)
  /// und speichert Reihenfolge und Gruppe.
  private func moveTab(_ items: [String], onto target: TabyTab?, group: Int) -> Bool {
    let saved = store.appState?.settings.tabOrder ?? []
    guard let raw = items.first, let from = TabyTab(rawValue: raw),
          let order = OpenBoardTabs.move(from, before: target, group: group, saved: saved) else { return false }
    dropTarget = nil
    saveOrder(order)
    return true
  }

  private func saveOrder(_ order: [String]?, names: [String]? = nil) {
    guard let order else { return }
    Task {
      _ = await model.services.updateSettings(SettingsPatch(tabOrder: order, tabGroupNames: names), apiKey: nil)
      await model.refresh()
    }
  }

  private var card: some View {
    let state = store.appState
    let kind = IslandCardRules.kind(dayStart: state?.dayStartPrompt == true,
                                    dayEnd: state?.dayEndPrompt == true,
                                    weeklyReview: IslandCardRules.weeklyShown(state),
                                    meeting: store.meetingCard != nil)
    let title = kind.title(tab: store.tab)
    var lines: [String]
    switch kind {
    case .dayStart: lines = ["Bereit für den Tag?"]
    case .dayEnd: lines = ["Was bleibt offen?"]
    case .weeklyReview: lines = ["Rückblick & Ziele"]
    case .meeting:
      if let m = store.meetingCard {
        lines = [m.phase == .upcoming ? MeetingLogic.countdownLine(m, now: NowResolver.now(nowEnv))
                 : "Nachbereitung"]
      } else {
        lines = []
      }
    case .tab:
      lines = StatusRules.lines(tab: store.tab, state: state, agentRequests: model.agentRequests.count,
                                isThinking: model.isThinking, now: store.wallClock())
    }
    if let focus = state?.focus, kind == .tab {
      lines = [FocusClock.statusLine(focus, now: Date())] + lines.prefix(1)
    }
    var subtitle = kind == .tab
      ? StatusRules.subtitle(tab: store.tab, state: state, agentRequests: model.agentRequests.count,
                             isThinking: model.isThinking, now: store.wallClock())
      : (lines.first ?? "")
    if let focus = state?.focus, kind == .tab { subtitle = FocusClock.statusLine(focus, now: Date()) + " · " + subtitle }
    let h = IslandMetrics.cardContentHeight(store.contentHeight, cap: store.contentCap, floor: store.contentFloor)
    let top = IslandMetrics.headerHeight
    return HStack(alignment: .top, spacing: IslandMetrics.splitGap) {
      // Kopfzeile über dem Inhalt (gleiche linke Kante); Seiten- und zweite Fläche beginnen unter ihr.
      VStack(alignment: .leading, spacing: 0) {
        header(kind: kind, title: title, subtitle: subtitle)
        content(kind)
          .environment(\.agentControlsInSidePane, store.sidePaneTab == .agents)
          .softTile(boxed: store.splitActive)
      }
      .overlay(alignment: .bottom) { StopToastHost(center: model.stop).padding(.bottom, 8) }
      if let side = store.sidePaneTab {
        SidePaneView(tab: side, state: store.appState)
          .frame(width: IslandMetrics.sidePaneWidth, height: h, alignment: .topLeading)
          .padding(.top, top)
          .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
      }
      if store.splitActive, let second = store.splitTab {
        secondPane(second).softTile(boxed: true)
          .padding(.top, top)
          .transition(.asymmetric(insertion: .scale(scale: 0.9, anchor: .leading).combined(with: .opacity),
                                  removal: .opacity))
      }
    }
    .frame(maxWidth: .infinity)
    .onPreferenceChange(ContentHeightKey.self) { v in
      MainActor.assumeIsolated { store.setContentHeight(v) }
    }
    .stagger(appeared, 3)
    .padding(IslandMetrics.cardPadding)
  }

  /// Kopfzeile rechts der Seitenspalte (40 pt): Titel mit Zeile darunter; rechts die Agenten, die gerade
  /// etwas wollen oder arbeiten, und die Knöpfe (nur bei Reitern).
  private func header(kind: IslandCardKind, title: String, subtitle: String) -> some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 0) {
        Text(title)
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(Theme.text)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
          .contentTransition(.opacity)
        Text(subtitle)
          .font(.system(size: 12))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
      }
      .stagger(appeared, 2)
      Spacer(minLength: 0)
      HStack(spacing: 6) {
        if !model.agentRequests.isEmpty {
          AgentBot(kind: .code, state: .waiting, size: 20).transition(.scale(scale: 0.2, anchor: .top).combined(with: .opacity))
        }
        // Nur bei Freigabe-Anfragen immer sichtbar; die übrigen Hinweise erscheinen beim Darüberfahren.
        if hoverHeader && store.researchOpen {
          AgentBot(kind: .research, state: .working, size: 20).transition(.scale(scale: 0.2, anchor: .top).combined(with: .opacity))
        }
        if hoverHeader && dockMailWaiting { dockBot(.mail, tab: .mail) }
        if hoverHeader && dockTasksWaiting { dockBot(.tasks, tab: .tasks) }
      }
      .animation(Theme.spring, value: hoverHeader)
      .animation(Theme.spring, value: model.agentRequests.count)
      .animation(Theme.spring, value: store.researchOpen)
      .animation(Theme.spring, value: dockMailWaiting)
      .animation(Theme.spring, value: dockTasksWaiting)
      if kind == .tab {
        HStack(spacing: 8) {
          // Zusatzknöpfe nur beim Darüberfahren über die Kopfzeile (bleiben per Tastatur erreichbar).
          HStack(spacing: 2) {
            pinButton; windowButton; expandButton
            if store.splitAllowed { splitButton }
          }
          .opacity(hoverHeader ? 1 : 0)
          .animation(reduceMotion ? .easeInOut(duration: 0.18) : flow(0.18), value: hoverHeader)
          StopButton(center: model.stop, hotkey: true)
          searchButton
          closeButton
        }
        .stagger(appeared, 4)
      } else if kind == .weeklyReview {
        HStack(spacing: 8) { StopButton(center: model.stop, hotkey: true); searchButton; closeButton }.stagger(appeared, 4)
      }
    }
    .padding(.horizontal, Theme.pad)
    .frame(height: 40)
    .padding(.top, 14)
    .frame(width: paneW, height: IslandMetrics.headerHeight, alignment: .top)
    .contentShape(Rectangle())
    .onHover { hoverHeader = $0 }
    .onChange(of: store.researchOpen) { _, on in if on { store.mascotLaunch() } }
    .onChange(of: model.agentRequests.count) { old, new in if new > old { store.mascotLaunch() } }
  }

  private var dockMailWaiting: Bool {
    guard let s = store.appState, s.settings.mailEnabled else { return false }
    return (s.mail?.unread ?? 0) > 0 && store.tab != .mail
  }

  private var dockTasksWaiting: Bool {
    guard let s = store.appState else { return false }
    return !s.overview.forDisplay(settings: s.settings, now: LocalTime.format(store.wallClock())).overdueTasks.isEmpty && store.tab != .tasks
  }

  /// Kleiner Agent im Dock, der auf dich wartet; ein Klick öffnet seinen Reiter.
  private func dockBot(_ kind: AgentKind, tab: TabyTab) -> some View {
    Button { store.selectTab(tab) } label: { AgentBot(kind: kind, state: .waiting, size: 20) }
      .buttonStyle(.plain)
      .help("\(kind.title): wartet auf dich")
      .accessibilityLabel("\(kind.title)-Agent wartet, \(tab.title) öffnen")
      .transition(.scale(scale: 0.2, anchor: .top).combined(with: .opacity))
  }

  /// Aktuellen Reiter in einem eigenen Fenster öffnen (mehr Platz, frei größenverstellbar).
  private var searchButton: some View {
    Button { store.toggleSearch() } label: {
      HStack(spacing: 8) {
        Text("Suchen").font(.system(size: 12)).fixedSize()
        Text("⌘K").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiary)
          .padding(.horizontal, 5)
          .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.cardStroke, lineWidth: 1))
      }
      .foregroundStyle(Theme.secondary)
      .padding(.horizontal, 12).frame(height: 28).fixedSize()
      .background(Capsule().fill(store.searchOpen ? Theme.surface3 : Theme.surface2))
    }
    .buttonStyle(.plain)
    .help("Suchen in Aufgaben, Notizen, Terminen und Dateien  ⌘K")
    .accessibilityLabel("Suchen")
  }

  private var closeButton: some View {
    Button { store.close() } label: { Image(systemName: "chevron.up") }
      .buttonStyle(RoundIconButtonStyle(size: 28))
      .help("Schließen  Esc")
      .accessibilityLabel("Schließen")
  }

  /// Menü zum Wählen des zweiten Reiters (oder Aufheben der Teilung); `label` ist der sichtbare Knopf.
  private func splitMenu<L: View>(@ViewBuilder label: () -> L) -> some View {
    let settings = store.appState?.settings
    let partners = IslandExpansionRules.visible(OpenBoardTabs.ordered(settings?.tabOrder ?? []), settings: settings)
      .filter { $0 != store.tab && $0 != .settings }
    return Menu {
      ForEach(partners) { t in
        Button { store.setSplit(t) } label: { Label(t.title, systemImage: TabSymbol.name(t)) }
      }
      if store.splitTab != nil {
        Divider()
        Button("Teilung aufheben") { store.setSplit(nil) }
      }
    } label: { label() }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
  }

  /// Zweiten Reiter daneben zeigen (Menü), oder die Teilung aufheben.
  private var splitButton: some View {
    splitMenu {
      Image(systemName: store.splitTab == nil ? "rectangle.split.2x1" : "rectangle.split.2x1.fill")
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(store.splitTab == nil ? Theme.secondary : Theme.text)
        .frame(width: 24, height: 24)
        .background(Circle().fill(store.splitTab == nil ? Theme.capsule : Theme.capsuleHover))
    }
    .padding(.top, 2)
    .help("Zweiten Reiter daneben zeigen")
    .accessibilityLabel("Zweiten Reiter daneben zeigen")
  }

  private var windowButton: some View {
    Button { store.detachCurrentTab() } label: {
      Image(systemName: "macwindow")
    }
    .buttonStyle(RoundIconButtonStyle(size: 24))
    .padding(.top, 2)
    .foregroundStyle(Theme.ink.opacity(0.7))
    .help("In eigenem Fenster öffnen")
    .accessibilityLabel("In eigenem Fenster öffnen")
  }

  /// Insel anheften: bleibt offen, auch wenn man daneben klickt.
  private var pinButton: some View {
    Button { store.togglePinned() } label: {
      Image(systemName: store.pinned ? "pin.fill" : "pin")
    }
    .buttonStyle(RoundIconButtonStyle(size: 24))
    .padding(.top, 2)
    .foregroundStyle(store.pinned ? MascotMood.love.color : Theme.ink.opacity(0.7))
    .help(store.pinned ? "Lösen" : "Angeheftet halten")
    .accessibilityLabel(store.pinned ? "Lösen" : "Anheften")
  }

  /// Klein unter der Statuszeile: Reiterinhalt eingeklappt/ausgeklappt (je Reiter gemerkt).
  private var expandButton: some View {
    Button { store.toggleExpanded() } label: {
      Image(systemName: store.expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
    }
    .buttonStyle(RoundIconButtonStyle(size: 24))
    .padding(.top, 2)
    .help(store.expanded ? "Verkleinern" : "Vergrößern")
    .accessibilityLabel(store.expanded ? "Verkleinern" : "Vergrößern")
  }

  @ViewBuilder private func content(_ kind: IslandCardKind) -> some View {
    let h = IslandMetrics.cardContentHeight(store.contentHeight, cap: store.contentCap, floor: store.contentFloor)
    ZStack(alignment: .top) {
      Group {
        switch kind {
        case .dayStart:
          DayStartView().id("dayStart")
        case .dayEnd:
          DayEndView().id("dayEnd")
        case .weeklyReview:
          if let review = store.appState?.weeklyReview { WeeklyReviewView(review: review).id("weekly") }
        case .meeting:
          if let meeting = store.meetingCard {
            MeetingCardView(meeting: meeting, saved: store.meetingSaved,
                            onSaved: { store.showMeetingSaved($0) },
                            onDone: { store.closeMeetingCard() })
              .id("meeting")
          }
        case .tab:
          VStack(spacing: 0) {
            StopBar(center: model.stop, chats: store.appState?.chatThreads ?? []).padding(.horizontal, Theme.pad)
            // Offene Rückfragen immer oben; Chat und Heute zeigen sie schon selbst.
            if let pending = store.appState?.pendingConfirmations, !pending.isEmpty,
               store.tab != .chat, store.tab != .today,
               !(store.splitActive && (store.splitTab == .chat || store.splitTab == .today)) {
              ConfirmationCards(pending: pending).padding(.horizontal, Theme.pad).padding(.bottom, Theme.pad)
            }
            if let preview = store.previewContent {
              preview.id(store.tab)
            } else {
              TabContentView(tab: store.tab, preview: model.state == nil ? store.previewState : nil).id(store.tab)
            }
          }
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(width: paneW)
      .environment(\.tabyPageWidth, paneW)
      // Listen dürfen im ausgeklappten Zustand mehr Höhe nutzen (CappedScroll liest den Wert).
      .environment(\.tabyContentCap, store.contentCap)
      .background(GeometryReader { geo in
        Color.clear.preference(key: ContentHeightKey.self, value: geo.size.height)
      })
      .transition(.blurSlide(store.tabDirection))
    }
    .frame(width: paneW, height: h, alignment: .top)
    .softBottomClip(store.contentHeight > h + 1)
  }

  /// Zweiter Reiter rechts neben dem ersten (geteilte Ansicht); die Höhe misst `ContentHeightKey` mit.
  @ViewBuilder private func secondPane(_ t: TabyTab) -> some View {
    let h = IslandMetrics.cardContentHeight(store.contentHeight, cap: store.contentCap, floor: store.contentFloor)
    ZStack(alignment: .top) {
      TabContentView(tab: t).id(t)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: TabLayout.contentWidth)
        .environment(\.tabyContentCap, store.contentCap)
        .background(GeometryReader { geo in
          Color.clear.preference(key: ContentHeightKey.self, value: geo.size.height)
        })
        .transition(.blurSlide(store.tabDirection))
    }
    .frame(width: TabLayout.contentWidth, height: h, alignment: .top)
    .softBottomClip(store.contentHeight > h + 1)
    .transition(.opacity)
  }
}

private extension View {
  /// Überlanger Inhalt blendet unten weich aus (24 pt), sonst hartes Abschneiden.
  @ViewBuilder func softBottomClip(_ fade: Bool) -> some View {
    if fade {
      self.mask(VStack(spacing: 0) {
        Rectangle()
        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
      })
    } else {
      self.clipped()
    }
  }
}

extension View {
  /// Weiche Kachel für eine Fläche der geteilten Insel: großer Radius, leichter Verlauf, hauchdünner Rand.
  /// Der Hintergrund ragt etwas über die Fläche hinaus, damit der Inhalt nicht am Rand klebt.
  func softTile(boxed: Bool = true) -> some View {
    if !boxed { return AnyView(self.padding(.vertical, 2)) }
    let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    return AnyView(self
      .padding(.vertical, 2)
      .background(
        shape.fill(LinearGradient(colors: [Theme.palette.tileTop, Theme.palette.tileBottom], startPoint: .top, endPoint: .bottom))
          .padding(.horizontal, -8).padding(.vertical, -6)
      )
      .overlay(shape.strokeBorder(Theme.palette.tileStroke, lineWidth: 1).padding(.horizontal, -8).padding(.vertical, -6)))
  }
}

private struct ContentHeightKey: PreferenceKey {
  static let defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: - Übergänge

private struct BlurSlide: ViewModifier {
  let progress: CGFloat
  let dx: CGFloat
  func body(content: Content) -> some View {
    content
      .blur(radius: 8 * progress)
      .opacity(1 - progress)
      .offset(x: dx * progress)
  }
}

extension AnyTransition {
  /// Reiterwechsel: weichzeichnen, ausblenden, seitlich gleiten (Richtung = Reiterreihenfolge).
  static func blurSlide(_ direction: CGFloat) -> AnyTransition {
    .asymmetric(
      insertion: .modifier(active: BlurSlide(progress: 1, dx: 22 * direction), identity: BlurSlide(progress: 0, dx: 0)),
      removal: .modifier(active: BlurSlide(progress: 1, dx: -22 * direction), identity: BlurSlide(progress: 0, dx: 0)))
  }
}

private struct Stagger: ViewModifier {
  let shown: Bool
  let index: Int
  func body(content: Content) -> some View {
    content
      .opacity(shown ? 1 : 0)
      .offset(y: shown ? 0 : -7)
      .blur(radius: shown ? 0 : 3)
      .animation(.spring(response: 0.42, dampingFraction: 0.8).delay(0.05 + Double(index) * 0.025), value: shown)
  }
}

extension View {
  fileprivate func stagger(_ shown: Bool, _ index: Int) -> some View { modifier(Stagger(shown: shown, index: index)) }
}


/// ⌘K-Palette über der ganzen offenen Insel (MOCKUP-SPEC §8): Scrim schwarz 42 %, Palette 540 breit, 76 von oben.
private struct PaletteOverlay: View {
  @ObservedObject var store: IslandStore
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    ZStack(alignment: .top) {
      if store.searchOpen {
        Color.black.opacity(0.42).contentShape(Rectangle())
          .onTapGesture { store.searchOpen = false }
          .transition(.opacity)
        GlobalSearchView(onClose: { store.searchOpen = false })
          .frame(width: 540).padding(.top, 76)
          .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
      }
    }
    .animation(.easeOut(duration: 0.18), value: store.searchOpen)
  }
}
