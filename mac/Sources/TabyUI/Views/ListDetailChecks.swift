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
      CheckCase("Notiz-Editor live: sehr langer Text schiebt die Aktionsleiste nicht aus der Insel") {
        let fake = FakeServices()
        fake.current.notes[0].content = (1...200).map { "Zeile \($0): ein längerer Satz, damit die Notiz die Höhe der Insel sprengt." }.joined(separator: "\n")
        for width in [CGFloat(470), 680] {
        let root = NotesView(notes: fake.current.notes, expanded: fake.current.notes[0].id, tasks: fake.current.tasks, startEditing: true)
          .tabyPage().environmentObject(AppModel(services: fake)).tabyNow(MailChecks.now)
          .environment(\.tabyPageWidth, width).tabyContentCap(420)
        let host = NSHostingView(rootView: root)
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 420), styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: width, height: 420)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 300_000_000)
        host.layoutSubtreeIfNeeded()
        func find(_ v: NSView) -> NSScrollView? {
          if let sv = v as? NSScrollView, sv.documentView is NoteMarkdownTextView { return sv }
          for c in v.subviews { if let r = find(c) { return r } }
          return nil
        }
        guard let sv = find(host) else { try expect(false, "kein Editor gefunden"); return }
        let f = host.convert(sv.bounds, from: sv)
        try expect(f.height < 420, "Editor wächst über die Insel hinaus: \(f.height)")
        }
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
      SnapshotSpec("view-notes-wide-editing-long", size: size) {
        let fake = FakeServices()
        let long = (1...60).map { "Zeile \($0): ein längerer Satz, damit die Notiz die Höhe der Insel sprengt." }.joined(separator: "\n")
        fake.current.notes[0].content = long
        return wide(NotesView(notes: fake.current.notes, expanded: fake.current.notes[0].id, tasks: fake.current.tasks, startEditing: true),
                    AppModel(services: fake))
      },
      SnapshotSpec("view-notes-wide-composing", size: size) {
        let fake = FakeServices()
        return wide(NotesView(notes: fake.current.notes, composing: true, tasks: fake.current.tasks), AppModel(services: fake))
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
