// Abschnitt „Eingang“ im Reiter „Nachrichten“: Mails und Chats, die auf eine Antwort warten.
// „Antworten“ öffnet nur einen Entwurf (Mail) bzw. den Chat mit leerem Feld; Lumi sendet nie selbst.
// „Erledigt“ blendet den Punkt aus, bis eine neuere Nachricht kommt.
import SwiftUI
import TabyCore

struct InboxSection: View {
  let items: [InboxItem]
  let today: String
  /// Öffnet den Chat (Kennung = Unterhaltung) mit dem Verlauf.
  let onOpenChat: (String) -> Void
  @EnvironmentObject private var model: AppModel
  @State private var failure: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("EINGANG")
        .font(.system(size: 11, weight: .semibold)).tracking(0.5)
        .foregroundStyle(Theme.tertiary)
        .padding(.horizontal, 12).padding(.bottom, 4)
      if let failure { Banner(symbol: "exclamationmark.triangle.fill", text: failure, tint: Theme.red) }
      ForEach(items) { row($0) }
    }
  }

  private func row(_ item: InboxItem) -> some View {
    let needs = item.kind == .needsReply
    return VStack(alignment: .leading, spacing: 1) {
      HStack(alignment: .firstTextBaseline, spacing: 7) {
        if needs { Circle().fill(Theme.blue).frame(width: 6, height: 6) }
        Text(item.title).font(.system(size: 13, weight: needs ? .semibold : .regular))
          .foregroundStyle(Theme.text).lineLimit(1)
      }
      Text("\(needs ? "Antwort nötig" : "wartet") · \(item.from) · \(item.channel) · \(MessagesLogic.timeLabel(item.at, today: today))")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
      HStack(spacing: 2) {
        Button("Antwort entwerfen") { reply(item) }
          .buttonStyle(DetailButtonStyle(kind: .link))
        Button("Erledigt") { done(item) }
          .buttonStyle(DetailButtonStyle(kind: .link))
          .foregroundStyle(Theme.tertiary)
      }
      .padding(.leading, -10)
    }
    .padding(.horizontal, 12).padding(.vertical, 6)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func reply(_ item: InboxItem) {
    Task {
      let r = await model.services.draftReply(item.id)
      guard r.isOk else { failure = r.errorMessage; return }
      failure = nil
      if item.channel != "Mail" { onOpenChat(item.id) }
    }
  }

  private func done(_ item: InboxItem) {
    Task {
      await model.services.markInboxDone(item.id)
      await model.refresh()
    }
  }
}
