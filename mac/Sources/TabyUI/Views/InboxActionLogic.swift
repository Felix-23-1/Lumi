// Knöpfe der Eingangs-Karte („Eingang wird Handlung“): welcher Termin angelegt wird und wie der Knopf heißt.
import Foundation
import TabyCore

enum InboxActionLogic {
  /// Der Termin, den „Anlegen“ anlegt: bei Konflikt die Ausweichzeit, sonst der Wunschtermin; nil = nichts anzulegen.
  static func event(_ p: InboxProposal) -> NewEvent? {
    guard p.kind == .event else { return nil }
    let (start, end) = p.hasConflict ? (p.altStart, p.altEnd) : (p.start, p.end)
    guard let start else { return nil }
    return NewEvent(title: p.title, start: start, end: end, notes: p.note)
  }

  /// „Anlegen“, bei Konflikt „Do 15:30 anlegen“; ohne Ausweichzeit gibt es keinen Knopf.
  static func acceptLabel(_ p: InboxProposal) -> String? {
    guard let e = event(p) else { return nil }
    return p.hasConflict ? "\(InboxActionRules.label(e.start)) anlegen" : "Anlegen"
  }
}
