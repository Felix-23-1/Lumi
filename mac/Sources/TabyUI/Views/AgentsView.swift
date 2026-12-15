// Reiter "Agenten": Chat mit Claude Code. Links der Verlauf des gewählten Laufs mit Eingabe,
// rechts ein kleines Kontrollfeld. Claude-Code-Hook einrichten/entfernen; offene Freigaben erscheinen im Verlauf.
// docs/decisions/0005-agents-hooks.md
import SwiftUI
import TabyCore

struct AgentsView: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject private var chat: AgentChatState
  @State private var installed: Bool?
  @State private var busy = false
  @State private var error: String?
  @State private var showDisconnect = false
  @State private var showMore = false
  @State private var showControls = false
  @Environment(\.tabyNow) private var nowEnv
  /// Kontrollfeld liegt in der Seitenspalte der Insel; dann bleibt im Reiter nur der Chat.
  @Environment(\.agentControlsInSidePane) private var controlsInSidePane

  /// Nur für Snapshots: feste Läufe statt dem Zustand der App.
  private let previewRuns: [AgentRun]?
  private let previewScrolledUp: Bool
  private let workspace: AgentWorkspace

  init(installed: Bool? = nil, runs: [AgentRun]? = nil, chat: AgentChatState = .shared,
       showControls: Bool = false, scrolledUp: Bool = false, workspace: AgentWorkspace = .live) {
    _installed = State(initialValue: installed)
    _showControls = State(initialValue: showControls)
    previewRuns = runs
    previewScrolledUp = scrolledUp
    self.workspace = workspace
    _chat = ObservedObject(wrappedValue: chat)
  }

  private var runs: [AgentRun] { previewRuns ?? model.state?.agentRuns ?? [] }
  private var selected: AgentRun? { AgentChatLogic.selected(runs, chat: chat) }

  /// Höhe des Verlaufs in der Notch: Inhaltsgrenze minus Kopfzeile, Eingabe und Abstände (wächst ausgeklappt mit).
  static let transcriptHeight: CGFloat = TabLayout.maxContentHeight - 118

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      // Titel und Zähler stehen im Kopf der Insel. Hier nur leise Knöpfe: Meldungen/Hinweise (···) und Einrichten.
      HStack(spacing: 6) {
        Spacer(minLength: 0)
        StopButton(center: model.stop)
        installButton
          .help("Hier bestätigst du Aktionen deiner KI-Programmierer (z. B. Claude Code), ohne das Terminal zu öffnen.")
        Button {
          withAnimation(Theme.ease(0.32)) { showMore.toggle() }
        } label: {
          Image(systemName: "ellipsis")
        }
        .buttonStyle(RoundIconButtonStyle(size: 26))
        .help("Meldungen aus Claude Code und Hinweise zum Einrichten")
        .accessibilityLabel("Meldungen und Hinweise")
      }
      .padding(.bottom, -4)
      // Freigaben bleiben immer sichtbar (nicht im Scrollbereich).
      if !model.agentRequests.isEmpty { waitingSection }
      // Alles andere scrollt gemeinsam mit dem Verlauf; die Eingabe bleibt unten stehen.
      AgentTranscript(chat: chat, run: selected, showsRequests: false, maxHeight: Self.transcriptHeight,
                      previewScrolledUp: previewScrolledUp) {
        VStack(alignment: .leading, spacing: 20) {
          if showMore { noticeCard.transition(.opacity) }
          if installed == false {
            Text("Noch nicht eingerichtet. Freigaben fragt Claude Code erst hier, wenn du oben „Einrichten“ wählst.")
              .font(.system(size: 12))
              .foregroundStyle(Theme.tertiary)
              .fixedSize(horizontal: false, vertical: true)
          }
          if !running.isEmpty { runningSection }
          if !finished.isEmpty { finishedSection }
          chatHeader
        }
        .padding(.bottom, 2)
      }
      AgentInputBar(chat: chat, run: selected)
      if let error { Banner(symbol: "exclamationmark.triangle.fill", text: error, tint: Theme.red) }
    }
    .animation(Theme.ease(0.32), value: installed)
    .animation(Theme.ease(0.32), value: showMore)
    .animation(Theme.ease(0.32), value: model.agentRequests.map(\.id))
    .task {
      if installed == nil { installed = await model.services.agentsInstalled() }
    }
    .confirmationDialog("Verbindung zu Claude Code trennen?", isPresented: $showDisconnect, titleVisibility: .visible) {
      Button("Verbindung trennen", role: .destructive) { toggle() }
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Lumi entfernt seine Zeile aus den Einstellungen von Claude Code. Freigaben fragt Claude Code dann wieder im Terminal.")
    }
  }

  private var running: [AgentRun] { runs.filter { $0.status == .running }.reversed() }
  private var finished: [AgentRun] { Array(runs.filter { $0.status != .running }.reversed().prefix(6)) }

  // MARK: Abschnitte

  /// „Wartet auf dich“: Status-Punkt, Text, Zulassen/Ablehnen als Textknöpfe. Tastenkürzel gelten für die erste.
  private var waitingSection: some View {
    VStack(alignment: .leading, spacing: 0) {
      RuhigCap(text: "Wartet auf dich").padding(.bottom, 6)
      ForEach(Array(model.agentRequests.enumerated()), id: \.element.id) { index, req in
        let preview = AgentLogic.approvalPreview(req.toolInput)
        RuhigRow(minHeight: 38) {
          RuhigDot(kind: .accent)
          VStack(alignment: .leading, spacing: 1) {
            Text("\(req.toolName): \(AgentLogic.headline(req.toolName))")
              .font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
            // Der ganze Befehl, auswählbar und scrollbar: nie gekürzt, bevor jemand zulässt.
            CappedScroll(maxHeight: 96) {
              Text(preview.text).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
          }
          .padding(.vertical, 4)
          .frame(maxWidth: .infinity, alignment: .leading)
          .layoutPriority(1)
          if let cwd = AgentLogic.shortPath(req.cwd) {
            // Titel und Befehl haben Vorrang: der Ordner ist t3-Meta und gibt zuerst nach.
            Text(cwd).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).truncationMode(.middle)
              .frame(maxWidth: 110, alignment: .trailing)
              .layoutPriority(-1)
              .help(req.cwd ?? cwd)
          }
          HStack(spacing: 10) { decide(req, index: index) }.fixedSize().layoutPriority(2)
        }
        .accessibilityElement(children: .contain)
      }
    }
    .transition(.opacity)
  }

  @ViewBuilder private func decide(_ req: AgentPermissionRequest, index: Int) -> some View {
    let allow = Button("Zulassen") {
      Task { await model.resolveAgentRequest(req.id, AgentPermissionDecision(behavior: .allow)) }
    }
    .buttonStyle(RuhigLinkStyle())
    .help("Zulassen (⌘⏎)")
    let deny = Button("Ablehnen") {
      Task { await model.resolveAgentRequest(req.id, AgentPermissionDecision(behavior: .deny, message: AgentLogic.denyMessage)) }
    }
    .buttonStyle(RuhigLinkStyle(muted: true))
    .help("Ablehnen (⌘.)")
    if index == 0 {
      // Mit ⌘: einzelne Buchstaben lösten beim Tippen in anderen Apps versehentlich aus.
      allow.keyboardShortcut(.return, modifiers: [.command])
      deny.keyboardShortcut(".", modifiers: [.command])
    } else {
      allow
      deny
    }
  }

  /// „Läuft“: Zeile plus 3-pt-Balken; Klick wählt den Lauf für den Verlauf darunter.
  private var runningSection: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 6) {
        RuhigCap(text: "Läuft")
        if !model.stop.locked { Button("Alles anhalten") { Task { await model.stop.press() } }.buttonStyle(RuhigLinkStyle(muted: true)) }
      }.padding(.bottom, 6)
      ForEach(running) { run in
        VStack(alignment: .leading, spacing: 4) {
          runRow(run, dot: .accent, meta: runMeta(run))
          RuhigBar(value: Double(run.steps.count) / Double(run.steps.count + 4))
        }
        .padding(.bottom, 8)
      }
    }
  }

  private var finishedSection: some View {
    VStack(alignment: .leading, spacing: 0) {
      RuhigCap(text: "Fertig").padding(.bottom, 6)
      ForEach(finished) { run in
        runRow(run, dot: run.status == .failed ? .warn : .off, meta: run.status == .failed ? "fehlgeschlagen"
               : (run.status == .stopped ? "gestoppt" : "fertig"))
      }
    }
  }

  private func runRow(_ run: AgentRun, dot: RuhigDot.Kind, meta: String) -> some View {
    let isSelected = run.id == selected?.id
    return Button { chat.select(run.id) } label: {
      RuhigRow {
        RuhigDot(kind: dot)
        Text(AgentRunLogic.title(run)).font(.system(size: 13, weight: isSelected ? .semibold : .regular))
          .foregroundStyle(Theme.text).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        RuhigMeta(text: meta).frame(maxWidth: 200, alignment: .trailing)
      }
    }
    .buttonStyle(.plain)
    .help("Verlauf anzeigen")
    .accessibilityLabel("\(AgentRunLogic.title(run)), \(meta)")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private func runMeta(_ run: AgentRun) -> String {
    let elapsed = AgentChatLogic.elapsed(startedAt: run.startedAt, now: NowResolver.now(nowEnv))
    let steps = run.steps.isEmpty ? nil : (run.steps.count == 1 ? "1 Schritt" : "\(run.steps.count) Schritte")
    return [steps, elapsed].compactMap { $0 }.joined(separator: " · ").isEmpty
      ? "läuft" : [steps, elapsed].compactMap { $0 }.joined(separator: " · ")
  }

  /// Kopf des Verlaufs; das Kontrollfeld klappt in der schmalen Notch darunter über die volle Breite auf
  /// (in der Seitenspalte der Insel steht es rechts), damit es den Verlauf nie zusammendrückt.
  private var chatHeader: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 6) {
        RuhigCap(text: selected.map { "Verlauf · \(AgentRunLogic.title($0))" } ?? "Neue Aufgabe")
          .lineLimit(1)
        if !controlsInSidePane {
          Button(showControls ? "Kontrollfeld ausblenden" : "Kontrollfeld") {
            withAnimation(Theme.ease(0.32)) { showControls.toggle() }
          }
          .buttonStyle(RuhigLinkStyle())
          .help("Ordner, Ausgaben, Änderungen und Freigaben des Laufs")
        }
        if selected != nil {
          Button("Neue Aufgabe") { chat.startNew() }
            .buttonStyle(RuhigLinkStyle())
            .help("Eine neue Aufgabe beginnen")
        }
        if runs.contains(where: { !$0.isRunning }) {
          Button("Verlauf leeren") { Task { await model.services.clearFinishedAgentRuns(); chat.startNew(); await model.refresh() } }
            .buttonStyle(RuhigLinkStyle())
            .help("Beendete Läufe aus der Liste entfernen")
        }
      }
      if !controlsInSidePane && showControls {
        AgentControlPanel(chat: chat, run: selected, workspace: workspace, compact: true)
          .padding(.bottom, 6)
          .transition(.opacity)
      }
    }
  }

  private var installButton: some View {
    Button {
      if installed == true { showDisconnect = true } else { toggle() }
    } label: {
      if installed == true {
        Label("Verbindung trennen", systemImage: "minus.circle")
      } else {
        Label("Einrichten", systemImage: "plus.circle.fill")
      }
    }
    .buttonStyle(RuhigLinkStyle(muted: installed == true))
    .fixedSize()
    .disabled(busy || installed == nil)
  }

  /// Meldungen und Hinweise zum Einrichten (über den „···“-Knopf).
  private var noticeCard: some View {
    VStack(alignment: .leading, spacing: 6) {
      PillToggle(title: "Meldungen aus Claude Code", isOn: noticeBinding)
      Text("Lumi poppt auf, wenn Claude auf dich wartet oder fertig ist.")
        .font(.system(size: 11))
        .foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
      Text("Einrichten ergänzt eine Zeile in ~/.claude/settings.json. Du kannst sie jederzeit wieder entfernen.")
        .font(.system(size: 11))
        .foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var noticeBinding: Binding<Bool> {
    Binding(
      get: { model.state?.settings.claudeNotify ?? true },
      set: { value in
        Task {
          _ = await model.services.updateSettings(SettingsPatch(claudeNotify: value), apiKey: nil)
          await model.refresh()
        }
      }
    )
  }

  private func toggle() {
    busy = true
    error = nil
    Task {
      if installed == true {
        await model.services.agentsUninstall()
        installed = false
      } else {
        let r = await model.services.agentsInstall()
        if r.isOk {
          installed = true
          model.react(.celebrate)
        } else {
          error = r.errorMessage
          model.react(.failed(r.errorMessage ?? ""))
        }
      }
      busy = false
    }
  }
}

/// Freigabe-Karte im Stil der Insel: Status-Punkt, Werkzeug, Befehl in
/// Mono-Kapsel, Arbeitsordner, graues "Ablehnen" und weißes "Erlauben".
struct AgentRequestCard: View {
  let request: AgentPermissionRequest
  let onDecide: (AgentPermissionDecision) -> Void

  var body: some View {
    let preview = AgentLogic.approvalPreview(request.toolInput)
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 7) {
        AgentBot(kind: .code, state: .waiting, size: 30)
        Text(request.toolName).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.text)
        Text(AgentLogic.headline(request.toolName)).font(.system(size: 13)).foregroundStyle(Theme.secondary)
          .lineLimit(1)
      }
      HStack(alignment: .top, spacing: 6) {
        if preview.isCommand {
          Text("$").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.tertiary)
        }
        CappedScroll(maxHeight: 96) {
          Text(preview.text)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Theme.text)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 7)
      .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.capsule))
      .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
      if let cwd = AgentLogic.shortPath(request.cwd) {
        Label(cwd, systemImage: "folder")
          .font(.system(size: 11))
          .foregroundStyle(Theme.tertiary)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      HStack(spacing: 8) {
        Button {
          onDecide(AgentPermissionDecision(behavior: .deny, message: AgentLogic.denyMessage))
        } label: {
          HStack(spacing: 6) { Text("Ablehnen"); shortcutHint("⌘.") }
        }
        .buttonStyle(PillButtonStyle(kind: .secondary))
        // Mit ⌘: einzelne Buchstaben lösten beim Tippen in anderen Apps versehentlich aus.
        .keyboardShortcut(".", modifiers: [.command])
        Button {
          onDecide(AgentPermissionDecision(behavior: .allow))
        } label: {
          HStack(spacing: 6) { Text("Erlauben"); shortcutHint("⌘⏎", dark: true) }
        }
        .buttonStyle(PillButtonStyle(kind: .primary))
        .keyboardShortcut(.return, modifiers: [.command])
        Spacer()
      }
    }
    .tabyCard(tint: Theme.amber, padding: 14)
  }

  /// Tastenkürzel als lesbare Kapsel (größer als die KeyCap-Vorlage).
  private func shortcutHint(_ key: String, dark: Bool = false) -> some View {
    Text(key)
      .font(.system(size: 11, weight: .semibold, design: .rounded))
      .foregroundStyle(dark ? Color.black.opacity(0.7) : Theme.text.opacity(0.85))
      .padding(.horizontal, 4)
      .frame(minWidth: 18, minHeight: 16)
      .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(dark ? Color.black.opacity(0.3) : Theme.ink.opacity(0.3), lineWidth: 1))
  }
}
