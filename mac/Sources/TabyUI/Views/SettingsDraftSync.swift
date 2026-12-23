// Zwei Orte, ein Kern: die Verbindungen erscheinen in Einstellungen und in „Erweiterungen“ des Chats (Plan V, Risiko R8).
// Jeder Ort hält seinen Entwurf und den Stand `base`, auf dem er aufbaut. Gespeichert wird nur, was dieser Ort selbst
// gegenüber `base` geändert hat; ein Stand von außen verdrängt eine offene eigene Änderung nie und wird nie zurückgedreht.
import Foundation
import TabyCore

enum SettingsDraftSync {
  /// Neuer Stand von außen: ohne offene Änderung wird er übernommen (riskante Felder bleiben im Entwurf), sonst bleibt alles stehen.
  static func external(form: TabySettings, base: TabySettings, new: TabySettings, pending: Bool) -> (form: TabySettings, base: TabySettings) {
    guard pending else { return (SettingsLogic.withRiskyFields(from: form, into: new), new) }
    // Listen werden als Ganzes gespeichert: die eigene Änderung (hinzu, weg, geändert) kommt auf den neuen Stand der Liste.
    var f = form, b = base
    f.mcpServers = mergeList(base: base.mcpServers, own: form.mcpServers, new: new.mcpServers); b.mcpServers = new.mcpServers
    f.networkShares = mergeList(base: base.networkShares, own: form.networkShares, new: new.networkShares); b.networkShares = new.networkShares
    return (f, b)
  }

  /// Eigene Änderung an einer Liste über `id` auf den neuen Stand legen; fremde Änderungen bleiben.
  static func mergeList<T: Identifiable & Equatable>(base: [T], own: [T], new: [T]) -> [T] where T.ID: Hashable {
    let baseById = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let ownIds = Set(own.map(\.id))
    let removed = Set(baseById.keys).subtracting(ownIds)
    let changed = Dictionary(own.compactMap { o in baseById[o.id].flatMap { $0 != o ? (o.id, o) : nil } }, uniquingKeysWith: { a, _ in a })
    let kept = new.filter { !removed.contains($0.id) }.map { changed[$0.id] ?? $0 }
    let present = Set(kept.map(\.id))
    return kept + own.filter { baseById[$0.id] == nil && !present.contains($0.id) }
  }

  /// Was dieser Ort speichert: sein Unterschied zu `base`, nicht zu dem, was andere inzwischen gespeichert haben.
  static func patch(base: TabySettings, target: TabySettings) -> SettingsPatch {
    SettingsLogic.patch(from: base, to: target)
  }

  /// Nach dem Speichern baut der Entwurf auf dem Stand auf, den der Kern zurückgibt.
  static func saved(base: TabySettings, updated: TabySettings, patch: SettingsPatch) -> TabySettings { updated }
}
