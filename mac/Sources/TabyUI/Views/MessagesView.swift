// Reiter "Nachrichten": Unterhaltungsliste mit ungelesen-Zählern; Klick öffnet den Verlauf
// mit Eingabe unten. Alles läuft über model.services – Zugangsdaten bleiben im Dienst.
import SwiftUI
import TabyCore

enum MessagesLogic {
  /// "HH:mm" für heute, sonst "dd.MM." (lokale zonenlose Zeit).
  static func timeLabel(_ at: String, today: String) -> String {
    let day = LocalTime.datePart(at)
    if day == today, let t = GermanDate.time(at) { return t }
    let parts = day.split(separator: "-")
    guard parts.count == 3 else { return at }
    return "\(parts[2]).\(parts[1])."
  }

  static func unreadTotal(_ conversations: [MessengerConversation]) -> Int {
    conversations.reduce(0) { $0 + ($1.muted ? 0 : max(0, $1.unread)) }
  }
}

struct MessagesView: View {
  let state: AppState
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @Environment(\.tabyPageWidth) private var pageWidth
  /// Ausdrücklich gewählte Unterhaltung (nur dann gilt sie als gelesen); breit zeigt sonst die erste.
  @State private var selected: String?
  /// Nur Snapshots/Prüfungen: Unterhaltung direkt öffnen und Verlauf vorgeben (`.task` läuft im Renderer nicht).
  private let seed: [String: [MessengerMessage]]

  init(state: AppState, openConversation: String? = nil, seed: [String: [MessengerMessage]] = [:]) {
    self.state = state
    self.seed = seed
    _selected = State(initialValue: openConversation)
  }

  private var today: String { NowResolver.today(nowEnv) }
  private var narrow: Bool { ListDetailLayout.isNarrow(pageWidth) }

  var body: some View {
    let conversations = state.messengerConversations
    let sel = ListDetailLayout.effective(selected: selected, ids: conversations.map(\.id), narrow: narrow)
    ListDetail(selection: sel, backTitle: "Nachrichten", onBack: { withAnimation(Theme.spring) { selected = nil } },
               list: { listColumn(conversations, sel) }, detail: { detailColumn(conversations, sel) })
  }

  private func listColumn(_ conversations: [MessengerConversation], _ sel: String?) -> some View {
    ListScroll {
      VStack(alignment: .leading, spacing: 2) {
        let inbox = state.inbox.filter { $0.channel != "Mail" }
        if !inbox.isEmpty {
          InboxSection(items: inbox, today: today) { selected = $0 }.padding(.bottom, 14)
        }
        if conversations.contains(where: { $0.unread > 0 }) {
          Button("Alle als gelesen") {
            Task {
              for c in conversations where c.unread > 0 { await model.services.markMessengerRead(c.id) }
              await model.refresh()
            }
          }
          .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.secondary)
          .padding(.horizontal, 12).padding(.bottom, 6)
        }
        if conversations.isEmpty {
          Text("Keine Unterhaltungen. Verbinde einen Messenger unter Einstellungen → Verbindungen.")
            .font(.system(size: 13)).foregroundStyle(Theme.secondary).padding(.horizontal, 12)
        }
        ForEach(conversations) { conv in
          let service = service(of: conv)
          let time = conv.lastAt.map { MessagesLogic.timeLabel($0, today: today) } ?? ""
          ListRow(title: conv.title,
                  time: conv.muted ? "stumm · \(time)" : conv.unread > 1 ? "\(conv.unread) · \(time)" : time,
                  preview: [service.map(TaskFromMessage.serviceName), conv.lastText].compactMap { $0 }
                    .filter { !$0.isEmpty }.joined(separator: " · "),
                  unread: conv.unread > 0, selected: sel == conv.id,
                  accessibilityValue: conv.unread > 0 ? "\(conv.unread) ungelesen" : "gelesen") {
            withAnimation(Theme.spring) { selected = conv.id }
          }
          .contextMenu {
            Button(conv.muted ? "Stummschaltung aufheben" : "Stumm schalten") {
              Task {
                await model.services.setMessengerMuted(conv.id, muted: !conv.muted)
                await model.refresh()
              }
            }
          }
        }
      }
    }
  }

  @ViewBuilder private func detailColumn(_ conversations: [MessengerConversation], _ sel: String?) -> some View {
    if let id = sel, let conv = conversations.first(where: { $0.id == id }) {
      ThreadView(conversation: conv, today: today, seed: self.seed[id] ?? [],
                 serviceName: service(of: conv).map(TaskFromMessage.serviceName), markRead: selected == id)
        .id(conv.id)
        .detailRise(key: conv.id)
    } else {
      Color.clear
    }
  }

  private func service(of conv: MessengerConversation) -> MessengerService? {
    state.messengerAccounts.first { $0.id == conv.accountId }?.service
  }
}

private struct ThreadView: View {
  let conversation: MessengerConversation
  let today: String
  let serviceName: String?
  /// Erst gelesen markieren, wenn die Unterhaltung ausdrücklich gewählt wurde (nicht bei der Vorauswahl).
  let markRead: Bool
  @EnvironmentObject private var model: AppModel
  /// Dienst des Kontos dieser Unterhaltung („Element“, „Slack“ …) für Titel und Notizen der Aufgabe.
  private var serviceLabel: String? {
    model.state?.messengerAccounts.first { $0.id == conversation.accountId }
      .map { TaskFromMessage.serviceName($0.service) }
  }
  @State private var messages: [MessengerMessage]
  @State private var input = ""
  @State private var sending = false
  @State private var failure: String?
  /// Auswahl-Modus: Nachrichten markieren und daraus eine Aufgabe machen.
  @State private var selecting = false
  @State private var picked: Set<String> = []
  /// Markierte Nachrichten, für die die Karte „Daraus Aufgabe“ offen ist.
  @State private var taskMessages: [MessengerMessage]?
  @State private var note: String?
  /// Nachricht, auf die die nächste Antwort geht (bei Element bleibt sie im Thread).
  @State private var replyTarget: MessengerMessage?
  /// Nachricht unter dem Mauszeiger; der Antwort-Knopf erscheint nur dort.
  @State private var hoverId: String?
  @Environment(\.tabySnapshot) private var snapshot
  @Environment(\.tabyNow) private var nowEnv

  init(conversation: MessengerConversation, today: String, seed: [MessengerMessage], serviceName: String?,
       markRead: Bool) {
    self.conversation = conversation
    self.today = today
    self.serviceName = serviceName
    self.markRead = markRead
    _messages = State(initialValue: seed)
  }

  private var canSend: Bool { !sending && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  private var now: String { NowResolver.now(nowEnv) }
  private var categories: [TaskCategoryDef] {
    model.state?.settings.taskCategories ?? TaskCategoryDef.builtIn
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      DetailHeading(title: conversation.title,
                    meta: [serviceName, conversation.isDirect ? nil : "Gruppe"].compactMap { $0 }.joined(separator: " · "))
      // ScrollViewReader bleibt im Renderer leer; Snapshots zeigen daher den Verlauf ohne Reader.
      if snapshot {
        history(nil)
      } else {
        ScrollViewReader { proxy in history(proxy) }
      }
      if let failure {
        Banner(symbol: "exclamationmark.triangle.fill", text: failure, tint: Theme.red)
      }
      if let note {
        Banner(symbol: "checkmark.circle.fill", text: note, tint: Theme.green)
      }
      if let picks = taskMessages {
        TaskFromMessageCard(title: TaskFromMessage.chat(picks, in: conversation, service: serviceLabel).title,
                            notes: TaskFromMessage.chat(picks, in: conversation, service: serviceLabel).notes,
                            categories: categories, seed: TaskCardSeed(), now: now,
                            onCreated: { title in
                              withAnimation(Theme.spring) { taskMessages = nil; selecting = false; picked = [] }
                              note = "Aufgabe angelegt: \(title)"
                            },
                            onCancel: { withAnimation(Theme.spring) { taskMessages = nil } })
      } else if selecting {
        HStack(spacing: 8) {
          Button { openTaskCard(messages.filter { picked.contains($0.id) }) } label: { Text("Als Aufgabe merken") }
            .buttonStyle(DetailButtonStyle(kind: .primary))
            .disabled(picked.isEmpty)
          Button("Abbrechen") { withAnimation(Theme.spring) { selecting = false; picked = [] } }
            .buttonStyle(DetailButtonStyle(kind: .link))
          Text(picked.isEmpty ? "Nachrichten antippen zum Markieren" : "\(picked.count) markiert")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
      } else {
        composer
      }
    }
    .task(id: conversation.lastAt) { await load() }
  }

  private func history(_ proxy: ScrollViewProxy?) -> some View {
    ListScroll {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(messages) { bubble($0).id($0.id) }
      }
      .padding(.vertical, 2)
      .onChange(of: messages.last?.id) { _, id in
        if let id, let proxy { proxy.scrollTo(id, anchor: .bottom) }
      }
    }
  }

  private var nowDate: Date { LocalTime.parse(NowResolver.now(nowEnv)) ?? Date() }

  /// Öffnet die Karte für die markierten Nachrichten; angelegt wird erst nach „Anlegen“.
  private func openTaskCard(_ ms: [MessengerMessage]) {
    failure = nil
    withAnimation(Theme.spring) { taskMessages = ms }
  }

  private func bubble(_ m: MessengerMessage) -> some View {
    VStack(alignment: m.mine ? .trailing : .leading, spacing: 2) {
      if !m.mine && !conversation.isDirect {
        Text(m.sender)
          .font(.system(size: 10))
          .foregroundStyle(Theme.tertiary)
          .padding(.leading, 4)
      }
      HStack(alignment: .top, spacing: 6) {
        if selecting {
          Image(systemName: picked.contains(m.id) ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 14))
            .foregroundStyle(picked.contains(m.id) ? Theme.blue : Theme.tertiary)
            .padding(.top, 7)
        }
        Text(m.text)
          .font(.system(size: 13))
          .foregroundStyle(Theme.text)
          .lineSpacing(2)
          .textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, m.mine ? 14 : 0)
          .padding(.vertical, m.mine ? 8 : 2)
          .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .fill(m.mine ? Theme.surface2 : .clear)
          )
          .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .strokeBorder(Theme.blue, lineWidth: selecting && picked.contains(m.id) ? 1.5 : 0)
          )
      }
      .contentShape(Rectangle())
      .onTapGesture {
        guard selecting else {
          if !m.mine { withAnimation(Theme.pop) { replyTarget = replyTarget?.id == m.id ? nil : m } }
          return
        }
        if picked.contains(m.id) { picked.remove(m.id) } else { picked.insert(m.id) }
      }
      .accessibilityAddTraits(selecting && picked.contains(m.id) ? .isSelected : [])
      HStack(spacing: 8) {
        Text((m.threadRoot == nil ? "" : "Thread · ") + MessagesLogic.timeLabel(m.at, today: today))
          .font(.system(size: 10))
          .foregroundStyle(Theme.tertiary)
        if !m.mine && !selecting && (hoverId == m.id || replyTarget?.id == m.id) {
          Button { withAnimation(Theme.pop) { replyTarget = replyTarget?.id == m.id ? nil : m } } label: {
            Label(replyTarget?.id == m.id ? "Antwort gewählt" : "Auf diese Nachricht antworten",
                  systemImage: "arrowshape.turn.up.left")
              .font(.system(size: 10, weight: .medium))
          }
          .buttonStyle(.plain)
          .foregroundStyle(replyTarget?.id == m.id ? Theme.blue : Theme.secondary)
        }
      }
      .padding(.horizontal, 4)
      if let detected = EventDetector.detect(m.text, now: nowDate) {
        EventSuggestion(detected: detected, today: today)
      }
    }
    .frame(maxWidth: .infinity, alignment: m.mine ? .trailing : .leading)
    .padding(.leading, m.mine ? 40 : 0)
    .padding(.trailing, m.mine ? 0 : 40)
    .onHover { inside in
      if inside { hoverId = m.id } else if hoverId == m.id { hoverId = nil }
    }
  }

  private var composer: some View {
    VStack(alignment: .leading, spacing: 4) {
      if let r = replyTarget {
        HStack(spacing: 6) {
          Image(systemName: "arrowshape.turn.up.left").font(.system(size: 10))
          Text("Im Thread antworten auf \(r.sender): \(r.text)")
            .font(.system(size: 11)).lineLimit(1)
          Spacer(minLength: 4)
          Button { withAnimation(Theme.pop) { replyTarget = nil } } label: { Image(systemName: "xmark") }
            .buttonStyle(RoundIconButtonStyle(size: 18))
            .accessibilityLabel("Antwort abbrechen")
        }
        .foregroundStyle(Theme.secondary)
        .padding(.horizontal, 6)
      }
      composerField
    }
  }

  private var composerField: some View {
    VStack(alignment: .leading, spacing: 8) {
      QuietField(symbol: "bubble.left", placeholder: "Nachricht…", text: $input, onSubmit: send) {
        QuietIconButton(symbol: "paperplane", label: "Senden") { send() }.disabled(!canSend)
      }
      HStack(spacing: 8) {
        Button { withAnimation(Theme.spring) { selecting = true; picked = [] } } label: { Text("Als Aufgabe merken") }
          .buttonStyle(DetailButtonStyle(kind: .secondary))
          .help("Nachrichten markieren und daraus eine Aufgabe machen")
      }
    }
  }

  private func load() async {
    let r = await model.services.messengerMessages(conversation.id, limit: 50)
    guard let v = r.value else { failure = r.errorMessage; return }
    messages = v
    failure = nil
    // Erst als gelesen markieren, wenn der Verlauf wirklich sichtbar und ausdrücklich gewählt ist.
    guard markRead else { return }
    await model.services.markMessengerRead(conversation.id)
    await model.refresh()
  }

  private func send() {
    guard canSend else { return }
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    sending = true
    Task {
      let r = await model.services.sendMessengerMessage(conversation.id, text: text, replyTo: replyTarget?.id)
      sending = false
      if r.isOk {
        input = ""
        replyTarget = nil
        failure = nil
        await load()
      } else {
        failure = r.errorMessage
      }
    }
  }
}
