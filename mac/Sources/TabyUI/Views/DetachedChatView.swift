// Chat im eigenen Fenster (ToolWindow): eine Leiste (Verlauf), Kopf, Lesespalte bis 720 pt und das Dock.
// Das Gerüst steht in ChatWindowViews.swift; die Höhe wächst mit dem Fenster.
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
    // Eine Leiste, Kopf, Lesespalte und Dock baut ChatView selbst (Plan X); hier nur der Notaus-Streifen darüber.
    VStack(spacing: 0) {
      StopBar(center: model.stop, chats: state.chatThreads).padding(.horizontal, 28)
      ChatView(state: state, controller: chat)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .environment(\.tabyDetached, true)
    .environment(\.tabyFillHeight, true)
  }
}
