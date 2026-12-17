// Chat im eigenen Fenster (ToolWindow): links eine Leiste mit „Neuer Chat“, in der Mitte der
// Verlauf über die volle Höhe mit Lesebreite 720, unten die Eingabe. Blasen, Beispiele und
// Eingabe kommen unverändert aus ChatView; nur die Höhe wächst mit dem Fenster.
import SwiftUI
import TabyCore

public struct DetachedChatView: View {
  let state: AppState
  @EnvironmentObject private var model: AppModel
  @ObservedObject private var chat: ChatController

  public init(state: AppState) {
    self.init(state: state, controller: nil)
  }

  /// Nur für Snapshots: eigener Controller statt des geteilten Chats der App.
  init(state: AppState, controller: ChatController?) {
    self.state = state
    _chat = ObservedObject(wrappedValue: controller ?? ChatController.shared)
  }

  public var body: some View {
    HStack(spacing: 0) {
      sidebar
        .frame(width: 170)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.surface1)
      Rectangle().fill(Theme.hairline).frame(width: 1)
      VStack(spacing: 0) {
        StopBar(center: model.stop, chats: state.chatThreads)
        ChatView(state: state, controller: chat)
      }
        .frame(maxWidth: 720, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(16)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .environment(\.tabyDetached, true)
    .environment(\.tabyFillHeight, true)
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 8) {
      // Wie „Neuer Chat“ im Reiter: der Chat entsteht mit der ersten Nachricht, der vorige bleibt im Verlauf.
      Button {
        Task { await ChatThreadActions.newChat(model: model, chat: chat) }
      } label: {
        Label("Neuer Chat", systemImage: "plus")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      .help("Neuer Chat")
      Spacer(minLength: 0)
    }
    .padding(12)
  }
}
