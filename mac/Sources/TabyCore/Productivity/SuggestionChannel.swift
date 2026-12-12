// Ein Kanal für alle proaktiven Hinweise (Termin, Agent, Überfällig, Mail, Woche, Netz):
// feste Rangfolge, höchstens eine nicht-dringende Meldung je 30 Minuten, Ruhe im Fokus
// und im Termin (zurückgehaltene kommen danach, veraltete fallen weg) und ein Gedächtnis
// für „schon gefragt“ und „nicht mehr fragen“. Reine Logik: Uhr und Speicher kommen von außen.
import Foundation

/// Rangfolge: kleinerer Wert = wichtiger.
public enum SuggestionKind: Int, Comparable, Sendable {
  case meetingSoon = 0, agentWaiting, overdue, importantMail, weeklyReview, other
  public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public struct Suggestion {
  public var kind: SuggestionKind
  /// Anlass samt Tag (z. B. "overdue:<aufgabe>:2026-10-12"): Duplikate im Kanal fallen weg, „schon gefragt“ merkt sich ihn.
  public var key: String
  /// Dauerhaft stumm schaltbar (z. B. "overdue:<aufgabe>"); nil = nicht abschaltbar.
  public var muteKey: String?
  /// Nur dann wird `key` nach dem Zeigen als „schon gefragt“ gemerkt (Wiederholungen wie Mail-Erinnerung: nein).
  public var rememberAsked: Bool
  /// Darf durch Drosselung und Ruhe (Termin in ≤ 10 Min, Agent wartet).
  public var urgent: Bool
  /// Aus: zählt nicht zur 30-Min-Drosselung (Statusmeldungen wie „Internet weg“ / „wieder da“), wartet aber im Fokus.
  public var throttled = true
  public var createdAt: Date
  /// Danach ist die Meldung veraltet und fällt weg, statt nachzukommen.
  public var validUntil: Date
  public var deliver: @MainActor () -> Void

  public init(kind: SuggestionKind, key: String, muteKey: String? = nil, rememberAsked: Bool = false, urgent: Bool = false,
              createdAt: Date, validUntil: Date, deliver: @escaping @MainActor () -> Void) {
    self.kind = kind; self.key = key; self.muteKey = muteKey; self.rememberAsked = rememberAsked; self.urgent = urgent
    self.createdAt = createdAt; self.validUntil = validUntil; self.deliver = deliver
  }
}

/// Dauerhaftes Gedächtnis (als JSON in `app_settings`, Schlüssel "suggestionMemory").
public struct SuggestionMemory: Codable, Equatable, Sendable {
  /// Anlass-Schlüssel → Tag ("yyyy-MM-dd"), an dem er gezeigt wurde (alte fallen beim Speichern weg).
  public var asked: [String: String] = [:]
  public var muted: Set<String> = []
  public init() {}

  public func blocks(_ s: Suggestion) -> Bool {
    asked[s.key] != nil || (s.muteKey.map(muted.contains) ?? false)
  }
  /// Auch ohne fertige Meldung prüfbar (z. B. beim Auswählen des nächsten Kandidaten).
  public func blocks(key: String, muteKey: String?) -> Bool {
    asked[key] != nil || (muteKey.map(muted.contains) ?? false)
  }
}

public struct SuggestionChannel {
  public static let throttle: TimeInterval = 30 * 60
  public static let urgentLeadMinutes = 10
  /// Gemerkte „schon gefragt“-Einträge werden nach so vielen Tagen vergessen.
  public static let askedKeepDays = 14

  public var memory = SuggestionMemory()
  private(set) var lastNonUrgentAt: Date?
  private(set) var held: [Suggestion] = []

  public init(memory: SuggestionMemory = SuggestionMemory()) { self.memory = memory }

  public var heldCount: Int { held.count }
  func isHeld(_ key: String) -> Bool { held.contains { $0.key == key } }

  /// Ein Takt: `new` sind die Kandidaten dieses Takts. Gibt zurück, was jetzt gezeigt wird
  /// (alle dringenden, dazu höchstens eine nicht-dringende) – der Aufrufer ruft `deliver` und speichert `memory`.
  /// `day` = heutiges Datum, nur zum Aufräumen des Gedächtnisses.
  public mutating func tick(new: [Suggestion], now: Date, silenced: Bool, day: String) -> [Suggestion] {
    var pool = held + new
    held = []
    var seen = Set<String>()
    pool = pool.filter { $0.validUntil > now && !memory.blocks($0) && seen.insert($0.key).inserted }
    var out = pool.filter(\.urgent)
    var rest = pool.filter { !$0.urgent && $0.throttled }.sorted {
      $0.kind != $1.kind ? $0.kind < $1.kind : $0.createdAt < $1.createdAt
    }
    let free = pool.filter { !$0.urgent && !$0.throttled }
    if !silenced { out += free }
    let throttled = lastNonUrgentAt.map { now.timeIntervalSince($0) < Self.throttle } ?? false
    if !silenced, !throttled, !rest.isEmpty {
      out.append(rest.removeFirst())
      lastNonUrgentAt = now
    }
    held = rest + (silenced ? free : [])
    for s in out where s.rememberAsked { memory.asked[s.key] = day }
    prune(day: day)
    return out
  }

  /// „Nicht mehr fragen“ (dauerhaft); wirft auch Wartendes dazu weg.
  public mutating func mute(_ muteKey: String) {
    memory.muted.insert(muteKey)
    held.removeAll { $0.muteKey == muteKey }
  }

  private mutating func prune(day: String) {
    guard let cut = Calendar(identifier: .gregorian).date(byAdding: .day, value: -Self.askedKeepDays,
                                                          to: LocalTime.parse(day + "T00:00") ?? .distantPast) else { return }
    let cutDay = LocalTime.formatDate(cut)
    memory.asked = memory.asked.filter { $0.value >= cutDay }
  }
}

extension Store {
  private static let memoryKey = "suggestionMemory"

  public func loadSuggestionMemory() -> SuggestionMemory {
    guard let r = try? db.query("SELECT value FROM app_settings WHERE key = ?", [.text(Self.memoryKey)]).first,
          let data = r.text("value").data(using: .utf8),
          let m = try? JSONDecoder().decode(SuggestionMemory.self, from: data) else { return SuggestionMemory() }
    return m
  }

  public func saveSuggestionMemory(_ m: SuggestionMemory) {
    guard let data = try? JSONEncoder().encode(m), let text = String(data: data, encoding: .utf8) else { return }
    try? db.run("INSERT INTO app_settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                [.text(Self.memoryKey), .text(text)])
  }
}
