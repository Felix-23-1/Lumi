// Zwei Orte, ein Kern: die Verbindungen erscheinen in Einstellungen und in „Erweiterungen“ des Chats (Plan V, Risiko R8).
// Jeder Ort hält seinen Entwurf und den Stand `base`, auf dem er aufbaut. Gespeichert wird nur, was dieser Ort selbst
// gegenüber `base` geändert hat; ein Stand von außen verdrängt eine offene eigene Änderung nie und wird nie zurückgedreht.
import Foundation
import TabyCore

enum SettingsDraftSync {
  /// Neuer Stand von außen: ohne offene Änderung wird er übernommen (riskante Felder bleiben im Entwurf), sonst bleibt alles stehen.
  static func external(form: TabySettings, base: TabySettings, new: TabySettings, pending: Bool) -> (form: TabySettings, base: TabySettings) {
    pending ? (form, base) : (SettingsLogic.withRiskyFields(from: form, into: new), new)
  }

  /// Was dieser Ort speichert: sein Unterschied zu `base`, nicht zu dem, was andere inzwischen gespeichert haben.
  static func patch(base: TabySettings, target: TabySettings) -> SettingsPatch {
    SettingsLogic.patch(from: base, to: target)
  }

  /// Nach dem Speichern baut der Entwurf auf dem Stand auf, den der Kern zurückgibt.
  static func saved(base: TabySettings, updated: TabySettings, patch: SettingsPatch) -> TabySettings { updated }
}
