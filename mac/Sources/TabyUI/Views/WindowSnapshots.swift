// Snapshots für das eigene Fenster von Chat und Agenten (1100 × 720). Gleiche Beispiele wie in AgentChatChecks.
import SwiftUI
import TabyCore

enum WindowSnapshots {
  @MainActor static var all: [SnapshotSpec] {
    let size = CGSize(width: 1100, height: 720)
    return [
      SnapshotSpec("window-chat", size: size) {
        let fake = FakeServices()
        fake.current.messages = [
          ChatMessage(role: .user, content: "Was steht heute an?"),
          ChatMessage(role: .assistant, content: "Heute stehen drei Dinge an: um 9 Uhr das Teamgespräch, um 13 Uhr der Zahnarzt und bis Abend das Angebot für Herrn Brandt."),
          ChatMessage(role: .user, content: "Verschieb das Angebot auf morgen 10 Uhr."),
          ChatMessage(role: .assistant, content: "Erledigt. Das Angebot steht jetzt morgen um 10 Uhr. Soll ich dir vorher eine Erinnerung setzen?"),
        ]
        let model = AppModel(services: fake)
        return AnyView(DetachedChatView(state: fake.current, controller: ChatController())
          .environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
      },
      SnapshotSpec("window-agents", size: size) {
        let fake = FakeServices()
        let model = AppModel(services: fake)
        let runs = [AgentChatPreview.earlier, AgentChatPreview.run(running: false)]
        return AnyView(DetachedAgentsView(runs: runs, chat: AgentChatState())
          .environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
      },
    ]
  }
}
