// Reiter "Netzwerk" (optional, Paket 6): WLAN-Karte, Geräte im eigenen Netz
// (Scan, umbenennen, als bekannt markieren, Ping/Ports/Aufwecken) und
// Werkzeuge (Ping, Ports, Speedtest, DNS, öffentliche IP). Alle Aufrufe gehen
// über `model.services`; danach wird der Stand neu geladen.
import SwiftUI
import TabyCore

/// Vorbelegung für Snapshots und Prüfungen (ohne Kern).
struct NetworkPreview {
  var tool: NetworkTool?
  var expandedId: String?
  var host: String?
  var pingResult: PingResult?
  var portResults: [PortResult]?
  var dns: DnsResult?
  var publicIP: String?
  /// Profi-Bereich (Paket 7).
  var pro = NetworkProPreview()
}

struct NetworkView: View {
  let network: NetworkState?
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @State private var tool: NetworkTool
  @State private var expandedId: String?
  @State private var nameDraft = ""
  @State private var pingHost: String
  @State private var portHost: String
  @State private var dnsName = ""
  @State private var pingResult: PingResult?
  @State private var portResults: [PortResult]?
  @State private var dns: DnsResult?
  @State private var publicIP: String?
  @State private var speed: SpeedResult?
  @State private var devicesCollapsed: Bool
  @State private var busy = false
  @State private var scanning = false
  @State private var error: String?
  @State private var note: String?
  private let proPreview: NetworkProPreview

  /// Höhe des scrollbaren Bereichs im eingeklappten Zustand (Kopf + Polster = 380).
  static let scrollHeight: CGFloat = 320

  init(network: NetworkState?, preview: NetworkPreview = NetworkPreview()) {
    self.network = network
    self.proPreview = preview.pro
    _tool = State(initialValue: preview.tool ?? .ping)
    _expandedId = State(initialValue: preview.expandedId)
    _devicesCollapsed = State(initialValue: preview.expandedId == nil)
    _pingHost = State(initialValue: preview.host ?? "")
    _portHost = State(initialValue: preview.host ?? "")
    _pingResult = State(initialValue: preview.pingResult)
    _portResults = State(initialValue: preview.portResults)
    _dns = State(initialValue: preview.dns)
    _publicIP = State(initialValue: preview.publicIP)
  }

  private var today: String { LocalTime.datePart(NowResolver.now(nowEnv)) }

  private func enable() {
    Task {
      _ = await model.services.updateSettings(SettingsPatch(networkToolsEnabled: true), apiKey: nil)
      await model.refresh()
    }
  }

  var body: some View {
    if let network {
      let info = network.info
      VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 8) {
          if let chip = NetworkLogic.onlineChip(info) { RuhigMeta(text: chip.text, dot: chip.online ? .accent : .warn) }
          Spacer(minLength: 0)
          refreshButton
        }
        if let error { Banner(symbol: "exclamationmark.circle.fill", text: error, tint: Theme.warn) }
        if let note { Banner(symbol: "checkmark.circle.fill", text: note, tint: Theme.accent) }
        CappedScroll(maxHeight: Self.scrollHeight) {
          VStack(alignment: .leading, spacing: 26) {
            thisMac(info)
            devicesSection(network)
            toolsSection(network)
            NetworkProSection(network: network, preview: proPreview)
          }
        }
      }
    } else {
      VStack(alignment: .leading, spacing: 10) {
        EmptyState(symbol: "network", title: NetworkLogic.offTitle, subtitle: "Zeigt dein WLAN, Geräte im Heimnetz, Geschwindigkeit und mehr.")
        Button("Netzwerk einschalten") { enable() }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          .frame(maxWidth: .infinity)
      }
    }
  }

  // MARK: Dieser Mac

  /// Zeile mit Status-Punkt, Name und Wert rechts (nur mit Wert).
  @ViewBuilder
  private func infoRow(_ label: String, _ value: String?, dot: RuhigDot.Kind? = nil) -> some View {
    if let value {
      RuhigRow {
        if let dot { RuhigDot(kind: dot) } else { Color.clear.frame(width: 6, height: 6) }
        Text(label).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
        Spacer(minLength: 8)
        Text(value).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1).truncationMode(.middle)
          .textSelection(.enabled)
      }
    }
  }

  private func thisMac(_ info: NetworkInfo?) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      RuhigCap(text: "Dieser Mac").padding(.bottom, 6)
      if let info {
        infoRow("WLAN", [NetworkLogic.wlanTitle(info), info.txRate.map { "\(NetworkLogic.mbit($0)) Mbit/s" }]
          .compactMap { $0 }.joined(separator: " · "), dot: info.online ? .accent : .warn)
        if info.ssid == nil, let hint = info.ssidHint {
          Text(hint).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
        }
        if let quality = NetworkLogic.signalQuality(info.rssi), let rssi = info.rssi {
          infoRow("Signal", "\(quality) (\(rssi) dBm)", dot: NetworkLogic.signalBars(info.rssi) >= 2 ? .accent : .warn)
            .help("dBm misst die Signalstärke; je näher an 0, desto besser")
        }
        infoRow("Kanal", NetworkLogic.channelLine(info))
        infoRow("Gerät", info.localIP.map { "\(info.interfaceName) · \($0)" })
        infoRow("Router", info.router)
        infoRow("DNS", info.dns.isEmpty ? nil : info.dns.joined(separator: ", "))
          .help("DNS übersetzt Webadressen in Zahlen (IP-Adressen)")
      } else {
        Text("Keine Angaben zum Netz.").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
    }
  }

  // MARK: Geräte im Netz

  private func devicesSection(_ state: NetworkState) -> some View {
    let busyScan = scanning || state.scanning
    return VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Button { withAnimation(Theme.ease(0.32)) { devicesCollapsed.toggle() } } label: {
          HStack(spacing: 6) {
            Image(systemName: devicesCollapsed ? "chevron.right" : "chevron.down")
              .font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.tertiary).frame(width: 10)
            RuhigCap(text: "Geräte im Netz", count: state.devices.isEmpty ? nil : state.devices.count)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Geräte im Netz")
        .accessibilityValue(devicesCollapsed ? "eingeklappt" : "aufgeklappt")
        .help(devicesCollapsed ? "Geräte zeigen" : "Geräte verbergen")
        if busyScan { ProgressView().controlSize(.small).scaleEffect(0.7) }
        Button("Scannen", action: scan).buttonStyle(RuhigLinkStyle()).disabled(busyScan)
      }
      .padding(.bottom, 6)
      if busyScan {
        Text(NetworkLogic.scanRunning).font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.bottom, 4)
      }
      if !devicesCollapsed {
        if state.devices.isEmpty {
          Text("Noch nichts gefunden. „Scannen“ sucht Geräte in deinem Netz.")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
        ForEach(NetworkLogic.sorted(state.devices)) { d in deviceRow(d) }
      }
    }
  }

  private func deviceRow(_ d: NetworkDevice) -> some View {
    let open = expandedId == d.id
    let badge = NetworkLogic.badge(d, today: today)
    let meta = [d.isThisMac ? "dieser Mac" : nil, badge, NetworkLogic.deviceSubtitle(d)].compactMap { $0 }.joined(separator: " · ")
    return VStack(alignment: .leading, spacing: 8) {
      Button { toggleDevice(d) } label: {
        RuhigRow {
          RuhigDot(kind: d.online ? .accent : .off)
          Text(NetworkLogic.deviceTitle(d)).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
          Spacer(minLength: 8)
          Text(meta).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
        }
      }
      .buttonStyle(.plain)
      .accessibilityLabel(NetworkLogic.deviceTitle(d))
      .accessibilityHint(open ? "Aktionen schließen" : "Aktionen zeigen")
      if open { deviceActions(d).transition(.opacity) }
    }
  }

  private func deviceActions(_ d: NetworkDevice) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      RuhigField(placeholder: "Eigener Name", text: $nameDraft, icon: "pencil", onSubmit: { rename(d) }) {
        Button("Speichern") { rename(d) }.buttonStyle(RuhigLinkStyle())
          .disabled(nameDraft.trimmingCharacters(in: .whitespaces).isEmpty)
      }
      HStack(spacing: 6) {
        Button { runPing(d.ip) } label: { Label("Ping", systemImage: "waveform.path") }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button { runPorts(d.ip) } label: { Label("Ports prüfen", systemImage: "point.3.connected.trianglepath.dotted") }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Menu {
          if !d.known { Button("Als bekannt markieren") { markKnown(d) } }
          if offersSMB(d) { Button("Als Netzlaufwerk verbinden") { suggestShare(d) } }
          if let mac = d.mac { Button("Aufwecken (WoL)") { wake(mac) } }
        } label: {
          Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Weitere Aktionen")
        .accessibilityLabel("Weitere Aktionen")
      }
    }
  }

  // MARK: Werkzeuge

  private func toolsSection(_ state: NetworkState) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      RuhigCap(text: "Werkzeuge")
      WrapLayout(spacing: 4) {
        ForEach(NetworkTool.allCases) { t in
          ChoiceChip(text: t.title, selected: tool == t) {
            withAnimation(Theme.ease(0.32)) { tool = t }
          }
        }
      }
      switch tool {
      case .ping: pingTool
      case .ports: portsTool
      case .speed: speedTool(state.lastSpeed)
      case .dns: dnsTool
      case .publicIP: publicIPTool
      }
    }
  }

  private var pingTool: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        RuhigField(placeholder: "Host oder IP, z. B. 192.168.178.1", text: $pingHost, icon: "waveform.path",
                   onSubmit: { runPing(pingHost) }) {
          Button("Ping") { runPing(pingHost) }.buttonStyle(RuhigLinkStyle())
            .disabled(busy || NetworkLogic.host(pingHost) == nil)
        }
      }
      if busy { TypingDots() }
      if let r = pingResult {
        resultLine(NetworkLogic.pingSummary(r), detail: r.ip.map { "\(r.host) · \($0)" } ?? r.host)
      }
    }
  }

  private var portsTool: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Ports sind die Türen eines Geräts, über die Dienste laufen (z. B. 22 für SSH).")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 6) {
        RuhigField(placeholder: "Gerät im eigenen Netz, z. B. 192.168.178.40", text: $portHost, icon: "network",
                   onSubmit: { runPorts(portHost) }) {
          Button("Prüfen") { runPorts(portHost) }.buttonStyle(RuhigLinkStyle())
            .disabled(busy || NetworkLogic.host(portHost) == nil)
        }
      }
      if busy { TypingDots() }
      ForEach(Array((portResults ?? []).enumerated()), id: \.offset) { _, p in
        HStack(spacing: 6) {
          RuhigDot(kind: p.open ? .accent : .off)
          Text(NetworkLogic.portLine(p)).font(.system(size: 12)).foregroundStyle(Theme.text.opacity(0.9))
          Spacer(minLength: 0)
        }
      }
    }
  }

  private func speedTool(_ last: SpeedResult?) -> some View {
    let shown = speed ?? last
    return VStack(alignment: .leading, spacing: 8) {
      Button { runSpeed() } label: { Label(NetworkLogic.speedButton, systemImage: "speedometer") }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        .disabled(busy)
      if busy { TypingDots() }
      if let s = shown {
        HStack(alignment: .firstTextBaseline, spacing: 22) {
          bigNumber(NetworkLogic.mbit(s.downMbps), unit: "Mbit/s ↓")
          bigNumber(NetworkLogic.mbit(s.upMbps), unit: "Mbit/s ↑")
        }
        if let rpm = s.responsiveness {
          Text("Reaktion \(rpm) RPM").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
      }
    }
  }

  private var dnsTool: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("DNS übersetzt Webadressen in Zahlen (IP-Adressen).")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 6) {
        RuhigField(placeholder: "Name, z. B. apple.com", text: $dnsName, icon: "globe",
                   onSubmit: { runDNS(dnsName) }) {
          Button("Auflösen") { runDNS(dnsName) }.buttonStyle(RuhigLinkStyle())
            .disabled(busy || NetworkLogic.host(dnsName) == nil)
        }
      }
      if busy { TypingDots() }
      if let r = dns {
        ForEach(Array(NetworkLogic.dnsRows(r).enumerated()), id: \.offset) { _, row in
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(row.label).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
              .frame(width: 50, alignment: .leading)
            Text(row.values.joined(separator: ", ")).font(.system(size: 12, design: .monospaced))
              .foregroundStyle(Theme.text.opacity(0.9)).textSelection(.enabled)
          }
        }
      }
    }
  }

  private var publicIPTool: some View {
    VStack(alignment: .leading, spacing: 6) {
      Button { runPublicIP() } label: { Label(NetworkLogic.publicIPButton, systemImage: "globe") }
        .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        .disabled(busy)
      if busy { TypingDots() }
      if let ip = publicIP {
        Text(ip).font(.system(size: 17, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.text)
          .textSelection(.enabled)
      }
    }
  }

  // MARK: Bausteine

  private var refreshButton: some View {
    Button(action: refresh) {
      Image(systemName: "arrow.clockwise")
    }
    .buttonStyle(RoundIconButtonStyle(size: 28))
    .help("Netzwerk neu prüfen")
    .accessibilityLabel("Aktualisieren")
  }

  private func resultLine(_ text: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      Text(detail).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
    }
  }

  private func bigNumber(_ value: String, unit: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(value).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
        .monospacedDigit()
      Text(unit).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
    }
  }

  // MARK: Aktionen

  /// SMB (Port 445 offen) aus dem letzten Scan oder der letzten Portprüfung dieses Geräts.
  private func offersSMB(_ d: NetworkDevice) -> Bool {
    let scanned = network?.lastScan2.map { report in
      (report.ip == d.ip || report.host == d.ip) && report.ports.contains { $0.port == 445 && $0.state == "open" }
    } ?? false
    let checked = portHost == d.ip && (portResults ?? []).contains { $0.port == 445 && $0.open }
    return scanned || checked
  }

  /// Schlägt die Adresse für das Formular unter Einstellungen → Verbindungen vor.
  private func suggestShare(_ d: NetworkDevice) {
    ShareDraft.suggest(host: d.ip)
    note = "Gemerkt: Unter Einstellungen → Verbindungen → + Netzlaufwerk steht smb://\(d.ip)/ schon im Formular."
  }

  private func toggleDevice(_ d: NetworkDevice) {
    withAnimation(Theme.ease(0.32)) {
      if expandedId == d.id {
        expandedId = nil
      } else {
        expandedId = d.id
        nameDraft = d.name ?? ""
      }
    }
  }

  /// Nach jedem Aufruf: Fehler zeigen, Stand neu laden.
  private func finish(_ failure: String?) async {
    busy = false
    error = failure
    await model.refresh()
  }

  private func refresh() {
    error = nil
    note = nil
    Task {
      let r = await model.services.refreshNetworkInfo()
      await finish(r.errorMessage)
    }
  }

  private func scan() {
    scanning = true
    error = nil
    Task {
      let r = await model.services.scanNetwork()
      scanning = false
      await finish(r.errorMessage)
    }
  }

  private func rename(_ d: NetworkDevice) {
    let name = nameDraft.trimmingCharacters(in: .whitespaces)
    Task {
      let r = await model.services.updateNetworkDevice(d.id, name: name, known: nil)
      await finish(r.errorMessage)
    }
  }

  private func markKnown(_ d: NetworkDevice) {
    Task {
      let r = await model.services.updateNetworkDevice(d.id, name: nil, known: true)
      await finish(r.errorMessage)
    }
  }

  private func runPing(_ input: String) {
    guard let host = NetworkLogic.host(input) else { return }
    pingHost = host
    tool = .ping
    busy = true
    Task {
      let r = await model.services.ping(host)
      pingResult = r.value
      await finish(r.errorMessage)
    }
  }

  private func runPorts(_ input: String) {
    guard let host = NetworkLogic.host(input) else { return }
    portHost = host
    tool = .ports
    busy = true
    Task {
      let r = await model.services.checkPorts(host, ports: nil)
      portResults = r.value
      await finish(r.errorMessage)
    }
  }

  private func runSpeed() {
    busy = true
    note = nil
    Task {
      let r = await model.services.speedTest()
      if let v = r.value { speed = v }
      await finish(r.errorMessage)
    }
  }

  private func runDNS(_ input: String) {
    guard let name = NetworkLogic.host(input) else { return }
    busy = true
    Task {
      let r = await model.services.dnsLookup(name)
      dns = r.value
      await finish(r.errorMessage)
    }
  }

  private func runPublicIP() {
    busy = true
    Task {
      let r = await model.services.publicIP()
      publicIP = r.value
      await finish(r.errorMessage)
    }
  }

  private func wake(_ mac: String) {
    Task {
      let r = await model.services.wakeOnLan(mac: mac)
      if r.isOk { note = "Aufwecken gesendet." }
      await finish(r.errorMessage)
    }
  }
}
