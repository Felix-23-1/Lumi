// Agententeam, Stufe 4 und 5: ruhige Zeile „Team-Chat“ bei den Aufgaben, aufgeklappt mit den letzten Nachrichten, einer Zeile zum Schreiben
// und – wenn ein Call läuft – „Call läuft“ mit den letzten Zeilen und „In den Call sprechen“.
// Nachrichten und Call-Zeilen sind Text von außen: nur anzeigen, nie ausführen, nie dem Modell geben. Gesendet wird nur nach „Senden“ des Nutzers.
import SwiftUI
import TabyCore

enum TeamChatLogic {
  static let title = "Team-Chat"
  static let callRunning = "Call läuft"
  static let chatPlaceholder = "Nachricht ans Team"
  static let callPlaceholder = "In den Call sprechen"
  static let emptyChat = "Noch keine Nachrichten."
  static let callNote = "Nur Text: Lumi hört nicht mit und nimmt kein Audio auf."
  static let lockedNote = "Alles ist angehalten. Senden ist gesperrt."
  static let send = "Senden"
  static let rowHeight: CGFloat = 26
  static let openHeight: CGFloat = 330
  static let shownChat = 8
  static let shownCall = 5

  /// Die Verbindung ist aktiv: eine Adresse ist eingetragen.
  static func visible(_ state: AppState?) -> Bool {
    !(state?.settings.connections.agentTeamURL.trimmingCharacters(in: .whitespaces).isEmpty ?? true)
  }

  static func callActive(_ state: AppState?) -> Bool { state?.teamCall?.running == true }

  static func header(_ state: AppState?) -> String { callActive(state) ? "\(title) · \(callRunning)" : title }

  static func chat(_ state: AppState?) -> [TeamChatMessage] { Array((state?.teamChat ?? []).suffix(shownChat)) }

  static func callLines(_ state: AppState?) -> [TeamChatMessage] { Array((state?.teamCall?.lines ?? []).suffix(shownCall)) }

  /// Uhrzeit aus einer ISO-Zeit („2026-10-11T09:05“ → „09:05“); anderes wird gekürzt übernommen.
  static func clock(_ time: String) -> String {
    let t = time.trimmingCharacters(in: .whitespaces)
    if let i = t.firstIndex(where: { $0 == "T" || $0 == " " }) {
      let rest = t[t.index(after: i)...]
      if rest.count >= 5, rest.dropFirst(2).first == ":" { return String(rest.prefix(5)) }
    }
    return String(t.prefix(16))
  }

  /// Zeichenzähler, erst kurz vor der Grenze sichtbar.
  static func counter(_ text: String, max: Int) -> String? {
    text.count * 10 >= max * 8 ? "\(text.count) / \(max)" : nil
  }

  static func canSend(_ text: String, max: Int, locked: Bool) -> Bool {
    !locked && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= max
  }
}

struct TeamChatRow: View {
  @Binding var open: Bool
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  @State private var chatText = ""
  @State private var callText = ""
  @State private var note: String?
  @State private var sending = false

  private var locked: Bool { !snapshot && model.services.isEmergencyStopped }

  var body: some View {
    if TeamChatLogic.visible(model.state) {
      VStack(alignment: .leading, spacing: 8) {
        Button {
          open.toggle()
          // Beim Aufklappen frisch holen (nur Lesen).
          if open, !snapshot { Task { _ = await model.services.teamChatRefresh(); _ = await model.services.teamCallRefresh(); await model.refresh() } }
        } label: {
          HStack(spacing: 6) {
            RuhigMeta(text: TeamChatLogic.header(model.state), dot: TeamChatLogic.callActive(model.state) ? .accent : nil, tone: Theme.secondary)
            Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.tertiary)
            Spacer(minLength: 0)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TeamChatLogic.header(model.state))
        if open {
          CappedScroll(maxHeight: TeamChatLogic.openHeight) {
            VStack(alignment: .leading, spacing: 12) {
              if TeamChatLogic.callActive(model.state) { call }
              chatBlock
              if locked { Text(TeamChatLogic.lockedNote).font(.system(size: 11)).foregroundStyle(Theme.tertiary) }
              if let note { Text(note).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
            }
          }
        }
      }
    }
  }

  // MARK: Call

  private var call: some View {
    let lines = TeamChatLogic.callLines(model.state)
    let title = model.state?.teamCall?.title ?? ""
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Text(title.isEmpty ? TeamChatLogic.callRunning : "\(TeamChatLogic.callRunning) · \(title)")
          .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
        Text("· " + TaskTeamLogic.foreignNote).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
      }
      ForEach(lines) { line($0) }
      input(placeholder: TeamChatLogic.callPlaceholder, text: $callText, max: TeamChatLimits.maxCall, icon: "waveform") { sendCall() }
      Text(TeamChatLogic.callNote).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
    }
  }

  // MARK: Chat

  private var chatBlock: some View {
    let list = TeamChatLogic.chat(model.state)
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Text(TeamChatLogic.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
        Text("· " + TaskTeamLogic.foreignNote).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
      }
      if list.isEmpty {
        Text(TeamChatLogic.emptyChat).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      } else {
        ForEach(list) { line($0) }
      }
      input(placeholder: TeamChatLogic.chatPlaceholder, text: $chatText, max: TeamChatLimits.maxChat, icon: "bubble.left") { sendChat() }
    }
  }

  /// Eine Zeile Fremdtext: Absender und Uhrzeit klein, Text daneben nur als Text.
  private func line(_ m: TeamChatMessage) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      let who = [m.from, TeamChatLogic.clock(m.time)].filter { !$0.isEmpty }.joined(separator: " · ")
      if !who.isEmpty { Text(who).font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1) }
      Text(m.text).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .lineLimit(8).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
    .padding(.leading, 10)
    .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 2) }
  }

  private func input(placeholder: String, text: Binding<String>, max: Int, icon: String, action: @escaping () -> Void) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      RuhigField(placeholder: placeholder, text: text, icon: icon, showsReturn: false, onSubmit: action) {
        Button(sending ? "Einen Moment …" : TeamChatLogic.send, action: action)
          .buttonStyle(RuhigButtonStyle(primary: true))
          .disabled(!TeamChatLogic.canSend(text.wrappedValue, max: max, locked: locked) || sending)
      }
      if let c = TeamChatLogic.counter(text.wrappedValue, max: max) {
        Text(c).font(.system(size: 11)).foregroundStyle(text.wrappedValue.count > max ? Theme.red : Theme.tertiary)
      }
    }
  }

  // MARK: Senden (nur nach „Senden“ oder ⏎ des Nutzers)

  private func sendChat() {
    guard !snapshot, !sending, TeamChatLogic.canSend(chatText, max: TeamChatLimits.maxChat, locked: locked) else { return }
    sending = true; note = nil
    Task {
      switch await model.services.teamChatSend(text: chatText) {
      case .ok: chatText = ""
      case .failure(_, let e): note = e
      }
      sending = false
      await model.refresh()
    }
  }

  private func sendCall() {
    guard !snapshot, !sending, TeamChatLogic.canSend(callText, max: TeamChatLimits.maxCall, locked: locked) else { return }
    sending = true; note = nil
    Task {
      switch await model.services.teamCallSpeak(text: callText) {
      case .ok: callText = ""
      case .failure(_, let e): note = e
      }
      sending = false
      await model.refresh()
    }
  }
}
