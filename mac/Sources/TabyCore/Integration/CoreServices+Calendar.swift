import EventKit
import Foundation
import UserNotifications

extension CoreServices {
  static func makeCalendarAccess(store: Store, session: URLSession,
                                 secrets: @escaping (String) -> ApiKeyStore, clock: Clock,
                                 microsoft: MicrosoftAuth? = nil) -> ToolCalendarAccess {
    let sources = (try? store.calendarSources.list()) ?? []
    let registry = CalendarRegistry(
      sources: sources,
      deps: CalendarRegistryDeps(localStore: StoreLocalEventStore(store.events), session: session,
                                 notionToken: { cfg in (try? secrets(cfg.id).get()) ?? nil }, clock: clock,
                                 caldavPassword: { cfg in (try? secrets(cfg.id).get()) ?? nil },
                                 microsoft: microsoft)
    )
    let defaultWrite = sources.first(where: { $0.enabled && $0.isDefaultWrite })?.id
    return ProviderCalendarAccess(providers: registry.providers, defaultWriteId: defaultWrite)
  }

  func rebuildCalendar() {
    calendarAccess = Self.makeCalendarAccess(store: store, session: options.session, secrets: options.calendarSecrets,
                                             clock: clock, microsoft: microsoft)
  }

  /// Für die Oberfläche: nie das Token, nur ob eines gesetzt ist.
  func publicSource(_ src: CalendarSourceConfig) -> CalendarSourceConfig {
    var out = src
    out.config[Self.tokenKey] = nil
    if src.kind == .notion {
      out.config["hasToken"] = .bool(((try? options.calendarSecrets(src.id).hasKey()) ?? false) == true)
    }
    return out
  }

  /// Neue Microsoft-/Notion-Quelle: „Arbeit“ als sichtbarer, änderbarer Vorschlag für „Heute nach Bereich“ (Plan Y).
  /// Nur Vorbelegung: eine schon gesetzte Zuordnung bleibt, nichts wird gelöscht.
  func suggestArea(for kind: CalendarSourceKind, sourceId: String) {
    guard let category = EventCategoryLogic.suggestedCategory(for: kind),
          let settings = try? store.settings.get(), settings.calendarCategories[sourceId] == nil,
          settings.taskCategories.contains(where: { $0.id == category }) else { return }
    var map = settings.calendarCategories
    map[sourceId] = category
    _ = try? store.settings.update(SettingsPatch(calendarCategories: map))
  }

  public func upsertCalendarSource(_ draft: CalendarSourceDraft) async -> ToolResult<CalendarSourceConfig> {
    var draft = draft
    let token = draft.config?[Self.tokenKey]?.stringValue
    draft.config?[Self.tokenKey] = nil
    do {
      guard let source = try store.calendarSources.upsert(draft) else {
        return .failure(code: "NOT_FOUND", error: "Kalenderquelle nicht gefunden.")
      }
      if let token, !token.isEmpty {
        do {
          try options.calendarSecrets(source.id).set(token)
        } catch {
          return .failure(code: "KEYCHAIN", error: "Token konnte nicht im Schlüsselbund gespeichert werden.")
        }
      }
      if draft.id == nil { suggestArea(for: source.kind, sourceId: source.id) }
      rebuildCalendar()
      changed()
      return .ok(publicSource(source))
    } catch {
      return .failure(code: "ERROR", error: "Kalenderquelle konnte nicht gespeichert werden.")
    }
  }

  public func appleCalendars() async -> [AppleCalendarInfo] {
    await AppleCalendarProvider(id: "apple").availableCalendars()
  }

  public func calendarHealthCheck(_ id: String) async -> HealthResult {
    guard let provider = calendarAccess.activeProviders().first(where: { $0.id == id }) else {
      return HealthResult(ok: false, message: "Kalenderquelle nicht aktiv oder nicht gefunden.")
    }
    return await provider.healthCheck()
  }

  public func addEvent(_ req: AddEventRequest) async -> AddEventResult {
    p4.clearEventCaches()
    let previous = addEventTail
    let ctx = toolContext(actor: .user)
    let work = Task { @MainActor () -> AddEventResult in
      await previous?.value
      return await ToolRegistry.addEvent(req, ctx: ctx)
    }
    addEventTail = Task { _ = await work.value }
    let result = await work.value
    if case .ok = result { changed() }
    return result
  }

  public func listEvents(from: String, to: String) async -> [CalendarEvent] {
    let r: ToolResult<[CalendarEvent]> = ToolRegistry.typed(
      await tool("list_events", ["from": .string(from), "to": .string(to)]), key: "events")
    return r.value ?? []
  }

  public func deleteEvent(id: String, sourceId: String) async -> ToolResult<Empty> {
    p4.clearEventCaches()
    do {
      try await calendarAccess.deleteEvent(id: id, sourceId: sourceId)
      changed()
      return .ok(Empty())
    } catch {
      return .failure(code: "CALENDAR", error: calendarErrorMessage(error))
    }
  }

  /// Verschiebt einen Apple-Kalender-Termin an Ort und Stelle (Teilnehmer, Ort, Serie bleiben), mit Rückgängig.
  /// Andere Module: abgelehnt, denn dort würde `move_event` neu anlegen und löschen.
  public func moveEventInPlace(id: String, sourceId: String, start: String, end: String?) async -> ToolResult<Empty> {
    guard calendarAccess.activeProviders().first(where: { $0.id == sourceId }) is AppleCalendarProvider else {
      return .failure(code: "UNSUPPORTED", error: "Dieser Termin lässt sich hier nicht sicher verschieben.")
    }
    p4.clearEventCaches()
    var args: [String: JSONValue] = ["id": .string(id), "source_id": .string(sourceId), "start": .string(start)]
    if let end { args["end"] = .string(end) }
    let r = await tool("move_event", args)
    guard r["ok"]?.boolValue == true else {
      return .failure(code: "CALENDAR", error: r["error"]?.stringValue ?? "Verschieben ging nicht.")
    }
    changed()
    return .ok(Empty())
  }
}

public extension TabyServices {
  func moveEventInPlace(id: String, sourceId: String, start: String, end: String?) async -> ToolResult<Empty> {
    guard let core = self as? CoreServices else { return .failure(code: "UNAVAILABLE", error: "Hier nicht verfügbar.") }
    return await core.moveEventInPlace(id: id, sourceId: sourceId, start: start, end: end)
  }
}
