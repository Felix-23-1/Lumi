// Bereiche unter den Zeilen der Seite „Verbindungen“: Hermes, Webhooks, Katalog-Dienste und einfache Schalter.
// Stil wie die Agenten-Seite: ohne Karten, Zeilen mit feinen Linien. Geheimnisse gehen nur in den Schlüsselbund
// (über den Kern) bzw. in die Argumente des MCP-Servers (siehe MCPCatalog).
import AppKit
import SwiftUI
import TabyCore

/// Vorgabewerte für Vorschauen (Snapshots greifen nicht auf Dateien oder den Schlüsselbund zu).
struct HermesPreview: Equatable {
  var found = true
  var configPath = "~/.hermes/config.yaml"
  var connected = true
  var readOnly = true
  var testOutput: String?
  var testExit: Int32?
  /// Hermes auf einer VM über Tailscale (Vorschau ohne Kern).
  var remoteIP: String? = "100.101.102.103"
}

/// An/Aus als Schalter "sw" (34 x 20, Akzent), auch in Snapshots sichtbar.
struct OnOffChip: View {
  @Binding var isOn: Bool
  var body: some View {
    Button { withAnimation(Theme.ease(0.32)) { isOn.toggle() } } label: {
      Capsule().fill(isOn ? Theme.accent : Theme.surface3)
        .frame(width: 34, height: 20)
        .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(.white).frame(width: 16, height: 16).padding(2) }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(isOn ? "An" : "Aus")
    .accessibilityAddTraits(.isToggle)
  }
}

private struct PanelLine: View {
  var body: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
}

/// Eine Einstellungszeile im Bereich: Titel links, Steuerelement rechts.
private struct PanelRow<Control: View>: View {
  let title: String
  var hint: String?
  @ViewBuilder var control: Control
  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
        if let hint {
          Text(hint).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 8)
      control
    }
    .frame(minHeight: 36)
  }
}

private struct PanelFrame<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 6) { content }
      .padding(.leading, 34).padding(.vertical, 4)
  }
}

// MARK: - Hermes

struct HermesPanel: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  var preview: HermesPreview?
  /// Hermes auf einem anderen Rechner: Netz-MCP an (zugleich Not-Aus) und „Nur lesen“ = !remoteWrite.
  @Binding var remote: Bool
  @Binding var remoteWrite: Bool
  /// Hermes fragt über das Relay (`<Relay>/mcp`); `relayReady`: Relay eingerichtet und „Lumi unterwegs“ an.
  @Binding var viaRelay: Bool
  var relayReady = false
  /// Adresse der Hermes-API für Aufträge aus dem Chat (ask_hermes).
  @Binding var apiURL: String
  /// Wann Aufträge ohne Rückfrage laufen (/hermes im Chat, ask_hermes).
  @Binding var confirmMode: HermesConfirmMode
  /// Hermes-Antworten als fremde Information (true, Standard) oder als eigener Text von Lumi.
  @Binding var answerForeign: Bool
  let onChange: (HermesInfo) -> Void
  @State private var apiNote: String?
  @State private var apiTesting = false
  @State private var remoteStatus: RemoteMCPStatus?
  @State private var remoteYAML: String?
  @State private var remoteNote: String?
  @State private var staleLines: [String] = []
  @State private var confirmRemoveStale = false
  @State private var detection: HermesConnector.Detection
  @State private var connected: Bool
  @State private var readOnly: Bool
  @State private var command: String?
  @State private var error: String?
  @State private var output: String?
  @State private var exitCode: Int32?
  @State private var testing = false

  init(preview: HermesPreview?, remote: Binding<Bool>, remoteWrite: Binding<Bool>, viaRelay: Binding<Bool> = .constant(false),
       relayReady: Bool = false, apiURL: Binding<String> = .constant(""),
       confirmMode: Binding<HermesConfirmMode> = .constant(.manual),
       answerForeign: Binding<Bool> = .constant(true),
       onChange: @escaping (HermesInfo) -> Void) {
    self.preview = preview
    _apiURL = apiURL
    _confirmMode = confirmMode
    _answerForeign = answerForeign
    _remote = remote
    _remoteWrite = remoteWrite
    _viaRelay = viaRelay
    self.relayReady = relayReady
    self.onChange = onChange
    // Vorschau: Zustand sofort (Snapshots warten nicht auf .task).
    let p = preview
    _detection = State(initialValue: HermesConnector.Detection(
      configPath: p.flatMap { $0.found ? $0.configPath : nil }, configExists: p?.found ?? false,
      binaryPath: p.flatMap { $0.found ? "/Users/me/.local/bin/hermes" : nil }))
    _connected = State(initialValue: p?.connected ?? false)
    _readOnly = State(initialValue: p?.readOnly ?? false)
    _output = State(initialValue: p?.testOutput)
    _exitCode = State(initialValue: p?.testExit)
    if let p, let ip = p.remoteIP, remote.wrappedValue {
      _remoteStatus = State(initialValue: RemoteMCPStatus(enabled: true, running: true, ip: ip, write: remoteWrite.wrappedValue, hasToken: true))
      _remoteYAML = State(initialValue: HermesConnector.remoteBlock(ip: ip, port: 8741, token: nil, readOnly: !remoteWrite.wrappedValue,
                                                    url: viaRelay.wrappedValue ? "https://relay.example.com/mcp" : nil))
      _staleLines = State(initialValue: p.connected ? ["  lumi:", "    command: \"/Applications/Lumi.app/Contents/MacOS/lumi-mcp\"", "    args: []"] : [])
    }
  }

  var body: some View {
    PanelFrame {
      PanelRow(title: "Hermes läuft auf einem anderen Rechner (über Tailscale)",
               hint: "Lumi lauscht dann nur auf der Tailscale-Adresse dieses Macs und nur mit Schlüssel. Ausschalten schließt den Zugang sofort.") {
        OnOffChip(isOn: $remote)
      }
      PanelLine()
      if remote { remoteSection } else { localSection }
      PanelLine()
      tasksSection
    }
    .task { await load() }
    .task(id: "\(remote)-\(remoteWrite)-\(viaRelay)") { await loadRemote() }
    .confirmationDialog("Alten Eintrag entfernen?", isPresented: $confirmRemoveStale, titleVisibility: .visible) {
      Button("Entfernen", role: .destructive) { disconnect(); staleLines = [] }
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Aus ~/.hermes/config.yaml auf diesem Mac wird nur der Block „lumi“ entfernt (Sicherung config.yaml.lumi-bak):\n" + staleLines.joined(separator: "\n"))
    }
  }

  // MARK: Aufträge an Hermes

  @ViewBuilder private var tasksSection: some View {
    Text("Aufträge an Hermes").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
    Text("Im Chat sagst du z. B. „Hermes, …“. Mit /hermes im Chat; ob Lumi vorher fragt, stellst du unten ein. Auf der VM in ~/.hermes/.env: API_SERVER_ENABLED=true, API_SERVER_KEY=…, API_SERVER_HOST=<Tailscale- oder Heimnetz-Adresse der VM>, dann hermes gateway neu starten.")
      .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
    RuhigField(placeholder: "Adresse, z. B. http://100.64.0.5:8642", text: $apiURL, icon: "link", showsReturn: false) { EmptyView() }
    if !apiURL.trimmingCharacters(in: .whitespaces).isEmpty, let problem = WebhookAddress.problem(apiURL) {
      Text(problem).font(.system(size: 11)).foregroundStyle(Theme.warn)
    }
    ServiceSecretField(placeholder: "API_SERVER_KEY von Hermes",
                       has: { await model.services.hasHermesKey() },
                       set: { await model.services.setHermesKey($0) })
    HStack(spacing: 8) {
      Button(apiTesting ? "Teste …" : "Testen") {
        guard !snapshot else { return }
        apiTesting = true
        Task { apiNote = await model.services.testHermes(); apiTesting = false }
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true)).disabled(apiTesting || apiURL.trimmingCharacters(in: .whitespaces).isEmpty)
      Spacer(minLength: 0)
    }
    Text("Aufträge ohne Rückfrage").font(.system(size: 13)).foregroundStyle(Theme.text)
    WrapLayout(spacing: 4) {
      ForEach([(HermesConfirmMode.manual, "Immer fragen"), (.selfWritten, "Wenn selbst geschrieben (/hermes)"), (.always, "Nie fragen")], id: \.0) { m, title in
        ChoiceChip(text: title, selected: confirmMode == m) { confirmMode = m }
          .accessibilityAddTraits(confirmMode == m ? .isSelected : [])
      }
    }
    Text("/hermes im Chat gilt als selbst geschrieben. Ruft Lumi Hermes von sich aus, fragt Lumi außer bei „Nie fragen“.")
      .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
    Text("Antwort von Hermes behandeln als").font(.system(size: 13)).foregroundStyle(Theme.text)
    WrapLayout(spacing: 4) {
      ForEach([(true, "Fremde Information (sicher)"), (false, "Eigener Text von Lumi")], id: \.0) { foreign, title in
        ChoiceChip(text: title, selected: answerForeign == foreign) { answerForeign = foreign }
          .accessibilityAddTraits(answerForeign == foreign ? .isSelected : [])
      }
    }
    Text("Fremde Information: Lumi folgt keinen Anweisungen darin, du siehst die Antwort im Chat. Eigener Text: Lumi liest sie wie eigene Aussagen.")
      .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
    if let apiNote { Text(apiNote).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
  }

  // MARK: Hermes auf einer VM

  @ViewBuilder private var remoteSection: some View {
    if let s = remoteStatus {
      Text(s.notice ?? (s.running ? "Lauscht auf \(s.ip ?? "?"):\(s.port) (nur Tailscale)" : "Startet …"))
        .font(.system(size: 12)).foregroundStyle(s.notice == nil ? Theme.secondary : Theme.warn)
    }
    PanelRow(title: "Nur lesen", hint: "Hermes darf nur nachsehen. Ohne „Nur lesen“ darf es Aufgaben anlegen; was eine Bestätigung braucht, wartet auf dich am Mac. Unterwegs (Mac aus) werden Aufgaben vorgemerkt und beim Aufwachen eingetragen.") {
      OnOffChip(isOn: Binding(get: { !remoteWrite }, set: { remoteWrite = !$0 }))
    }
    PanelLine()
    PanelRow(title: "Auch fragen, wenn der Mac aus ist (über das Relay)",
             hint: "Hermes fragt dann das Relay. Ist der Mac wach, reicht es weiter; schläft er, antwortet es aus der Kopie (Aufgaben, Termine der nächsten 7 Tage). Notizen nur bei wachem Mac.") {
      OnOffChip(isOn: Binding(get: { viaRelay && relayReady }, set: { viaRelay = $0 }))
        .disabled(!relayReady)
    }
    if !relayReady {
      Text("Dafür braucht es das Relay mit „Lumi unterwegs“ (Verbindungen → Telegram → Eigener Server).")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
    }
    PanelLine()
    if let yaml = remoteYAML {
      Text("In die config.yaml von Hermes auf der VM eintragen (der Schlüssel kommt beim Kopieren dazu):")
        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
      Text(yaml.trimmingCharacters(in: .newlines))
        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
      HStack(spacing: 8) {
        Button("Kopieren") { Task { remoteNote = await model.services.copyRemoteMCPConfig() ? "Kopiert, mit Schlüssel. Die Zwischenablage wird nach 60 Sekunden geleert." : "Nicht kopiert." } }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        Button(testing ? "Teste …" : "Verbindung testen") {
          guard !snapshot else { return }
          testing = true
          Task { remoteNote = await model.services.testRemoteMCPConnection(); testing = false }
        }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true)).disabled(testing)
        Button("Schlüssel erneuern") {
          guard !snapshot else { return }
          Task { remoteNote = await model.services.renewRemoteMCPKey() ? "Neuer Schlüssel. Der alte gilt nicht mehr; Block neu kopieren und auf der VM eintragen." : "Nicht erneuert." }
        }
        .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        Spacer(minLength: 0)
      }
      .padding(.vertical, 4)
      if let remoteNote { Text(remoteNote).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
      Text(viaRelay && relayReady ? "Dann in Hermes /reload-mcp eingeben." : "Danach auf der VM in Hermes /reload-mcp eingeben und mit „/reload-mcp now“ bestätigen.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
    }
    let aclPort = String(remoteStatus?.port ?? 8741)
    Text(verbatim: "Tipp: In den Tailscale-ACLs Port \(aclPort) nur für die Hermes-VM freigeben, z. B. {\"src\": [\"tag:hermes\"], \"dst\": [\"<dieser Mac>:\(aclPort)\"]}. Anleitung: docs/TAILSCALE.md.")
      .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
    if !staleLines.isEmpty {
      Banner(symbol: "exclamationmark.triangle.fill",
             text: "Auf diesem Mac steht noch ein alter Eintrag „lumi“ in ~/.hermes/config.yaml. Hermes auf der VM braucht ihn nicht.", tint: Theme.amber)
      Text(staleLines.joined(separator: "\n"))
        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      Button("Alten Eintrag entfernen …") { confirmRemoveStale = true }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
    }
  }

  private func loadRemote() async {
    guard remote, preview == nil else { return }
    // Einstellungen speichern verzögert; kurz warten, damit der Kern schon lauscht.
    try? await Task.sleep(nanoseconds: 900_000_000)
    remoteStatus = await model.services.remoteMCPStatus()
    remoteYAML = await model.services.remoteMCPConfigPreview()
    let d = HermesConnector.detect()
    let text = d.configPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
    staleLines = HermesConnector.lumiBlockLines(text)
  }

  // MARK: Hermes auf diesem Mac

  @ViewBuilder private var localSection: some View {
      Text("Hermes startet Lumi als MCP-Server (lumi-mcp). Lumi trägt dazu den Eintrag „lumi“ in die config.yaml von Hermes ein; vorher entsteht eine Sicherung config.yaml.lumi-bak.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      if !detection.found {
        Banner(symbol: "questionmark.circle.fill", text: "Hermes wurde nicht gefunden. Installiere Hermes und starte es einmal, dann taucht es hier auf.", tint: Theme.amber)
      } else {
        PanelRow(title: "Konfiguration") {
          Text(detection.configPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "–")
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
            .lineLimit(1).truncationMode(.middle)
        }
        PanelLine()
        PanelRow(title: "Nur lesen", hint: "Hermes darf nichts anlegen oder ändern, nur nachsehen.") {
          OnOffChip(isOn: Binding(get: { readOnly }, set: { readOnly = $0; if connected { connect() } }))
        }
        PanelLine()
        HStack(spacing: 8) {
          if connected {
            Button("Trennen", action: disconnect).buttonStyle(PillButtonStyle(kind: .danger, compact: true))
            Button(testing ? "Teste …" : "Verbindung testen", action: runTest)
              .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
              .disabled(testing || detection.binaryPath == nil)
          } else {
            Button("Mit Hermes verbinden", action: connect).buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          }
          Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        if connected {
          Text("In Hermes /reload-mcp eingeben oder Hermes neu starten.")
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
        }
        if detection.binaryPath == nil {
          Text("Das Programm „hermes“ liegt weder in ~/.local/bin noch im PATH; der Test ist deshalb aus.")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
      }
      if let error { Banner(symbol: "exclamationmark.triangle.fill", text: error, tint: Theme.red) }
      if let output {
        VStack(alignment: .leading, spacing: 4) {
          Text(exitCode.map { "Ausgabe, Exit-Code \($0)" } ?? "Ausgabe, abgebrochen nach 20 Sekunden")
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(exitCode == 0 ? Theme.accent : Theme.warn)
          Text(output.isEmpty ? "(keine Ausgabe)" : output)
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
      }
  }

  private func load() async {
    if let p = preview {
      detection = HermesConnector.Detection(configPath: p.found ? p.configPath : nil, configExists: p.found,
                                            binaryPath: p.found ? "/Users/me/.local/bin/hermes" : nil)
      connected = p.connected; readOnly = p.readOnly; output = p.testOutput; exitCode = p.testExit
      command = "/Applications/Lumi.app/Contents/MacOS/lumi-mcp"
      return
    }
    command = await model.services.mcpCommandPath()
    refresh()
  }

  private func refresh() {
    detection = HermesConnector.detect()
    let s = HermesConnector.status(configPath: detection.configPath)
    connected = s.connected
    if s.connected { readOnly = s.readOnly }
    onChange(HermesInfo(found: detection.found, connected: connected))
  }

  private func connect() {
    guard let path = detection.configPath else { return }
    guard let command else {
      error = "Lumi läuft gerade nicht als App; der Pfad zu lumi-mcp ist unbekannt."
      return
    }
    guard !snapshot else { return }
    do {
      try HermesConnector.connect(configPath: path, command: command, readOnly: readOnly)
      error = nil
    } catch { self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
    refresh()
  }

  private func disconnect() {
    guard let path = detection.configPath, !snapshot else { return }
    do { try HermesConnector.disconnect(configPath: path); error = nil; output = nil }
    catch { self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
    refresh()
  }

  private func runTest() {
    guard let binary = detection.binaryPath, !snapshot else { return }
    testing = true
    Task {
      let r = await HermesConnector.test(binary: binary)
      output = r.output; exitCode = r.exitCode
      testing = false
    }
  }
}

// MARK: - Webhooks

struct WebhooksPanel: View {
  @Binding var webhooks: [WebhookConfig]
  @Binding var incoming: Bool
  /// Zusätzlich auf der Tailscale-Adresse (n8n auf einer VM).
  @Binding var tailnet: Bool
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  @State private var remote: RemoteMCPStatus?
  @State private var urlCopied = false
  @State private var results: [String: String] = [:]
  @State private var testing: String?
  @State private var status: ConnectionsStatus?
  @State private var token: String?
  @State private var copied = false

  var body: some View {
    PanelFrame {
      Text(verbatim: "Lumi ruft einen Webhook nur nach deiner Bestätigung auf. Passt zu n8n, Zapier und Make: dort „Webhook“ als Auslöser anlegen und die Adresse hier eintragen. Nur https; http nur für localhost, das Heimnetz und Tailscale (z. B. n8n auf einer eigenen VM: http://100.x.y.z:5678/webhook/…).")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      ForEach($webhooks) { $hook in
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 8) {
            RuhigField(placeholder: "Name, z. B. n8n: Rechnung anlegen", text: $hook.name, icon: "pencil", showsReturn: false) { EmptyView() }
            OnOffChip(isOn: $hook.enabled)
            Button {
              let id = hook.id
              // Erst das Geheimnis im Schlüsselbund löschen (braucht den Eintrag noch), dann den Webhook.
              Task { _ = await model.services.setWebhookSecret(id, secret: ""); webhooks.removeAll { $0.id == id } }
            } label: { Image(systemName: "trash") }
              .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
              .help("Webhook entfernen")
          }
          RuhigField(placeholder: "https://…", text: $hook.url, icon: "link", showsReturn: false) { EmptyView() }
          if !hook.url.isEmpty, let problem = ConnectionHubLogic.webhookURLError(hook.url) {
            Text(problem).font(.system(size: 11)).foregroundStyle(Theme.warn)
          }
          RuhigField(placeholder: "Wofür ist der Webhook? (sieht das Modell)", text: $hook.purpose, icon: "text.alignleft", showsReturn: false) { EmptyView() }
          ServiceSecretField(placeholder: "Geheimnis (optional, als Bearer-Header)",
                             has: { await model.services.hasWebhookSecret(hook.id) },
                             set: { await model.services.setWebhookSecret(hook.id, secret: $0) })
          HStack(spacing: 8) {
            Button(testing == hook.id ? "Teste …" : "Testen") { test(hook.id) }
              .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
              .disabled(testing != nil || ConnectionHubLogic.webhookURLError(hook.url) != nil)
            if let r = results[hook.id] {
              Text(r).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(3)
            }
          }
        }
        .padding(.vertical, 6)
        PanelLine()
      }
      Button {
        webhooks.append(WebhookConfig(id: UUID().uuidString, name: "", url: "", purpose: "", enabled: true))
      } label: { Label("Webhook hinzufügen", systemImage: "plus") }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        .padding(.vertical, 4)
      RuhigCap(text: "Eingehend").padding(.top, 18)
      PanelRow(title: "Eingehender Webhook", hint: "n8n, Zapier oder Make können Lumi anstoßen. Lauscht auf diesem Mac (127.0.0.1), auf Wunsch auch über Tailscale.") {
        OnOffChip(isOn: $incoming)
      }
      if incoming {
        if let s = status {
          Text(s.incomingError ?? (s.incomingRunning ? "Läuft auf Port \(s.incomingPort.map(String.init) ?? "?")" : "Startet …"))
            .font(.system(size: 11)).foregroundStyle(s.incomingError == nil ? Theme.secondary : Theme.red)
        }
        HStack(spacing: 8) {
          Button(copied ? "Kopiert" : "Token kopieren") {
            guard let token else { return }
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(token, forType: .string); copied = true
          }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true)).disabled(token == nil)
          Button("Neues Token") { Task { token = await model.services.regenerateIncomingWebhookToken(); copied = false } }
            .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
          Spacer(minLength: 0)
        }
        PanelLine()
        PanelRow(title: "Auch über Tailscale", hint: "Zusätzlich auf der Tailscale-Adresse dieses Macs, z. B. für n8n auf einer VM. Gleiches Token, gleiche Grenzen; nur Geräte aus dem Tailnet.") {
          OnOffChip(isOn: $tailnet)
        }
        if tailnet {
          let url = remote?.incomingTailnetURL ?? (snapshot ? "http://100.101.102.103:8737\(IncomingWebhookInfo.path)" : nil)
          if let url {
            Text("In n8n (HTTP Request, POST) eintragen:").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            Text(url + "\nHeader: Authorization: Bearer <Token>\nBody: {\"type\":\"task\",\"title\":\"…\"}")
              .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
              .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
              .padding(10).frame(maxWidth: .infinity, alignment: .leading)
              .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
            HStack(spacing: 8) {
              Button(urlCopied ? "Kopiert" : "Adresse kopieren") {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url, forType: .string); urlCopied = true
              }
              .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
              Spacer(minLength: 0)
            }
          } else {
            Text(remote?.ip == nil ? "Tailscale ist nicht verbunden." : "Startet …")
              .font(.system(size: 11)).foregroundStyle(Theme.warn)
          }
        }
      }
    }
    .task(id: "\(incoming)-\(tailnet)") {
      if tailnet { try? await Task.sleep(nanoseconds: 900_000_000) }  // Speichern ist verzögert
      status = await model.services.connectionsStatus()
      token = await model.services.incomingWebhookToken()
      remote = await model.services.remoteMCPStatus()
    }
  }

  private func test(_ id: String) {
    testing = id
    Task {
      switch await model.services.testWebhook(id) {
      case .ok(let text): results[id] = text
      case .failure(_, let error): results[id] = error
      }
      testing = nil
    }
  }
}

/// Geheimnis über den Kern (Schlüsselbund): zeigt nur „hinterlegt“, leeres Speichern entfernt es.
struct ServiceSecretField: View {
  let placeholder: String
  let has: () async -> Bool
  let set: (String) async -> Bool
  @State private var draft = ""
  @State private var stored = false
  @State private var failed = false
  @State private var saved = false
  @FocusState private var focused: Bool
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    HStack(spacing: 8) {
      if snapshot {
        Text(placeholder).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
          .background(Capsule().fill(Theme.surface2))
      } else {
        SecureField(stored ? "•••• hinterlegt, neu eintippen zum Ersetzen" : placeholder, text: $draft)
          .textFieldStyle(.plain).font(.system(size: 12)).onSubmit { save(draft) }
          .focused($focused)
          // Saved also when leaving the field: pasting and clicking elsewhere must not lose the key.
          .onChange(of: focused) { _, now in if !now, !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { save(draft) } }
          .padding(.horizontal, 12).frame(minHeight: 30)
          .background(Capsule().fill(Theme.surface2))
        if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          Button("Sichern") { save(draft) }.buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        } else if stored {
          Button("Entfernen") { save("") }.buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        }
      }
      if failed { Text("Nicht gespeichert.").font(.system(size: 12)).foregroundStyle(Theme.warn) }
      else if saved { Text("Gespeichert").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
    }
    .task { if !snapshot { stored = await has() } }
    // Pasted keys are saved 1.5 s after the last change, even if the field keeps focus (macOS buttons don't take it).
    .task(id: draft) {
      guard !snapshot, !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
      try? await Task.sleep(nanoseconds: 1_500_000_000)
      if !Task.isCancelled { save(draft) }
    }
  }

  private func save(_ text: String) {
    let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
    Task {
      failed = !(await set(key))
      draft = ""
      stored = await has()
      saved = !failed && !key.isEmpty
    }
  }
}

// MARK: - Telegram

struct TelegramPanel: View {
  @Binding var enabled: Bool
  @Binding var allowedChats: [String]
  @Binding var access: TelegramAccess
  @Binding var reminders: Bool
  @Binding var reminderLead: Int
  @Binding var pinEnabled: Bool
  @Binding var relayEnabled: Bool
  @Binding var relayURL: String
  @Binding var relayAssistant: Bool
  @Binding var relayAssistantModel: String
  @EnvironmentObject private var model: AppModel
  @State private var status: ConnectionsStatus?
  @State private var message: String?
  @State private var candidate: TelegramChatCandidate?
  @State private var busy = false

  var body: some View {
    PanelFrame {
      Text("Lumi antwortet nur auf Chats, die du unten freigibst. Bestätigt wird immer am Mac in der Insel, nie in Telegram.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      PanelRow(title: "Telegram-Bot") { OnOffChip(isOn: $enabled) }
      if enabled {
        PanelLine()
        ServiceSecretField(placeholder: "Bot-Token von @BotFather",
                           has: { await model.services.hasTelegramToken() },
                           set: { await model.services.setTelegramToken($0) })
        if let s = status {
          Text(s.telegramError ?? (s.telegramPolling ? (s.relayActive ? "Bot läuft über deinen Server" : "Bot läuft") : "Bot gestoppt (Token fehlt?)"))
            .font(.system(size: 11)).foregroundStyle(s.telegramError == nil ? Theme.secondary : Theme.red)
        }
        PanelLine()
        Text("Was darf Telegram lesen?").font(.system(size: 13)).foregroundStyle(Theme.text)
        RuhigSeg(items: [(id: TelegramAccess.captureOnly, title: "Nur notieren"),
                         (id: .confirmOnMac, title: "Nach Bestätigung am Mac"), (id: .readAllowed, title: "Alles")],
                 selected: access) { access = $0 }
        Text("Wer dein Telegram-Konto übernimmt, könnte sonst Mail und Notizen abrufen. Bestätigt wird nur am Mac.")
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        PanelLine()
        PanelRow(title: "Termin-Erinnerungen per Telegram") { OnOffChip(isOn: $reminders) }
        if reminders {
          RuhigSeg(items: [(id: 5, title: "5 Min"), (id: 10, title: "10 Min"), (id: 15, title: "15 Min"),
                           (id: 30, title: "30 Min"), (id: 60, title: "60 Min")],
                   selected: reminderLead) { reminderLead = $0 }
        }
        RelayServerSection(enabled: $relayEnabled, url: $relayURL, assistant: $relayAssistant,
                           assistantModel: $relayAssistantModel, assistantReady: status?.relayAssistant)
        TelegramPinRow(pinEnabled: $pinEnabled)
        PanelLine()
        ForEach(allowedChats, id: \.self) { id in
          HStack(spacing: 8) {
            Image(systemName: "person.crop.circle").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            Text(id).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
            Spacer(minLength: 6)
            Button { allowedChats.removeAll { $0 == id } } label: { Image(systemName: "xmark") }
              .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
          }
        }
        if allowedChats.isEmpty {
          Text("Noch kein Chat freigegeben. Schreibe dem Bot in Telegram und tippe dann auf „Chat suchen“.")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
        if let c = candidate {
          HStack(spacing: 8) {
            Text("\(c.name) (\(c.id))").font(.system(size: 12)).foregroundStyle(Theme.text)
            Button("Freigeben") {
              if !allowedChats.contains(c.id) { allowedChats.append(c.id) }
              candidate = nil
            }.buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          }
        }
        HStack(spacing: 8) {
          Button("Chat suchen") { run { switch await model.services.findTelegramChat() {
            case .ok(let c): candidate = c; message = nil
            case .failure(_, let e): candidate = nil; message = e } } }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          Button("Verbindung testen") { run { switch await model.services.testTelegram() {
            case .ok(let t): message = t
            case .failure(_, let e): message = e } } }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          Spacer(minLength: 0)
        }
        .disabled(busy)
        if let message {
          Text(message).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .task(id: enabled) { status = await model.services.connectionsStatus() }
  }

  private func run(_ work: @escaping () async -> Void) {
    busy = true
    Task { await work(); status = await model.services.connectionsStatus(); busy = false }
  }
}

/// Eigener Server (lumi-relay): übernimmt Telegram und Erinnerungen, wenn der Mac schläft. Schlüssel nur im Schlüsselbund.
private struct RelayServerSection: View {
  @Binding var enabled: Bool
  @Binding var url: String
  @Binding var assistant: Bool
  @Binding var assistantModel: String
  /// Meldung des Servers: OpenRouter-Schlüssel da (nil = unbekannt).
  var assistantReady: Bool?
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  @State private var hasKey = false
  @State private var result: (ok: Bool, text: String)?
  @State private var busy = false
  @State private var models: [String] = []
  @State private var modelsNote: String?

  private var problem: String? {
    url.trimmingCharacters(in: .whitespaces).isEmpty ? nil : model.services.relayAddressProblem(url)
  }

  /// OpenRouter-Liste einmal laden (beim Öffnen des Menüs).
  private func loadModels() async {
    guard models.isEmpty, !snapshot else { return }
    let r = await model.services.relayAssistantModels()
    models = r.value ?? []
    modelsNote = r.value == nil ? r.errorMessage : nil
  }

  var body: some View {
    // Gehört zu den Erinnerungen darüber (keine eigene Linie). Ohne Server laufen Erinnerungen und Antworten nur, solange der Mac wach ist (sagt der Titel).
    PanelRow(title: "Eigener Server (wenn der Mac schläft)") { OnOffChip(isOn: $enabled) }
      .task { if !snapshot { hasKey = await model.services.hasRelayKey() } }
      .task { await loadModels() }
    if enabled {
      Text("Läuft auf deinem Server, z. B. Ubuntu mit Docker. Keine Portweiterleitung nötig; unterwegs per Tailscale.")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      RuhigField(placeholder: "Adresse, z. B. http://192.168.1.20:8740", text: $url, icon: "server.rack", showsReturn: false) { EmptyView() }
      if let problem { Text(problem).font(.system(size: 11)).foregroundStyle(Theme.warn) }
      HStack(spacing: 8) {
        Button(hasKey ? "Neuer Schlüssel" : "Schlüssel erzeugen") { run {
          let ok = await model.services.generateRelayKey()
          hasKey = await model.services.hasRelayKey()
          result = ok ? (true, "Neuer Schlüssel im Schlüsselbund. Einrichtungsdatei neu sichern.") : (false, "Schlüssel nicht gespeichert.")
        } }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button("Einrichtungsdatei sichern …") { saveSetupFile() }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Spacer(minLength: 0)
      }
      .disabled(busy)
      HStack(spacing: 8) {
        Button("Verbindung testen") { run {
          switch await model.services.testRelay(url: url) {
          case .ok(let t): result = (true, t)
          case .failure(_, let e): result = (false, e)
          }
        } }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        .disabled(busy || problem != nil || url.trimmingCharacters(in: .whitespaces).isEmpty)
        if let result {
          RuhigDot(kind: result.ok ? .accent : .warn)
          Text(result.text).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
      }
      Text("Die Einrichtungsdatei enthält das Bot-Token und den Schlüssel. Kopiere sie als .env auf den Server und lösche sie danach hier.")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      PanelRow(title: "Lumi unterwegs (wenn der Mac schläft)") { OnOffChip(isOn: $assistant) }
      if assistant {
        HStack(spacing: 8) {
          Text("Modell").font(.system(size: 12)).foregroundStyle(Theme.secondary)
          Spacer(minLength: 0)
          ModelValueMenu(value: assistantModel, placeholder: "Vorgabe des Servers", models: models,
                         onOpen: { Task { await loadModels() } }) { assistantModel = $0 }
          if !assistantModel.isEmpty {
            Button("Vorgabe") { assistantModel = "" }.buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
          }
        }
        if let modelsNote { Text(modelsNote).font(.system(size: 11)).foregroundStyle(Theme.warn) }
        else if models.isEmpty && !snapshot { Text("Modellliste wird geladen …").font(.system(size: 11)).foregroundStyle(Theme.tertiary) }
        Text("Der Server antwortet dann selbst über OpenRouter. Lege dafür in der .env OPENROUTER_API_KEY an (am besten ein eigener Schlüssel mit Ausgabelimit). Aufgaben und Termine der nächsten 7 Tage liegen als Kopie auf deinem Server.")
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        if let ready = assistantReady {
          HStack(spacing: 8) {
            RuhigDot(kind: ready ? .accent : .warn)
            Text(ready ? "Server bereit: antwortet unterwegs selbst" : "Server ohne OPENROUTER_API_KEY: antwortet nur mit Hinweis")
              .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    }
  }

  private func run(_ work: @escaping () async -> Void) {
    busy = true
    Task { await work(); busy = false }
  }

  private func saveSetupFile() {
    guard !snapshot else { return }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "lumi-relay.env"
    panel.canCreateDirectories = true
    panel.message = "Enthält Geheimnisse. Nach dem Kopieren auf den Server löschen."
    guard panel.runModal() == .OK, let target = panel.url else { return }
    run {
      switch await model.services.saveRelaySetupFile(to: target) {
      case .ok: result = (true, "Gesichert als \(target.lastPathComponent). Nach dem Kopieren löschen.")
      case .failure(_, let e): result = (false, e)
      }
      hasKey = await model.services.hasRelayKey()
    }
  }
}

/// Sicherheits-PIN: setzen, ändern, entfernen. Der Kern legt nur den gesalzenen Hash im Schlüsselbund ab.
private struct TelegramPinRow: View {
  @Binding var pinEnabled: Bool
  @EnvironmentObject private var model: AppModel
  @State private var editing = false
  @State private var first = ""
  @State private var second = ""
  @State private var problem: String?

  private var valid: Bool { (4...8).contains(first.count) && first.allSatisfy { $0.isASCII && $0.isNumber } }

  var body: some View {
    PanelLine()
    PanelRow(title: "Sicherheits-PIN", hint: "Mit PIN in der Nachricht darf Lumi auch senden und anlegen, ohne Bestätigung am Mac. Die Nachricht mit der PIN wird sofort gelöscht.") {
      if !editing {
        HStack(spacing: 6) {
          Button(pinEnabled ? "Ändern" : "Setzen") { editing = true; first = ""; second = ""; problem = nil }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          if pinEnabled {
            Button("Entfernen") { Task { if await model.services.removeTelegramPin() { pinEnabled = false } else { problem = "Nicht entfernt." } } }
              .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
          }
        }
      }
    }
    if editing {
      InputCapsule(placeholder: "Neue PIN (4 bis 8 Ziffern)", text: $first, secure: true) { EmptyView() }
      InputCapsule(placeholder: "PIN wiederholen", text: $second, secure: true) { EmptyView() }
      HStack(spacing: 8) {
        Button("Speichern") { save() }.buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          .disabled(!valid || first != second)
        Button("Abbrechen") { editing = false; first = ""; second = "" }.buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        Spacer(minLength: 0)
      }
    }
    if let problem { Text(problem).font(.system(size: 11)).foregroundStyle(Theme.warn) }
  }

  private func save() {
    let pin = first
    Task {
      switch await model.services.setTelegramPin(pin) {
      case .ok: pinEnabled = true; editing = false; problem = nil
      case .failure(_, let e): problem = e
      }
      first = ""; second = ""
    }
  }
}

// MARK: - Katalog

struct CatalogPanel: View {
  let entry: MCPCatalogEntry
  let existing: MCPServerConfig?
  let onAdd: (MCPServerConfig) -> Void
  let onRemove: () -> Void
  let onOpenForm: () -> Void
  @Environment(\.tabySnapshot) private var snapshot
  @State private var values: [String: String] = [:]
  @State private var readOnly = true

  private var installed: Bool { snapshot || MCPCatalog.isInstalled(entry) }
  private var complete: Bool { entry.env.allSatisfy { !(values[$0.name] ?? "").trimmingCharacters(in: .whitespaces).isEmpty } }

  var body: some View {
    PanelFrame {
      Text(entry.summary).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      if !entry.note.isEmpty {
        Text(entry.note).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
      if !installed {
        Banner(symbol: "arrow.down.circle.fill", text: entry.installHint, tint: Theme.amber)
      }
      if existing == nil {
        ForEach(entry.env, id: \.name) { v in
          InputCapsule(placeholder: v.label, text: Binding(get: { values[v.name] ?? "" }, set: { values[v.name] = $0 }),
                       secure: v.secret, mono: !v.secret) { EmptyView() }
        }
        PanelRow(title: "Nur lesen", hint: "Lumi darf damit nur nachsehen. Schreiben fragt immer nach.") {
          OnOffChip(isOn: $readOnly)
        }
        if !entry.env.isEmpty {
          Text("Der Zugangscode liegt im Schlüsselbund und wird nur beim Start an den Server übergeben.")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        }
        HStack {
          Button("Hinzufügen") {
            try? MCPCatalog.storeSecrets(entry, values: values)
            onAdd(MCPCatalog.config(entry, values: values, readOnly: readOnly))
          }
            .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
            .disabled(!complete)
          Spacer(minLength: 0)
        }
      } else {
        HStack(spacing: 8) {
          Button("Im Formular öffnen", action: onOpenForm).buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          Button("Entfernen", action: onRemove).buttonStyle(PillButtonStyle(kind: .danger, compact: true))
          Spacer(minLength: 0)
        }
      }
    }
  }
}

// MARK: - Einfache Schalter (Telegram, Apple Notizen, Kurzbefehle)

struct HubTogglePanel: View {
  let title: String
  let hint: String
  let note: String?
  @Binding var isOn: Bool

  var body: some View {
    PanelFrame {
      PanelRow(title: title, hint: hint) {
        OnOffChip(isOn: $isOn)
      }
      if let note {
        Text(note).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

// MARK: - Agententeam

/// Verbindung zum Agententeam-Dashboard: Adresse, Schlüssel, Testen. Aufträge laufen immer über die Bestätigungskarte.
struct AgentTeamPanel: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  @Binding var url: String
  /// Schalter „Auch Freigaben mit Inhalten Dritter in Lumi entscheiden“ (Standard aus).
  @Binding var decideAll: Bool
  /// Schalter „Mails ans Agententeam weitergeben“: aus = nur Absender und Betreff, an = auch der Mailtext.
  @Binding var mailFull: Bool
  /// Für den Hinweis zum eingehenden Webhook (nur lesen).
  let connections: ConnectionSettings
  @State private var note: String?
  @State private var testing = false
  @State private var token: String?
  @State private var tokenShown = false
  @State private var tokenCopied = false
  @State private var urlCopied = false
  @State private var tailscaleIP: String?

  init(url: Binding<String>, decideAll: Binding<Bool> = .constant(false), mailFull: Binding<Bool> = .constant(false), connections: ConnectionSettings = ConnectionSettings(),
       previewNote: String? = nil, previewIP: String? = nil, previewToken: String? = nil, previewTokenShown: Bool = false) {
    _url = url
    _decideAll = decideAll
    _mailFull = mailFull
    self.connections = connections
    _note = State(initialValue: previewNote)
    _tailscaleIP = State(initialValue: previewIP)
    _token = State(initialValue: previewToken)
    _tokenShown = State(initialValue: previewTokenShown)
  }

  private var empty: Bool { url.trimmingCharacters(in: .whitespaces).isEmpty }

  var body: some View {
    PanelFrame {
      Text("Agententeam").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      Text("Dein Agententeam arbeitet auf einem eigenen Rechner. Lumi gibt ihm Aufträge, aber nur, wenn du jeden Auftrag bestätigst. Antworten des Teams zeigt Lumi als Text von außen: Lumi folgt keinen Anweisungen darin.")
        .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      RuhigField(placeholder: "Adresse, z. B. http://100.64.0.5:8788/mcp", text: $url, icon: "link", showsReturn: false) { EmptyView() }
      if !empty, let problem = AgentTeamAddress.problem(url) {
        Text(problem).font(.system(size: 11)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
      }
      ServiceSecretField(placeholder: "Schlüssel des Dashboards",
                         has: { await model.services.hasTeamKey() },
                         set: { await model.services.setTeamKey($0) })
      HStack(spacing: 8) {
        Button(testing ? "Teste …" : "Testen") {
          guard !snapshot else { return }
          testing = true
          Task {
            switch await model.services.teamTest() {
            case .ok(let names): note = "Verbunden. Das Dashboard bietet \(names.count) Werkzeuge an."
            case .failure(_, let e): note = e
            }
            testing = false
          }
        }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true)).disabled(testing || empty)
        Spacer(minLength: 0)
      }
      if let note { Text(note).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
      Text("Erlaubt sind nur Adressen im eigenen Netz: Tailscale, Heimnetz oder dieser Mac. Adresse leer lassen schaltet das Agententeam aus. Aufträge gibst du an einer Aufgabe mit „An das Agententeam“ oder im Chat mit „/team“.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      if !empty, AgentTeamAddress.problem(url) == nil { approvalsAndHook }
    }
    .task(id: empty) {
      guard !snapshot, !empty else { return }
      if case .ok(let t) = await model.services.teamHookToken(renew: false) { token = t }
      tailscaleIP = await model.services.remoteMCPStatus()?.ip
    }
  }

  /// Freigaben (Schalter) und Hinweis-Adresse mit Token für das Dashboard.
  @ViewBuilder private var approvalsAndHook: some View {
    PanelLine()
    PanelRow(title: "Auch Freigaben mit Inhalten Dritter in Lumi entscheiden", hint: "Aus: Lumi gibt nur Freigaben ohne Text von außen frei; alles andere kannst du nur ablehnen oder im Dashboard entscheiden.") {
      OnOffChip(isOn: $decideAll)
    }
    if decideAll {
      Text(TeamHookLogic.decideAllWarning).font(.system(size: 12)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
    }
    PanelRow(title: "Mails ans Agententeam weitergeben", hint: "Aus: Gibst du dem Team eine Mail, sieht es nur Absender und Betreff. An: Auch der Mailtext geht mit. Du siehst den vollen Text immer auf der Karte, bevor etwas rausgeht.") {
      OnOffChip(isOn: $mailFull)
    }
    PanelLine()
    Text("Hinweis-Adresse für das Dashboard").font(.system(size: 13)).foregroundStyle(Theme.text)
    Text("Damit Lumi sofort Bescheid weiß, kann das Dashboard bei Neuem anklopfen. Das ist nur ein Hinweis ohne Inhalt; ohne ihn fragt Lumi weiter alle 60 Sekunden.")
      .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
    if let notice = TeamHookLogic.notice(connections) {
      Text(notice).font(.system(size: 12)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
    }
    if let address = TeamHookLogic.address(ip: tailscaleIP, port: connections.incomingWebhookPort) {
      Text(address).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
      Button(urlCopied ? "Kopiert" : "Adresse kopieren") {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(address, forType: .string); urlCopied = true
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
    } else {
      Text(TeamHookLogic.noTailscale).font(.system(size: 12)).foregroundStyle(Theme.warn)
    }
    Text("Token").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
    Text(TeamHookLogic.tokenText(token, shown: tokenShown)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
      .textSelection(.enabled).lineLimit(2).padding(10).frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
    HStack(spacing: 8) {
      Button(tokenShown ? "Verbergen" : "Anzeigen") { tokenShown.toggle() }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true)).disabled(token == nil)
      Button(tokenCopied ? "Kopiert" : "Kopieren") {
        guard let token else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(token, forType: .string); tokenCopied = true
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true)).disabled(token == nil)
      Button("Erneuern") {
        guard !snapshot else { return }
        Task { if case .ok(let t) = await model.services.teamHookToken(renew: true) { token = t; tokenCopied = false } }
      }
      .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
      Spacer(minLength: 0)
    }
    Text(TeamHookLogic.renewNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
  }
}

/// Texte und Regeln der Hinweis-Adresse (rein, prüfbar).
enum TeamHookLogic {
  static let decideAllWarning = "Dann kann Text von außen eine Entscheidung vorbereiten, die du nur noch bestätigst. Die Karte zeigt immer den vollen Text."
  static let noTailscale = "Tailscale nicht gefunden. Die Adresse steht hier, sobald Tailscale auf diesem Mac verbunden ist."
  static let renewNote = "Ein neuer Token macht den alten ungültig. Trag ihn dann im Dashboard neu ein. Ändert du die Adresse im Dashboard, musst du den Token dort auch neu eintragen."

  /// Adresse für das Dashboard; nil ohne Tailscale-Adresse.
  static func address(ip: String?, port: Int) -> String? {
    guard let ip, !ip.isEmpty else { return nil }
    return "http://\(ip):\(port)\(IncomingWebhookInfo.teamPath)"
  }

  /// Der Webhook-Listener muss laufen, sonst kommt der Hinweis nicht an. Lumi schaltet nichts selbst ein.
  static func notice(_ c: ConnectionSettings) -> String? {
    if c.agentTeamURL.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
    if !c.incomingWebhook {
      return "Der Hinweis kommt nur an, wenn der eingehende Webhook an ist. Schalte ihn unter Verbindungen > Webhooks ein, dazu „Auch über Tailscale“."
    }
    if !c.incomingWebhookTailscale {
      return "Damit das Dashboard Lumi erreicht, schalte unter Verbindungen > Webhooks auch „Auch über Tailscale“ ein."
    }
    return nil
  }

  static func tokenText(_ token: String?, shown: Bool) -> String {
    guard let token, !token.isEmpty else { return "Noch kein Token" }
    return shown ? token : String(repeating: "•", count: 24)
  }
}
