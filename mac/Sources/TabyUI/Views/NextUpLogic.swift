// „Als Nächstes“: der ständige Anker aus „Was jetzt?“. Nur lesen, nie starten; das Starten
// läuft über den vorhandenen Fokus-Weg. Reine Logik, die Uhr kommt von außen.
import Foundation
import TabyCore

enum NextUpLogic {
  static let titlePrefix = "Als Nächstes: "

  /// Nächster Vorschlag; keiner, solange ein Fokus läuft oder nichts offen ist.
  static func pick(_ s: AppState, now: String) -> WhatNowPick? {
    guard s.focus == nil else { return nil }
    return WhatNowLogic.pick(tasks: s.tasks, now: now, priority: s.taskPriority,
                             defaultMinutes: s.settings.planBlockMinutes)
  }

  /// Karte der Insel: Titel „Als Nächstes: …“, Grund als Text, Aufgabe hängt an `taskId`.
  static func note(_ p: WhatNowPick) -> TabyNotification {
    TabyNotification(title: titlePrefix + p.task.title, body: p.reason, taskId: p.task.id)
  }

  static func isNextUp(_ n: TabyNotification?) -> Bool { n?.title.hasPrefix(titlePrefix) == true }
}
