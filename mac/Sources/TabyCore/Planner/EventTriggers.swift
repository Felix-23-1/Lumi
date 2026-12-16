// Ereignis-Auslöser für Aufträge (Paket E): reine Regeln ohne Uhr und Netz.
// Der Code entscheidet, ob ein Ereignis passt, entprellt und drosselt; das Modell formuliert höchstens.
import Foundation

enum TriggerObservation: Equatable {
  case mail(MailMessage)
  /// Start liegt in (letzte Prüfung, jetzt + minutesBefore].
  case eventStart(CalendarEvent)
  case eventEnd(CalendarEvent)
  case folder(path: String, changed: [String], fingerprint: String)
  case focus(started: Bool, sessionId: String)
  case web(changeSummary: String, fingerprint: String)
}

enum EventTriggers {
  /// Je Auftrag: nach einem Lauf kommt 10 Minuten lang kein zweiter.
  static let debounce: TimeInterval = 10 * 60
  /// Ordner erst nach so vielen Sekunden Ruhe.
  static let folderSettle: TimeInterval = 30
  /// Ordner höchstens alle so viele Sekunden prüfen.
  static let folderEvery: TimeInterval = 60
  /// Ab so vielen Sekunden Lücke zwischen zwei Takten (Schlaf) wird nicht nachgeholt.
  static let sleepGap: TimeInterval = 10 * 60
  static let maxFolderEntries = 2000
  static let maxFolderDepth = 2
  static let maxSeenMails = 200
  /// Solange das Beobachten von Webseiten (Paket B) nicht gebaut ist, legt `add_trigger` keine Web-Regel an.
  static let webSupported = false

  // MARK: Abgleich

  /// Ohne Groß/Klein, mit gefalteten Umlauten (ü = ue = u).
  static func fold(_ s: String) -> String {
    var t = s.lowercased()
    for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")] { t = t.replacingOccurrences(of: a, with: b) }
    return t.folding(options: .diacriticInsensitive, locale: nil)
  }

  static func contains(_ text: String, _ needle: String) -> Bool {
    let n = fold(needle).trimmingCharacters(in: .whitespacesAndNewlines)
    return n.isEmpty || fold(text).contains(n)
  }

  private static func set(_ s: String?) -> String? {
    guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
    return t
  }

  static func matches(_ rule: JobRule, _ o: TriggerObservation) -> Bool {
    switch (rule, o) {
    case (.mail(let from, let subject), .mail(let m)):
      let f = set(from), s = set(subject)
      guard f != nil || s != nil else { return false }
      if let f, !(contains(m.senderAddress, f) || contains(m.senderName, f)) { return false }
      if let s, !contains(m.subject, s) { return false }
      return true
    case (.eventStart(let title, _), .eventStart(let e)): return title.flatMap(set).map { contains(e.title, $0) } ?? true
    case (.eventEnd(let title), .eventEnd(let e)): return title.flatMap(set).map { contains(e.title, $0) } ?? true
    case (.folder(let path), .folder(let p, _, _)): return path == p
    case (.focus(let started), .focus(let s, _)): return started == s
    case (.web, .web): return true
    default: return false
    }
  }

  /// Schlüssel gegen Doppelauslösung (je Auftrag eindeutig, auch über einen Neustart).
  /// Ordner und Web bekommen eine neue UUID: ein Fingerabdruck würde A -> B -> A verschlucken.
  static func key(_ o: TriggerObservation) -> String {
    switch o {
    case .mail(let m): "mail:" + m.id
    case .eventStart(let e): MeetingCompanion.key(e) + "#start"
    case .eventEnd(let e): MeetingCompanion.key(e) + "#end"
    case .folder, .web: "change:" + UUID().uuidString.lowercased()
    case .focus(let started, let id): "focus:" + id + (started ? "#start" : "#end")
    }
  }

  /// Kurzbeschreibung nur aus Code, ohne Mail-Inhalt (lokal im Verlauf).
  static func summary(_ o: TriggerObservation, rule: JobRule? = nil) -> String {
    switch o {
    case .mail(let m): return "Mail von " + (m.senderAddress.isEmpty ? m.senderName : m.senderAddress)
    case .eventStart(let e):
      if case .eventStart(_, let minutes)? = rule, minutes > 0 { return "Termin „\(e.title)“ beginnt in \(minutes) Min" }
      return "Termin „\(e.title)“ beginnt"
    case .eventEnd(let e): return "Termin „\(e.title)“ endet"
    case .folder(_, let changed, _): return changed.count == 1 ? "1 Datei geändert" : "\(changed.count) Dateien geändert"
    case .focus(let started, _): return started ? "Fokus gestartet" : "Fokus beendet"
    case .web(let s, _): return s
    }
  }

  enum Decision: Equatable { case run, debounced, capped }

  static func decide(lastFireAt: Date?, firesLastHour: Int, maxPerHour: Int, now: Date) -> Decision {
    if let last = lastFireAt, now.timeIntervalSince(last) < debounce { return .debounced }
    if firesLastHour >= maxPerHour { return .capped }
    return .run
  }

  /// Fremder Kontext für den Modell-Lauf (Aufrufer verpackt ihn mit `ForeignContent.wrap`).
  static func modelContext(_ o: TriggerObservation) -> String {
    switch o {
    case .mail(let m):
      return "Neue Mail\nVon: \(m.senderName) <\(m.senderAddress)>\nBetreff: \(m.subject)\nEmpfangen: \(m.date)"
    case .eventStart(let e), .eventEnd(let e):
      var s = "Termin „\(e.title)“\nStart: \(e.start)" + (e.end.map { "\nEnde: \($0)" } ?? "")
      if let l = e.location, !l.isEmpty { s += "\nOrt: \(l)" }
      if let n = e.notes, !n.isEmpty { s += "\nNotiz: \(n.prefix(500))" }
      return s
    case .folder(let path, let changed, _):
      return "Ordner \(path)\nGeändert: " + changed.prefix(20).joined(separator: ", ") + (changed.count > 20 ? " …" : "")
    case .focus(let started, _): return started ? "Fokus gestartet" : "Fokus beendet"
    case .web(let s, _): return s
    }
  }

  /// Deutsche Kurzform der Regel für Karte und Meldung.
  static func ruleText(_ rule: JobRule) -> String {
    switch rule {
    case .daily(let t): return "täglich um \(t)"
    case .weekly(_, let t): return "wöchentlich um \(t)"
    case .once(let at): return "einmal am \(at.replacingOccurrences(of: "T", with: " "))"
    case .mail(let from, let subject):
      let parts = [set(from).map { "von „\($0)“" }, set(subject).map { "Betreff enthält „\($0)“" }].compactMap { $0 }
      return "bei Mail " + parts.joined(separator: " · ")
    case .eventStart(let title, let m):
      return (m > 0 ? "\(m) Min vor Termin" : "bei Terminbeginn") + (set(title).map { " „\($0)“" } ?? "")
    case .eventEnd(let title): return "nach Termin" + (set(title).map { " „\($0)“" } ?? "")
    case .folder(let path): return "bei Änderung in \(path)"
    case .focus(let started): return started ? "bei Fokus-Start" : "bei Fokus-Ende"
    case .web(let url, let contains, let interval):
      return "Webseite \(url)" + (set(contains).map { " · enthält „\($0)“" } ?? "") + " · alle \(interval) Min"
    }
  }

  /// Sammelmeldung für entprellte Ereignisse, z. B. „Noch 2 weitere: Mail von a@b.de, Mail von c@d.de“.
  static func bundleText(_ summaries: [String]) -> String {
    let shown = summaries.prefix(3).joined(separator: ", ") + (summaries.count > 3 ? " …" : "")
    return "Noch \(summaries.count) weitere: \(shown)"
  }

  // MARK: Ordner

  struct FolderEntry: Equatable { let path: String; let stamp: String }

  /// Zeilen "pfad|zeitstempel|größe", sortiert; Grundlage von Fingerabdruck und Änderungsliste.
  static func folderLines(_ entries: [FolderEntry]) -> [String] {
    entries.map { "\($0.path)|\($0.stamp)" }.sorted()
  }

  /// Namen der Dateien, die neu oder anders sind (oder fehlen), aus zwei Zeilenlisten.
  static func changedNames(old: [String], new: [String]) -> [String] {
    let o = Set(old), n = Set(new)
    var names: [String] = []
    for line in o.symmetricDifference(n).sorted() {
      let name = line.split(separator: "|", omittingEmptySubsequences: false).first.map(String.init) ?? line
      if !names.contains(name) { names.append(name) }
    }
    return names
  }

  /// Liest einen Ordner: höchstens 2 Ebenen, höchstens 2000 Einträge, ohne versteckte Dateien und Symlinks.
  /// nil, wenn der Ordner fehlt.
  static func scanFolder(_ path: String) -> [FolderEntry]? {
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
    let root = URL(fileURLWithPath: path, isDirectory: true)
    let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
    var out: [FolderEntry] = []
    func walk(_ dir: URL, _ depth: Int, _ prefix: String) {
      guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return }
      for url in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        if out.count >= maxFolderEntries { return }
        let name = url.lastPathComponent
        if name == ".DS_Store" { continue }
        guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { continue }
        let rel = prefix + name
        if v.isDirectory == true {
          if depth < maxFolderDepth { walk(url, depth + 1, rel + "/") }
        } else {
          let t = v.contentModificationDate.map { String(Int($0.timeIntervalSince1970)) } ?? "0"
          out.append(FolderEntry(path: rel, stamp: "\(t)|\(v.fileSize ?? 0)"))
        }
      }
    }
    walk(root, 1, "")
    return out
  }
}
