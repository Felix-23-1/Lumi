// Seite „Agenten“: welcher Agent Lumi startet, wie er sich anmeldet, in welchem Modus er läuft und welche Grenzen gelten.
// Datenmodell: TabyCore/Contracts/AgentConfig.swift. Schlüssel gehen nur in den Schlüsselbund, nie in `form`.
import AppKit
import SwiftUI
import TabyCore

extension SettingsView {
  // MARK: Abschnitte

  var agentsSection: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("Agent und Anmeldung")
      agentAndLoginRows
      sectionTitle("Modus")
      modeGrid
      Text("Einen Modus „alles erlauben“ gibt es nicht. Lumi startet nie ohne Rückfrage-Schutz.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 8)
      sectionTitle("Schutz")
      protectionBlocks
      sectionTitle("Werkzeuge")
      toolRows
      sectionTitle("Verhalten")
      behaviorRows
    }
    .calm(Theme.spring, value: form.agent.kind)
    .calm(Theme.spring, value: form.agent.login)
    .calm(Theme.spring, value: form.agent.sandbox)
  }

  // MARK: Agent und Anmeldung

  private var agentAndLoginRows: some View {
    let kind = form.agent.kind
    let logins = AgentConfig.logins(for: kind)
    return VStack(alignment: .leading, spacing: 0) {
      row(title: "Agent") {
        RuhigSeg(items: [(id: AgentConfig.Kind.claudeCode, title: "Claude Code"), (id: .codex, title: "Codex (OpenAI)")],
                 selected: kind) { setKind($0) }
      }
      if kind == .codex {
        Banner(symbol: "exclamationmark.triangle.fill", text: "Codex kann Lumi noch nicht starten. Die Einstellungen werden schon gemerkt.")
          .padding(.bottom, 4)
      }
      rowLine
      row(title: "Anmeldung") {
        WrapLayout(spacing: 6) {
          ForEach(logins, id: \.self) { login in
            ChoiceChip(text: loginName(login), selected: form.agent.login == login) {
              form.agent.login = login
              form.agent.baseURL = ""
            }
          }
        }
      }
      if let account = AgentConfig.keychainAccount(form.agent.login) {
        rowLine
        row(title: "Schlüssel") {
          AgentKeyField(account: account).id(account)
        }
        Text("Der Schlüssel liegt nur im Schlüsselbund. Während eines Laufs kann der Agent ihn über Befehle lesen; lass „Befehle ausführen“ auf „Fragen“.")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.bottom, 8)
      }
      if form.agent.login == .langdock || form.agent.login == .custom {
        rowLine
        row(title: "Adresse") {
          InputCapsule(placeholder: form.agent.login == .langdock
                         ? "https://api.langdock.com/anthropic/eu (Vorgabe, noch unbestätigt)"
                         : "http://localhost:4000",
                       text: $form.agent.baseURL, mono: true)
            .frame(maxWidth: 280)
        }
      }
      rowLine
      if kind == .claudeCode {
        row(title: "Modell") { modelChips }
      } else {
        row(title: "Modell") {
          Text("Standard des Kontos").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
      }
    }
  }

  private var modelChips: some View {
    let choices: [(title: String, value: String)] = [("Standard", ""), ("Opus", "opus"), ("Sonnet", "sonnet"), ("Haiku", "haiku")]
    return RuhigSeg(items: choices.map { (id: $0.value, title: $0.title) }, selected: form.agent.model) { form.agent.model = $0 }
  }

  /// Wechselt den Agenten: Anmeldung auf die erste passende, Modus nur wenn der neue Agent ihn nicht kennt.
  private func setKind(_ kind: AgentConfig.Kind) {
    guard form.agent.kind != kind else { return }
    withAnimation(Theme.spring) {
      form.agent.kind = kind
      if let first = AgentConfig.logins(for: kind).first { form.agent.login = first }
      if !AgentConfig.modes(for: kind).contains(form.agent.mode) { form.agent.mode = .ask }
      // Modellnamen wie „opus“ gelten nur für Claude Code.
      if kind == .codex { form.agent.model = "" }
    }
  }

  private func loginName(_ login: AgentConfig.Login) -> String {
    switch login {
    case .subscription: "Claude-Abo"
    case .apiKey: "Anthropic-API"
    case .langdock: "Langdock"
    case .custom: "Eigener Server"
    case .chatgpt: "ChatGPT"
    case .openaiKey: "OpenAI-API"
    }
  }

  // MARK: Modus

  private var modeGrid: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(AgentConfig.modes(for: form.agent.kind), id: \.self) { mode in
        let selected = form.agent.mode == mode
        Button { withAnimation(Theme.snappy) { form.agent.mode = mode } } label: {
          RuhigRow(minHeight: 44) {
            VStack(alignment: .leading, spacing: 1) {
              Text(modeTitle(mode)).font(.system(size: 13, weight: selected ? .semibold : .regular)).foregroundStyle(Theme.text)
              Text(modeHint(mode)).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if selected { RuhigDot(kind: .accent) }
          }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
  }

  private func modeTitle(_ mode: AgentConfig.Mode) -> String {
    switch mode {
    case .ask: "Fragen"
    case .edits: "Ordner frei"
    case .plan: "Nur planen"
    case .auto: "Auto"
    }
  }

  private func modeHint(_ mode: AgentConfig.Mode) -> String {
    switch mode {
    case .ask: "Jede Änderung und jeder Befehl wird gefragt"
    case .edits: "Ändert Dateien im Ordner selbst, Befehle fragen"
    case .plan: "Liest und schlägt vor, ändert nichts"
    case .auto: "Prüft selbst, Riskantes und Verbotenes blockt er"
    }
  }

  // MARK: Schutz

  private var protectionBlocks: some View {
    VStack(alignment: .leading, spacing: 0) {
      PillToggle(title: "Sandbox", isOn: $form.agent.sandbox,
                 info: "Befehle laufen abgeschirmt: schreiben nur in erlaubten Ordnern")
        .frame(minHeight: 40)
      rowLine
      block("Erlaubte Ordner", hint: "Der Arbeitsordner des Laufs ist immer erlaubt.") {
        AgentFolderList(dirs: $form.agent.allowedDirs)
      }
      rowLine
      block("Internet", hint: "Adressen, die Befehle in der Sandbox erreichen dürfen.") {
        AgentChipList(items: $form.agent.allowedHosts, placeholder: "Adresse hinzufügen", noSpaces: true, mono: true)
      }
      rowLine
      block("Immer verboten", hint: "Gilt in jedem Modus. Die Regeln vergleichen Text; die Sandbox ist der eigentliche Schutz.") {
        VStack(alignment: .leading, spacing: 8) {
          AgentChipList(items: $form.agent.denyList, placeholder: "Regel hinzufügen, z. B. Bash(npm publish *)",
                        danger: true, mono: true)
          Button {
            withAnimation(Theme.spring) { form.agent.denyList = AgentConfig.defaultDenyList }
          } label: {
            Label("Standard wiederherstellen", systemImage: "arrow.counterclockwise")
          }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        }
      }
      rowLine
      row(title: "Laufzeit", hint: "0 = ohne Grenze") {
        NumberStepper(value: $form.agent.maxMinutes, step: 5, range: 0...240, unit: " Min")
      }
      rowLine
      row(title: "Budget je Lauf", hint: "nur bei Abrechnung pro Nutzung, geschätzt") {
        NumberStepper(value: budgetSteps, step: 1, range: 0...100, unit: " $")
      }
    }
  }

  /// Budget ist ein Betrag in Dollar; der Stepper zählt in ganzen Dollar.
  private var budgetSteps: Binding<Int> {
    Binding(get: { Int(form.agent.maxBudget.rounded()) }, set: { form.agent.maxBudget = Double($0) })
  }

  // MARK: Werkzeuge

  private var toolRows: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(AgentConfig.ToolGroup.allCases.enumerated()), id: \.offset) { index, group in
        if index > 0 { rowLine }
        row(title: toolTitle(group), hint: toolHint(group)) {
          RuhigSeg(items: [(id: AgentConfig.ToolRule.allow, title: "Erlaubt"), (id: .ask, title: "Fragen"), (id: .deny, title: "Verboten")],
                   selected: form.agent.rule(group)) { form.agent.toolRules[group.rawValue] = $0 }
        }
        if group == .bash && form.agent.rule(group) == .allow {
          Banner(symbol: "exclamationmark.triangle.fill", text: "Befehle laufen dann ohne Rückfrage. Lass die Sandbox an.")
            .padding(.bottom, 4)
        }
      }
    }
  }

  private func toolTitle(_ group: AgentConfig.ToolGroup) -> String {
    switch group {
    case .read: "Dateien lesen"
    case .edit: "Dateien ändern"
    case .bash: "Befehle ausführen"
    case .web: "Web"
    case .mcp: "MCP-Werkzeuge"
    case .subagents: "Unteragenten"
    }
  }

  private func toolHint(_ group: AgentConfig.ToolGroup) -> String? {
    switch group {
    case .read: "Read, Glob, Grep"
    case .edit: "Edit, Write"
    case .bash: "Bash"
    case .web: "WebFetch, WebSearch"
    case .mcp: "Werkzeuge aus MCP-Servern"
    case .subagents: "Task"
    }
  }

  // MARK: Verhalten

  private var behaviorRows: some View {
    VStack(alignment: .leading, spacing: 0) {
      block("Systemprompt", hint: "Wird an den Systemprompt des Agenten angehängt.") {
        TextArea(placeholder: "Zusätzliche Anweisungen für den Agenten", text: $form.agent.systemPrompt, minHeight: 90)
          .frame(maxHeight: 160)
      }
      rowLine
      PillToggle(title: "Für diesen Lauf merken anbieten", isOn: $form.agent.rememberPerRun)
        .frame(minHeight: 40)
    }
  }

  // MARK: Bausteine

  /// Kleine Überschrift über einem Abschnitt.
  private func sectionTitle(_ text: String) -> some View {
    RuhigCap(text: text)
      .padding(.top, 26)
      .padding(.bottom, 4)
  }

  /// Eine Zeile: Titel mit optionalem Hinweis links, Steuerelement rechts (mindestens 40 pt hoch).
  private func row<Control: View>(title: String, hint: String? = nil, @ViewBuilder control: () -> Control) -> some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
        if let hint {
          Text(hint).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 8)
      control()
    }
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
  }

  /// Block mit Titel und Hinweis darüber, Inhalt darunter (für Listen und Eingaben).
  private func block<Content: View>(_ title: String, hint: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
        Text(hint).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          .fixedSize(horizontal: false, vertical: true)
      }
      content()
    }
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// Trennlinie zwischen zwei Zeilen; nach der letzten Zeile setzt man keine.
  private var rowLine: some View {
    Rectangle().fill(Theme.hairline).frame(height: 1)
  }
}

// MARK: - Eingaben mit eigenem Zustand

/// Schlüssel-Feld: speichert beim Bestätigen im Schlüsselbund, zeigt danach nur „•••• hinterlegt“.
private struct AgentKeyField: View {
  let account: String
  @State private var draft = ""
  @State private var stored = false
  @State private var failed = false
  @Environment(\.tabySnapshot) private var snapshot

  private var store: KeychainApiKeyStore {
    KeychainApiKeyStore(service: KeychainApiKeyStore.defaultService, account: account)
  }

  var body: some View {
    VStack(alignment: .trailing, spacing: 4) {
      HStack(spacing: 8) {
        if snapshot {
          Text(stored ? "•••• hinterlegt" : "Schlüssel einfügen")
            .font(.system(size: 13)).foregroundStyle(stored ? Theme.text : Theme.tertiary)
        } else {
          if stored {
            Text("•••• hinterlegt").font(.system(size: 13)).foregroundStyle(Theme.accent)
          }
          SecureField(stored ? "Neuer Schlüssel" : "Schlüssel einfügen", text: $draft)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .onSubmit(save)
        }
      }
      .foregroundStyle(Theme.text)
      .padding(.horizontal, 14)
      .frame(minWidth: 220, minHeight: 40, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface2))
      if failed {
        Banner(symbol: "exclamationmark.triangle.fill", text: "Nicht gespeichert.")
      }
    }
    .onAppear { stored = !snapshot && store.hasKey() }
  }

  /// Der Schlüssel landet nur im Schlüsselbund; das Feld wird danach geleert.
  private func save() {
    let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { return }
    let target = store
    failed = (try? target.set(key)) == nil
    draft = ""
    stored = target.hasKey()
  }
}

/// Liste erlaubter Ordner: Auswahl über den Ordner-Dialog, abgelehnte Ordner werden nicht übernommen.
private struct AgentFolderList: View {
  @Binding var dirs: [String]
  @State private var message: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(dirs, id: \.self) { dir in
        HStack(spacing: 8) {
          Image(systemName: "folder").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          Text((dir as NSString).abbreviatingWithTildeInPath)
            .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
            .lineLimit(1).truncationMode(.middle)
          Spacer(minLength: 6)
          AgentRemoveButton { dirs.removeAll { $0 == dir } }
        }
      }
      Button(action: addFolder) {
        Label("Ordner hinzufügen …", systemImage: "plus")
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      if let message {
        Banner(symbol: "exclamationmark.triangle.fill", text: message)
      }
    }
  }

  private func addFolder() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.message = "Ordner wählen, in dem Lumi arbeiten darf"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let path = url.standardizedFileURL.path
    if let problem = HarnessRules.directoryProblem(path, home: NSHomeDirectory(), isFolder: Self.isFolder) {
      message = problem
      return
    }
    message = nil
    if !dirs.contains(path) { dirs.append(path) }
  }

  private static func isFolder(_ path: String) -> Bool {
    var isDir: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
  }
}

/// Kapseln mit × und ein Feld zum Hinzufügen (Enter fügt hinzu, keine Doppelten).
private struct AgentChipList: View {
  @Binding var items: [String]
  let placeholder: String
  var danger = false
  var noSpaces = false
  var mono = false
  @State private var draft = ""
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(items, id: \.self) { item in
        HStack(spacing: 8) {
          if danger { RuhigDot(kind: .warn) }
          Text(item)
            .font(.system(size: 12, design: mono ? .monospaced : .default))
            .foregroundStyle(Theme.secondary)
            .lineLimit(1).truncationMode(.middle)
          Spacer(minLength: 6)
          AgentRemoveButton { items.removeAll { $0 == item } }
        }
        .frame(minHeight: 28)
      }
      RuhigField(placeholder: placeholder, text: $draft, icon: "plus", onSubmit: add) { EmptyView() }
    }
  }

  private func add() {
    var value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    if noSpaces { value = value.filter { !$0.isWhitespace } }
    draft = ""
    guard !value.isEmpty, !items.contains(value) else { return }
    withAnimation(Theme.snappy) { items.append(value) }
  }
}

/// Kleines × für eine Kapsel.
private struct AgentRemoveButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "xmark")
        .font(.system(size: 9, weight: .semibold))
        .foregroundStyle(Theme.tertiary)
        .frame(width: 16, height: 16)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Entfernen")
  }
}
