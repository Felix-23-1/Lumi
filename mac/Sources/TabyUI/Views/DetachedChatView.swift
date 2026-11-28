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
        .background(Color.white.opacity(0.02))
      Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1)
      ChatView(state: state, controller: chat)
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
      // Dasselbe Leeren wie „Verlauf leeren“ im Reiter (dort ohne Rückfrage).
      Button {
        Task { await chat.clear(model) }
      } label: {
        Label("Neuer Chat", systemImage: "plus")
          .font(.system(size: 12, weight: .medium))
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      .disabled(chat.thinking)
      .help("Verlauf leeren und neu beginnen")
      Spacer(minLength: 0)
    }
    .padding(12)
  }
}
