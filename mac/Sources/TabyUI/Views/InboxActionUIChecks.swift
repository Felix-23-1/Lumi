// Eingangs-Karte („Eingang wird Handlung“): Knopfbeschriftung und Termin-Wahl, dazu Bilder der Karte
// (Termin frei, Termin mit Konflikt) in Pfirsich und Ruhig.
import Foundation
import TabyCore

enum InboxActionUIChecks {
  static let free = InboxProposal(kind: .event, itemId: "m1", channel: "Mail", title: "Termin mit Lena Weber",
                                  start: "2026-10-15T14:00", end: "2026-10-15T15:00", note: "Mail von Lena Weber")
  static var conflict: InboxProposal {
    var p = free
    p.conflictWith = "Zahnarzt"; p.altStart = "2026-10-15T15:30"; p.altEnd = "2026-10-15T16:30"
    return p
  }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Eingangs-Karte: „Anlegen“ legt den Wunschtermin, bei Konflikt die Ausweichzeit an; ohne Ausweichzeit kein Knopf") {
      try expectEqual(InboxActionLogic.acceptLabel(free), "Anlegen")
      try expectEqual(InboxActionLogic.event(free)?.start, "2026-10-15T14:00")
      try expectEqual(InboxActionLogic.acceptLabel(conflict), "Do 15:30 anlegen")
      try expectEqual(InboxActionLogic.event(conflict)?.start, "2026-10-15T15:30")
      var none = conflict; none.altStart = nil; none.altEnd = nil
      try expect(InboxActionLogic.acceptLabel(none) == nil, "Knopf ohne Ausweichzeit")
      try expect(InboxActionLogic.acceptLabel(InboxActionRules.followUp(InboxItem(id: "c", kind: .waiting, channel: "Slack",
                                              title: "Anna", from: "Du", at: "x"))) == nil, "Nachfassen legt nichts an")
    },
  ] }

  @MainActor static var snapshots: [SnapshotSpec] {
    var out: [SnapshotSpec] = []
    for p in [ThemePalette.pfirsich, .ruhig] {
      for (name, proposal) in [("frei", free), ("konflikt", conflict)] {
        out.append(ShellSnapshots.island("flash-inbox-\(name)-\(p.id)", height: 200) { s, fake in
          s.previewState?.settings.theme = p.id
          s.previewState?.settings.insetCard = p.insetDefault
          fake.emit(.flash(InboxActionRules.note(proposal)))
        })
      }
    }
    return out
  }
}
