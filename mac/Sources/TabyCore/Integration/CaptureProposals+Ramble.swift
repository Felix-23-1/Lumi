// Drauflosreden, Teil 2: Live-Liste (wächst beim Sprechen mit, Zeilen bleiben stabil), Kalenderwahl für Termine,
// Verschiebe-Vorschlag bei Konflikt (nächste freie Zeit, vom Code), Wiederherstellen. Nichts wird ohne `confirmCapture` angelegt.
// Vertragswunsch: `RambleServices` gehört in `TabyServices`; bis dahin erreicht die Oberfläche es über einen Cast (wie MeetingChatServices).
import Foundation

/// Ein beschreibbarer Kalender, in den ein Termin-Vorschlag geschrieben werden kann.
public struct CaptureCalendar: Equatable, Identifiable, Sendable {
  public var id: String
  public var name: String
  /// „Standard zum Schreiben“ laut Einstellungen.
  public var isDefault: Bool
  public init(id: String, name: String, isDefault: Bool) { self.id = id; self.name = name; self.isDefault = isDefault }
}

/// Vorschlag des Codes für einen Termin mit Überschneidung.
public enum CaptureSlot: Equatable, Sendable {
  /// Nächste freie Zeit am selben Tag, gleiche Dauer.
  case free(start: String, end: String)
  /// Nichts mehr frei; `reason` ist ein deutscher Satz.
  case none(reason: String)
}

@MainActor
public protocol RambleServices: AnyObject {
  /// Zerlegt das (wachsende) Diktat und führt die Liste stabil nach: bekannte Zeilen behalten Kennung und Stand,
  /// `protecting` und vom Nutzer Geänderte werden nie überschrieben. Live (`final: false`): nur Parser, keine Kalenderprüfung,
  /// nichts verschwindet. Final: Modell + Konfliktprüfung, ungeschützte Zeilen werden neu zerlegt.
  func liveCaptureProposals(text: String, protecting: Set<String>, final: Bool) async -> ToolResult<[CaptureProposal]>
  /// Beschreibbare Kalender (Standard zuerst).
  func captureCalendars() async -> [CaptureCalendar]
  /// Wählt den Kalender eines Termin-Vorschlags; die Konflikt-Prüfung läuft neu.
  func setCaptureCalendar(_ id: String, calendar: String) async -> ToolResult<CaptureProposal>
  /// Nächste freie Zeit für einen Termin mit Überschneidung (Code, nicht Modell); ändert nichts.
  func captureSlot(_ id: String) async -> ToolResult<CaptureSlot>
  /// Setzt den Beginn eines Termin-Vorschlags (z. B. aus `captureSlot`); die Konflikt-Prüfung läuft neu.
  func setCaptureTime(_ id: String, start: String) async -> ToolResult<CaptureProposal>
  /// Legt einen zurückgenommenen Eintrag neu an (neue Kennung im Datenbestand; es gibt keinen echten „Wiederherstellen“-Weg).
  func restoreCapture(_ proposal: CaptureProposal) async -> ToolResult<CaptureConfirmation>
}

/// Reine Regeln der Live-Zusammenführung.
enum CaptureMerge {
  static func norm(_ s: String) -> String {
    s.lowercased().components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
      .filter { !$0.isEmpty }.joined(separator: " ")
  }

  /// Meint `b` dieselbe Zeile wie `a`? Gleich, wachsender Satz („Milch“ → „Milch kaufen“) oder fast gleiche Wörter (Modell formuliert knapper).
  static func same(_ a: String, _ b: String) -> Bool {
    let x = norm(a), y = norm(b)
    guard !x.isEmpty, !y.isEmpty else { return false }
    if x == y { return true }
    if (x.hasPrefix(y + " ") || y.hasPrefix(x + " ")) && min(x.count, y.count) >= 4 { return true }
    let wx = Set(x.split(separator: " ")), wy = Set(y.split(separator: " "))
    let common = wx.intersection(wy).count
    return common >= 2 && Double(common) / Double(min(wx.count, wy.count)) >= 0.7
  }

  static func merge(existing: [CaptureProposal], fresh: [CaptureProposal], protected: Set<String>, final: Bool)
    -> [CaptureProposal] {
    var used = Set<String>()
    var mapped: [String: CaptureProposal] = [:]  // Kennung der alten Zeile → neue Fassung
    var newOnes: [CaptureProposal] = []
    var order: [CaptureProposal] = []  // Reihenfolge der frischen Liste (für final)
    for f in fresh {
      guard let e = existing.first(where: { !used.contains($0.id) && same($0.title, f.title) }) else {
        newOnes.append(f); order.append(f); continue
      }
      used.insert(e.id)
      var out = f
      out.id = e.id
      out.calendar = e.calendar
      if protected.contains(e.id) {
        out = e
        // Geschützter Termin, Zeit unverändert: die endgültige Prüfung liefert die Überschneidungen nach.
        if final, e.kind == .event, e.when == f.when { out.conflicts = f.conflicts }
      }
      mapped[e.id] = out
      order.append(out)
    }
    if final {
      // Geschützte Zeilen ohne Gegenstück bleiben (der Nutzer hat sie angefasst), ungeschützte fallen weg.
      let kept = existing.filter { !used.contains($0.id) && protected.contains($0.id) }
      return order + kept
    }
    // Live: nichts verschwindet; Bekanntes wird an Ort und Stelle aktualisiert, Neues kommt unten dazu.
    return existing.map { mapped[$0.id] ?? $0 } + newOnes
  }
}

extension CoreServices {
  public func liveCaptureProposals(text: String, protecting: Set<String>, final: Bool) async -> ToolResult<[CaptureProposal]> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if input.isEmpty {
      return final ? .failure(code: "EMPTY", error: "Es gibt nichts zu erfassen.") : .ok(captureState.proposals)
    }
    let epoch = captureState.epoch
    let fresh = await buildCaptureProposals(input, useModel: final, checkConflicts: final)
    // Verworfen, neu zerlegt oder Notaus, während gerechnet wurde: nichts mehr schreiben.
    guard epoch == captureState.epoch else { return .failure(code: "CANCELLED", error: "Die Liste wurde inzwischen verworfen.") }
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    let merged = CaptureMerge.merge(existing: captureState.proposals, fresh: fresh,
                                    protected: protecting.union(captureState.touched), final: final)
    captureState.proposals = merged
    return .ok(merged)
  }

  // MARK: Kalender

  public func captureCalendars() async -> [CaptureCalendar] {
    let access = calendarAccess
    let defaultId = access.defaultWriteProvider()?.id
    let writable = access.activeProviders().filter(\.canWrite)
    let sources = (try? store.calendarSources.list()) ?? []
    var appleTitles: [String: String] = [:]
    if writable.contains(where: { $0.kind == .apple }) {
      let all = await appleCalendars()
      for s in sources where s.kind == .apple {
        if let wid = s.config["writeCalendarId"]?.stringValue, let t = all.first(where: { $0.id == wid })?.title { appleTitles[s.id] = t }
      }
    }
    let list = writable.map { p -> CaptureCalendar in
      var name = EventTools.sourceName(p.kind)
      if let t = appleTitles[p.id] { name += " · " + t }
      else if writable.filter({ $0.kind == p.kind }).count > 1 { name += " · " + p.id }
      return CaptureCalendar(id: p.id, name: name, isDefault: p.id == defaultId)
    }
    return list.filter(\.isDefault) + list.filter { !$0.isDefault }
  }

  public func setCaptureCalendar(_ id: String, calendar: String) async -> ToolResult<CaptureProposal> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard let index = captureState.proposals.firstIndex(where: { $0.id == id }) else {
      return .failure(code: "NOT_FOUND", error: "Diesen Vorschlag gibt es nicht mehr.")
    }
    guard captureState.proposals[index].kind == .event else {
      return .failure(code: "INVALID", error: "Nur Termine haben einen Kalender.")
    }
    // Nur beschreibbare, aktive Quellen (genau die Quelle, keine „erste derselben Art“).
    guard let provider = calendarAccess.activeProviders().first(where: { $0.id == calendar }), provider.canWrite else {
      return .failure(code: "INVALID", error: "Dieser Kalender ist nicht beschreibbar.")
    }
    var p = captureState.proposals[index]
    p.calendar = provider.id
    // Die Überschneidungs-Prüfung des Kerns läuft über alle Kalender (Schutz vor Doppelbelegung); sie läuft hier neu.
    if let start = p.when, start.contains("T") { p.conflicts = await conflictTexts(title: p.title, start: start, ctx: toolContext(actor: .user)) }
    guard let current = captureState.proposals.firstIndex(where: { $0.id == id }) else {
      return .failure(code: "NOT_FOUND", error: "Diesen Vorschlag gibt es nicht mehr.")
    }
    captureState.proposals[current] = p
    captureState.touched.insert(id)
    return .ok(p)
  }

  // MARK: Verschiebe-Vorschlag

  public func captureSlot(_ id: String) async -> ToolResult<CaptureSlot> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard let p = captureState.proposals.first(where: { $0.id == id }) else {
      return .failure(code: "NOT_FOUND", error: "Diesen Vorschlag gibt es nicht mehr.")
    }
    guard p.kind == .event, let start = p.when, start.contains("T") else {
      return .failure(code: "INVALID", error: "Nur Termine mit Uhrzeit haben einen Vorschlag.")
    }
    let s = settings
    let day = LocalTime.datePart(start)
    let w = AutoPlanner.window(s, date: day)
    let duration = 60  // wie die Überschneidungs-Prüfung ohne Ende (Standarddauer eines Termins)
    let events = await calendarAccess.listAllEvents(from: day, to: StoreDates.shiftDateOnly(day, 1)).events + breakBusyEvents()
    let gaps = FreeTime.slots(events: events, from: day, to: StoreDates.shiftDateOnly(day, 1), durationMinutes: duration,
                              dayStart: w.start, dayEnd: w.end, bufferMinutes: s.bufferMinutes, now: LocalTime.format(clock.now()))
    // Erste Lücke, die nach dem gewünschten Beginn noch `duration` Minuten hat (beginnt die Lücke früher, gilt der gewünschte Beginn).
    for gap in gaps {
      let from = max(gap.start, start)
      guard from != start, let end = Self.addMinutes(from, duration), end <= gap.end else { continue }
      return .ok(.free(start: from, end: end))
    }
    return .ok(.none(reason: "Am \(day == LocalTime.formatDate(clock.now()) ? "heutigen" : "gleichen") Tag ist bis \(w.end) nichts mehr frei."))
  }

  public func setCaptureTime(_ id: String, start: String) async -> ToolResult<CaptureProposal> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard let index = captureState.proposals.firstIndex(where: { $0.id == id }) else {
      return .failure(code: "NOT_FOUND", error: "Diesen Vorschlag gibt es nicht mehr.")
    }
    guard captureState.proposals[index].kind == .event, StoreDates.wallClock(start) != nil, start.contains("T") else {
      return .failure(code: "INVALID", error: "Das ist keine gültige Uhrzeit für einen Termin.")
    }
    var p = captureState.proposals[index]
    p.when = start
    p.hint = nil
    p.conflicts = await conflictTexts(title: p.title, start: start, ctx: toolContext(actor: .user))
    guard let current = captureState.proposals.firstIndex(where: { $0.id == id }) else {
      return .failure(code: "NOT_FOUND", error: "Diesen Vorschlag gibt es nicht mehr.")
    }
    captureState.proposals[current] = p
    captureState.touched.insert(id)
    return .ok(p)
  }

  /// "YYYY-MM-DDTHH:mm" plus Minuten, in lokaler Wanduhrzeit; nil bei ungültiger Eingabe.
  static func addMinutes(_ iso: String, _ minutes: Int) -> String? {
    guard let d = StoreDates.wallClock(iso) else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!  // wallClock rechnet in UTC
    let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: d.addingTimeInterval(TimeInterval(minutes) * 60))
    return String(format: "%04d-%02d-%02dT%02d:%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
  }

  // MARK: Wiederherstellen

  public func restoreCapture(_ proposal: CaptureProposal) async -> ToolResult<CaptureConfirmation> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    if !captureState.proposals.contains(where: { $0.id == proposal.id }) { captureState.proposals.append(proposal) }
    return await confirmCapture(ids: [proposal.id])
  }
}

extension CoreServices: RambleServices {}
