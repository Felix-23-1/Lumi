// Prüfungen und Snapshots für Liste + Detail (Notizen, Mail, Nachrichten) im ruhigen Design.
import SwiftUI
import TabyCore

enum ListDetailChecks {
  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Liste+Detail: breit zeigt ohne Wahl die erste Zeile, schmal nur die Liste") {
        try expectEqual(ListDetailLayout.effective(selected: nil, ids: ["a", "b"], narrow: false), "a")
        try expectEqual(ListDetailLayout.effective(selected: nil, ids: ["a", "b"], narrow: true), nil)
        try expectEqual(ListDetailLayout.effective(selected: "b", ids: ["a", "b"], narrow: true), "b")
        // Filter blendet die gewählte Zeile aus: breit rückt die erste nach.
        try expectEqual(ListDetailLayout.effective(selected: "z", ids: ["a", "b"], narrow: false), "a")
      },
      CheckCase("Liste+Detail: 280 pt Liste, 32 Abstand; 470 ist schmal, 680 breit") {
        try expectEqual(ListDetailLayout.listWidth, 280)
        try expectEqual(ListDetailLayout.gap, 32)
        try expect(ListDetailLayout.isNarrow(TabLayout.contentWidth), "470 muss schmal sein (geteilte Ansicht)")
        try expect(!ListDetailLayout.isNarrow(680), "680 muss breit sein")
      },
    ]
  }

  /// Breite Ansichten (680 pt) wie die offene Insel; die schmalen stehen in den bestehenden Snapshots (470).
  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: 680, height: 420)
    func wide<V: View>(_ v: V, _ model: AppModel) -> AnyView {
      AnyView(v.tabyPage().environmentObject(model).tabyNow(MailChecks.now).environment(\.tabySnapshot, true)
        .environment(\.tabyPageWidth, 680).tabyContentCap(420))
    }
    return [
      SnapshotSpec("view-mail-wide", size: size) {
        let fake = FakeServices()
        return wide(MailView(mail: fake.sampleMail(), preview: MailPreview(expandedId: "m1", body: MailChecks.sampleBody)),
                    AppModel(services: fake))
      },
      SnapshotSpec("view-notes-wide", size: size) {
        let fake = FakeServices()
        return wide(NotesView(notes: fake.current.notes, tasks: fake.current.tasks), AppModel(services: fake))
      },
      SnapshotSpec("view-notes-wide-editing", size: size) {
        let fake = FakeServices()
        let id = fake.current.notes.first?.id
        return wide(NotesView(notes: fake.current.notes, expanded: id, tasks: fake.current.tasks, startEditing: true),
                    AppModel(services: fake))
      },
      SnapshotSpec("view-messages-wide", size: size) {
        let fake = FakeServices(sample: false)
        fake.current.messengerAccounts = [MessengerAccount(id: "acc-im", service: .imessage, user: "Felix")]
        fake.current.messengerConversations = ViewSnapshots.messagePreview.conversations
        let id = "acc-im|g1"
        return wide(MessagesView(state: fake.current, openConversation: id,
                                 seed: [id: ViewSnapshots.messagePreview.thread]), AppModel(services: fake))
      },
    ]
  }
}
