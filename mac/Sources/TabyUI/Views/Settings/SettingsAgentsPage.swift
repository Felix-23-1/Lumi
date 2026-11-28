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
        .font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.45))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 8)
      sectionTitle("Schutz")
      protectionBlocks
      sectionTitle("Werkzeuge")
      toolRows
      sectionTitle("Verhalten")
      behaviorRows
    }
    .animation(Theme.spring, value: form.agent.kind)
    .animation(Theme.spring, value: form.agent.login)
    .animation(Theme.spring, value: form.agent.sandbox)
  }

  // MARK: Agent und Anmeldung

  private var agentAndLoginRows: some View {
    let kind = form.agent.kind
    let logins = AgentConfig.logins(for: kind)
    return VStack(alignment: .leading, spacing: 0) {
      row(title: "Agent") {
        HStack(spacing: 6) {
          ChoiceChip(text: "Claude Code", selected: kind == .claudeCode) { setKind(.claudeCode) }
          ChoiceChip(text: "Codex (OpenAI)", selected: kind == .codex) { setKind(.codex) }
        }
      }
      if kind == .codex {
        Text("Codex kann Lumi noch nicht starten. Die Einstellungen werden schon gemerkt.")
          .font(.system(size: 12)).foregroundStyle(Theme.amber)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.bottom, 8)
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
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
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
    return HStack(spacing: 6) {
      ForEach(choices, id: \.value) { choice in
        ChoiceChip(text: choice.title, selected: form.agent.model == choice.value) { form.agent.model = choice.value }
      }
    }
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
    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
      ForEach(AgentConfig.modes(for: form.agent.kind), id: \.self) { mode in
        let selected = form.agent.mode == mode
        Button { withAnimation(Theme.snappy) { form.agent.mode = mode } } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(modeTitle(mode)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
            Text(modeHint(mode)).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.45))
              .fixedSize(horizontal: false, vertical: true)
          }
          .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
          .padding(12)
          .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(selected ? 0.10 : 0.04)))
          .contentShape(RoundedRectangle(cornerRadius: 12))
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
          HStack(spacing: 4) {
            ruleChip("Erlaubt", .allow, tint: Theme.green, group: group)
            ruleChip("Fragen", .ask, tint: Theme.amber, group: group)
            ruleChip("Verboten", .deny, tint: Theme.red, group: group)
          }
        }
        if group == .bash && form.agent.rule(group) == .allow {
          Text("Befehle laufen dann ohne Rückfrage. Lass die Sandbox an.")
            .font(.system(size: 12)).foregroundStyle(Theme.amber)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 8)
        }
      }
    }
  }

  private func ruleChip(_ title: String, _ rule: AgentConfig.ToolRule, tint: Color, group: AgentConfig.ToolGroup) -> some View {
    let selected = form.agent.rule(group) == rule
    return Button {
      withAnimation(Theme.snappy) { form.agent.toolRules[group.rawValue] = rule }
    } label: {
      Text(title)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(selected ? tint : Theme.tertiary)
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(Capsule().fill(selected ? tint.opacity(0.15) : Color.white.opacity(0.05)))
    }
    .buttonStyle(.plain)
    .accessibilityValue(selected ? "gewählt" : "")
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
        Group {
          if snapshot {
            Text(form.agent.systemPrompt)
              .font(.system(size: 12)).foregroundStyle(Theme.text)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
              .padding(8)
          } else {
            TextEditor(text: $form.agent.systemPrompt)
              .scrollContentBackground(.hidden)
              .font(.system(size: 12))
              .foregroundStyle(Theme.text)
              .padding(6)
          }
        }
        .frame(height: 90)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.05)))
      }
      rowLine
      PillToggle(title: "Für diesen Lauf merken anbieten", isOn: $form.agent.rememberPerRun)
        .frame(minHeight: 40)
    }
  }

  // MARK: Bausteine

  /// Kleine Überschrift über einem Abschnitt.
  private func sectionTitle(_ text: String) -> some View {
    Text(text.uppercased())
      .font(.system(size: 10, weight: .semibold))
      .tracking(0.6)
      .foregroundStyle(Color.white.opacity(0.35))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, 22)
      .padding(.bottom, 4)
  }

  /// Eine Zeile: Titel mit optionalem Hinweis links, Steuerelement rechts (mindestens 40 pt hoch).
  private func row<Control: View>(title: String, hint: String? = nil, @ViewBuilder control: () -> Control) -> some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
        if let hint {
          Text(hint).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.45))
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
        Text(hint).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.45))
          .fixedSize(horizontal: false, vertical: true)
      }
      content()
    }
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// Trennlinie zwischen zwei Zeilen; nach der letzten Zeile setzt man keine.
  private var rowLine: some View {
    Rectangle().fill(Color.white.opacity(0.05)).frame(height: 0.5)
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
            Text("•••• hinterlegt").font(.system(size: 13)).foregroundStyle(Theme.green)
          }
          SecureField(stored ? "Neuer Schlüssel" : "Schlüssel einfügen", text: $draft)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .onSubmit(save)
        }
      }
      .foregroundStyle(Theme.text)
      .padding(.horizontal, 12)
      .frame(minWidth: 220, minHeight: 32, alignment: .leading)
      .background(Capsule().fill(Theme.capsule))
      if failed {
        Text("Nicht gespeichert.").font(.system(size: 11.5)).foregroundStyle(Theme.red)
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
          Image(systemName: "folder").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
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
        Label(message, systemImage: "exclamationmark.triangle.fill")
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(Theme.red)
          .fixedSize(horizontal: false, vertical: true)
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
      if !items.isEmpty {
        WrapLayout(spacing: 6) {
          ForEach(items, id: \.self) { item in
            HStack(spacing: 4) {
              Text(item)
                .font(.system(size: 12, design: mono ? .monospaced : .default))
                .foregroundStyle(danger ? Theme.red : Theme.secondary)
                .lineLimit(1)
              AgentRemoveButton { items.removeAll { $0 == item } }
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(danger ? Theme.red.opacity(0.12) : Theme.capsule))
          }
        }
      }
      HStack(spacing: 6) {
        if snapshot {
          Text(draft.isEmpty ? placeholder : draft)
            .font(.system(size: 13, design: mono ? .monospaced : .default))
            .foregroundStyle(draft.isEmpty ? Theme.tertiary : Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
          TextField(placeholder, text: $draft)
            .textFieldStyle(.plain)
            .font(.system(size: 13, design: mono ? .monospaced : .default))
            .onSubmit(add)
        }
      }
      .foregroundStyle(Theme.text)
      .padding(.horizontal, 12)
      .frame(minHeight: 32)
      .background(Capsule().fill(Theme.capsule))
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
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(Theme.tertiary)
        .frame(width: 16, height: 16)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Entfernen")
  }
}
