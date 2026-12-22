// Bereich (Kategorie) eines Termins für „Heute nach Bereich“ (Plan Y). Reine Funktionen, keine Uhr, kein Modell:
// eine Wahrheit in den Einstellungen, am Termin wird nichts gespeichert.
import Foundation

public enum EventCategoryLogic {
  /// Schlüssel in `TabySettings.calendarCategories` für einen einzelnen Kalender einer Quelle (Apple: Kalender-ID).
  public static func calendarKey(sourceId: String, calendarId: String) -> String { "\(sourceId)/\(calendarId)" }

  /// Kennung einer Serie: Apple hängt dem Termin „|Start“ an (`AppleCalendarProvider.makeEvent`). Nur ein Datumsteil wird
  /// abgeschnitten, andere Kennungen mit „|“ bleiben unverändert.
  public static func seriesKey(_ eventId: String) -> String {
    guard let bar = eventId.lastIndex(of: "|") else { return eventId }
    let tail = eventId[eventId.index(after: bar)...]
    let isDate = tail.range(of: #"^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2})?$"#, options: .regularExpression) != nil
    return isDate ? String(eventId[..<bar]) : eventId
  }

  /// Wirksamer Bereich (Kategorie-Kennung) oder nil = „ohne“. Reihenfolge: Ausnahme je Termin (gilt für die ganze Serie;
  /// "" = bewusst ohne), Zuordnung des einzelnen Kalenders, Zuordnung der Quelle. Unbekannte Kennungen zählen als „ohne“.
  public static func effective(_ e: CalendarEvent, settings: TabySettings) -> String? {
    effective(e, overrides: settings.eventCategoryOverrides, calendars: settings.calendarCategories,
              defs: settings.taskCategories)
  }

  public static func effective(_ e: CalendarEvent, overrides: [String: String], calendars: [String: String],
                               defs: [TaskCategoryDef]) -> String? {
    func known(_ id: String) -> String? { defs.contains { $0.id == id } ? id : nil }
    if let v = overrides[seriesKey(e.id)] ?? overrides[e.id] { return known(v) }
    if let cal = e.calendarId, let v = calendars[calendarKey(sourceId: e.sourceId, calendarId: cal)] { return known(v) }
    if let v = calendars[e.sourceId] { return known(v) }
    return nil
  }

  /// Obergrenzen, damit die Einstellungen nicht ausufern (beim Laden und Speichern).
  public static let maxCalendarEntries = 200
  public static let maxOverrideEntries = 500

  /// Bereinigt eine gespeicherte Zuordnung: Schlüssel und Werte nicht leer bzw. höchstens 200 Zeichen; Werte sind
  /// Kategorie-Kennungen oder (nur bei Ausnahmen) "". Zu viele Einträge → nil (der bisherige Wert bleibt).
  public static func cleaned(_ map: [String: String], allowEmptyValue: Bool, limit: Int) -> [String: String]? {
    guard map.count <= limit else { return nil }
    var out: [String: String] = [:]
    for (k, v) in map {
      guard !k.isEmpty, k.count <= 200, v.count <= 24 else { continue }
      guard v.isEmpty ? allowEmptyValue : v.range(of: #"^[a-z0-9-]+$"#, options: .regularExpression) != nil else { continue }
      out[k] = v
    }
    return out
  }

  /// Vorschlag bei der Einrichtung einer neuen Quelle: Microsoft 365 und Notion → Arbeit (sichtbar, änderbar). Sonst nil.
  public static func suggestedCategory(for kind: CalendarSourceKind) -> String? {
    kind == .microsoft || kind == .notion ? "arbeit" : nil
  }
}
