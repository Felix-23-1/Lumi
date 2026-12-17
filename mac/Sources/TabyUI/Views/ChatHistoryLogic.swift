// Verlauf der Chats (Bauplan O, Paket 5): reine Logik ohne Oberfläche und ohne Uhr (die Uhr kommt als Text hinein).
// Sortierung und Gruppen, Zeitangaben, Tätigkeits-Texte, Kürzen von Titeln, Lösch-Texte und das Ablaufdatum der Sicherungen.
import Foundation
import TabyCore

enum ChatHistoryLogic {
  // MARK: - Breite

  /// Seitenbreite, ab der die Verlaufsleiste neben dem Chat steht (680 = offene Insel; schmaler: Liste statt Chat).
  static let inlineFrom: CGFloat = 680
  /// Breite der Leiste (Text 238 + 14 Rand, wie Liste+Detail im Mockup) und Abstand zum Chat.
  static let sidebarWidth: CGFloat = 252
  static let gap: CGFloat = 28
  /// Breite des Chats neben der offenen Leiste (Text); mit den beiden Seitenrändern der Insel sind es 456.
  static func chatWidth(pageWidth: CGFloat) -> CGFloat { pageWidth - sidebarWidth - gap }
  static func isInline(pageWidth: CGFloat, detached: Bool) -> Bool { detached || pageWidth >= inlineFrom }

  // MARK: - Gruppen

  struct Section: Equatable, Identifiable {
    let title: String
    let threads: [ChatThread]
    var id: String { title }
  }

  static let alwaysThere = "Immer da"

  /// „Immer da“ (Hauptchat), dann Heute, Gestern, Letzte 7 Tage, Älter; jeweils neueste zuerst. Leere Gruppen fehlen.
  static func sections(_ threads: [ChatThread], now: String) -> [Section] {
    var out: [Section] = []
    if let main = threads.first(where: { $0.kind == .main }) { out.append(Section(title: alwaysThere, threads: [main])) }
    let rest = threads.filter { $0.kind != .main }.sorted { ($0.updatedAt, $0.id) > ($1.updatedAt, $1.id) }
    for (title, test) in [("Heute", { (d: Int) in d <= 0 }), ("Gestern", { $0 == 1 }), ("Letzte 7 Tage", { $0 >= 2 && $0 < 7 }), ("Älter", { $0 >= 7 })] {
      let hit = rest.filter { test(dayDiff($0.updatedAt, now: now) ?? 0) }
      if !hit.isEmpty { out.append(Section(title: title, threads: hit)) }
    }
    return out
  }

  /// Das Gemeinte der Zeile rechts: Tätigkeit, sonst die Zeit.
  struct RowMeta: Equatable {
    var text: String
    var dot: RuhigDot.Kind?
  }

  static func meta(_ t: ChatThread, now: String) -> RowMeta {
    // Hermes-Chat: nur der Punkt (arbeitet = Akzent, wartet = Warnfarbe), die Kapsel „Hermes“ steht davor.
    if t.kind == .hermes {
      if t.activity == .answering { return RowMeta(text: "", dot: .accent) }
      if t.activity == .waitingForYou { return RowMeta(text: "", dot: .warn) }
    }
    switch t.activity {
    case .answering: return RowMeta(text: "antwortet …", dot: .accent)
    case .queued: return RowMeta(text: "in der Warteschlange", dot: nil)
    case .waitingForYou: return RowMeta(text: "wartet auf dich", dot: .accent)
    case .stopped: return RowMeta(text: "gestoppt", dot: .off)
    case .idle: return RowMeta(text: t.kind == .main && t.messageCount == 0 ? "" : relativeTime(t.updatedAt, now: now), dot: nil)
    }
  }

  /// Zusatz hinter dem Titel des Hauptchats.
  static let mainNote = "Telegram, Aufträge"

  /// Titel für die Anzeige in Sätzen („…in ‚X‘ fertig“): gekürzt mit „…“.
  static func shortTitle(_ title: String, limit: Int = 32) -> String {
    let t = title.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
    guard t.count > limit else { return t }
    return String(t.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
  }

  /// Neue Nachrichten im Hauptchat, während man woanders ist: leiser Punkt. `seen` = Zahl, die man zuletzt dort gesehen hat.
  static func mainHasNew(_ threads: [ChatThread], active: String, seen: Int?) -> Bool {
    guard active != "main", let seen, let main = threads.first(where: { $0.id == "main" }) else { return false }
    return main.messageCount > seen
  }

  // MARK: - Zeit

  /// "08:40" am selben Tag, sonst gestern „gestern“, Wochentag, "10.10.".
  static func relativeTime(_ date: String, now: String) -> String {
    guard let diff = dayDiff(date, now: now) else { return "" }
    if diff <= 0 { return timePart(date) }
    if diff == 1 { return timePart(date) }   // unter „Gestern“ steht die Uhrzeit wie bei Heute
    if diff < 7 { return weekdayShort(dayNumber(date) ?? 0) }
    return shortDate(date)
  }

  /// „Heute, 14:52“, „Gestern, 18:02“, „Fr, 11.12., 08:10“.
  static func stamp(_ date: String, now: String) -> String {
    guard let diff = dayDiff(date, now: now) else { return "" }
    if diff <= 0 { return "Heute, " + timePart(date) }
    if diff == 1 { return "Gestern, " + timePart(date) }
    return weekdayShort(dayNumber(date) ?? 0) + ", " + shortDate(date) + ", " + timePart(date)
  }

  /// Datum eines Treffers: „Heute“, „Gestern“, Wochentag, „3. Dez.“.
  static func hitDate(_ date: String, now: String) -> String {
    guard let diff = dayDiff(date, now: now) else { return "" }
    if diff <= 0 { return "Heute" }
    if diff == 1 { return "Gestern" }
    if diff < 7 { return weekdayShort(dayNumber(date) ?? 0) }
    let p = datePart(date).split(separator: "-").compactMap { Int($0) }
    guard p.count == 3, (1...12).contains(p[1]) else { return "" }
    return "\(p[2]). \(months[p[1] - 1])"
  }

  /// „läuft am 23.12. ab“ aus einem Datum "YYYY-MM-DD" (auch mit Uhrzeit).
  static func expiryText(_ date: String) -> String {
    let d = shortDate(date)
    return d.isEmpty ? "" : "läuft am \(d) ab"
  }

  // MARK: - Kopf

  /// Zweite Zeile im Kopf des Chats.
  static func subtitle(_ t: ChatThread?, isNew: Bool, now: String, noModel: Bool) -> String {
    if noModel && (isNew || t == nil) { return "Kein Modell gewählt" }
    guard let t, !isNew else { return "Frag Lumi – sie sagt, was sie getan hat" }
    if t.kind == .main { return "Telegram, Aufträge und Hinweise landen hier" }
    if t.kind == .hermes { return hermesSubtitle(waiting: t.activity == .waitingForYou) }
    var s = stamp(t.updatedAt, now: now)
    let n = t.messageCount
    if n > 0 { s += " · \(n) \(n == 1 ? "Nachricht" : "Nachrichten")" }
    switch t.activity {
    case .answering: s += " · antwortet …"
    case .stopped: s += " · gestoppt"
    case .waitingForYou: s += " · wartet auf dich"
    case .queued: s += " · in der Warteschlange"
    case .idle: break
    }
    if t.savedPath != nil { s += " · im Vault gesichert" }
    return s
  }

  /// Zweite Zeile im Kopf eines Hermes-Chats; „Hermes-Chat“ steht vorn, damit es auch in schmalen Fenstern lesbar bleibt.
  static func hermesSubtitle(waiting: Bool) -> String {
    waiting ? "Hermes-Chat · wartet auf dich" : "Hermes-Chat · Nachrichten gehen an Hermes"
  }

  static func headerTitle(_ t: ChatThread?, isNew: Bool) -> String {
    guard let t, !isNew else { return "Neuer Chat" }
    return t.title.isEmpty ? "Neuer Chat" : t.title
  }

  // MARK: - Warteschlange

  /// Der andere Chat, in dem Lumi gerade rechnet, während dieser wartet (nil = nichts zu sagen).
  static func busyElsewhere(_ threads: [ChatThread], active: String) -> ChatThread? {
    guard threads.first(where: { $0.id == active })?.activity == .queued else { return nil }
    return threads.first { $0.id != active && ($0.activity == .answering || $0.activity == .waitingForYou) }
  }

  static func waitLine(_ other: ChatThread) -> String {
    "Wird gesendet, sobald Lumi in „\(shortTitle(other.title, limit: 28))“ fertig ist"
  }

  // MARK: - Löschen

  struct DeleteText: Equatable {
    var title: String
    var intro: String
    var removes: [String]
    var running: String?
    var keeps: String
    var confirm: String
    /// Beim Löschen aller Chats: dieses Wort muss getippt werden.
    var typeWord: String?
  }

  static let confirmWord = "löschen"

  static func deleteText(_ t: ChatThread, backupDays: Int, vaultOn: Bool) -> DeleteText {
    let n = t.messageCount
    var removes = ["\(n == 1 ? "die eine Nachricht" : "alle \(n) Nachrichten") und die Dokumente dieses Chats",
                   "Treffer in der Suche und in „frühere Gespräche“"]
    if vaultOn { removes.append("den Abschnitt dieses Chats in der Gesprächs-Zusammenfassung im Vault (Lumi/Gespräche)") }
    let running = t.activity == .answering || t.activity == .waitingForYou || t.activity == .queued
    return DeleteText(
      title: "„\(shortTitle(t.title, limit: 40))“ für immer löschen?",
      intro: "Das lässt sich nicht rückgängig machen. Lumi entfernt:",
      removes: removes,
      running: running ? "Lumi antwortet hier gerade. Die Antwort wird abgebrochen." : nil,
      keeps: keepsText(backupDays: backupDays),
      confirm: running ? "Abbrechen und für immer löschen" : "Für immer löschen",
      typeWord: nil)
  }

  static func deleteAllText(count: Int, messages: Int, backupDays: Int, vaultOn: Bool) -> DeleteText {
    let chats = count == 1 ? "1 Chat" : "\(count) Chats"
    var intro = "\(messages == 1 ? "Eine Nachricht" : "\(messages) Nachrichten") und alle Dokumente der Chats, auch aus der Suche"
    if vaultOn { intro += " und den Gesprächs-Zusammenfassungen (Lumi/Gespräche)" }
    intro += ". Der Hauptchat wird geleert."
    return DeleteText(
      title: "Alle \(chats) für immer löschen?",
      intro: intro,
      removes: [],
      running: nil,
      keeps: keepsText(backupDays: backupDays),
      confirm: "Alle für immer löschen",
      typeWord: confirmWord)
  }

  /// Was bleibt – ehrlich: Notizen, Vault, Protokoll, Sicherungen, eigene Exporte.
  static func keepsText(backupDays: Int) -> String {
    let days = max(1, backupDays)
    return "Bleibt: angelegte Aufgaben und Notizen, ins Vault gesicherte Chats und Dokumente, das Protokoll ausgeführter Aktionen und Kopien, die du selbst exportiert hast. In den automatischen Sicherungen steht der Chat noch bis zu \(days) \(days == 1 ? "Tag" : "Tage"); Lumi schreibt sie nicht um."
  }

  /// Erst nach dem Löschen bekannt: Ablaufdatum, alte Dateien, Vault-Problem. Leer = nichts Besonderes zu sagen.
  static func resultLines(_ r: ChatDeleteReport) -> [String] {
    var lines: [String] = []
    if let e = r.backupsExpireAt, !e.isEmpty {
      lines.append("In den automatischen Sicherungen steht der Chat noch, bis die ältesten ausgetauscht werden (\(expiryText(e))).")
    }
    if r.unmarkedSummaryFiles > 0 {
      let n = r.unmarkedSummaryFiles
      lines.append("\(n == 1 ? "Eine alte Gesprächsdatei" : "\(n) alte Gesprächsdateien") in Lumi/Gespräche stammt aus der Zeit vor den Chats und ließ sich keinem Chat zuordnen. \(n == 1 ? "Sie bleibt" : "Sie bleiben") liegen; du kannst \(n == 1 ? "sie" : "sie") im Vault selbst löschen.")
    }
    if let p = r.vaultProblem, !p.isEmpty { lines.append(p) }
    return lines
  }

  /// Der Chat ist weg, es gibt aber etwas zu sagen: Dialog statt kurzem Hinweis.
  static func needsResult(_ r: ChatDeleteReport) -> Bool { !resultLines(r).isEmpty }

  static func deletedToast(title: String) -> String { "„\(shortTitle(title, limit: 36))“ ist gelöscht" }
  static func clearedToast() -> String { "Hauptchat geleert" }

  // MARK: - Aufbewahrung (Einstellungen)

  /// Werte von `chatHistoryDays`: -1 = Aus, 0 = Immer.
  static let retention: [(id: Int, title: String)] = [(-1, "Aus"), (7, "7 Tage"), (30, "30 Tage"), (90, "90 Tage"), (0, "Immer")]

  static func retentionHint(_ days: Int) -> String {
    days == -1
      ? "Aus: Chats verschwinden beim Beenden von Lumi. Nur der Hauptchat bleibt bis dahin."
      : "Chats ohne neue Nachricht werden nach dieser Zeit gelöscht, einmal am Tag. Gezählt wird ab der letzten Nachricht, nicht je Nachricht."
  }

  static func deleteAllHint(chats: Int, messages: Int) -> String {
    "\(chats) \(chats == 1 ? "Chat" : "Chats"), \(messages) \(messages == 1 ? "Nachricht" : "Nachrichten"). Der Hauptchat wird geleert. Was im Vault oder in Notizen liegt, bleibt."
  }

  // MARK: - Suche im Verlauf

  struct SearchGroups: Equatable {
    var titles: [ChatThreadHit]
    var messages: [ChatThreadHit]
  }

  static func groups(_ hits: [ChatThreadHit]) -> SearchGroups {
    SearchGroups(titles: hits.filter(\.inTitle), messages: hits.filter { !$0.inTitle })
  }

  /// Teile eines Textes, damit die Treffer-Wörter hervorgehoben werden können (ohne Akzente und Groß/Klein wie die Suche selbst).
  static func marked(_ text: String, query: String) -> [(text: String, hit: Bool)] {
    let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    var ranges: [Range<String.Index>] = []
    for w in words {
      var from = text.startIndex
      while from < text.endIndex, let r = text.range(of: w, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex) {
        ranges.append(r); from = r.upperBound
      }
    }
    ranges.sort { $0.lowerBound < $1.lowerBound }
    var merged: [Range<String.Index>] = []
    for r in ranges {
      if let last = merged.last, r.lowerBound <= last.upperBound { merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, r.upperBound) } else { merged.append(r) }
    }
    var out: [(String, Bool)] = []
    var at = text.startIndex
    for r in merged {
      if at < r.lowerBound { out.append((String(text[at..<r.lowerBound]), false)) }
      out.append((String(text[r]), true)); at = r.upperBound
    }
    if at < text.endIndex { out.append((String(text[at...]), false)) }
    return out
  }

  // MARK: - Datum ohne Formatierer (fest in Prüfungen)

  private static let months = ["Jan.", "Feb.", "März", "Apr.", "Mai", "Juni", "Juli", "Aug.", "Sep.", "Okt.", "Nov.", "Dez."]

  private static func datePart(_ iso: String) -> String { String(iso.prefix(10)) }

  private static func timePart(_ iso: String) -> String {
    guard let t = iso.split(separator: "T").dropFirst().first else { return "" }
    return String(t.prefix(5))
  }

  private static func shortDate(_ iso: String) -> String {
    let p = datePart(iso).split(separator: "-")
    return p.count == 3 ? "\(p[2]).\(p[1])." : ""
  }

  private static func dayNumber(_ iso: String) -> Int? { MailLogic.dayNumber(iso) }

  /// Tage von `date` bis `now` (0 = heute, 1 = gestern).
  static func dayDiff(_ date: String, now: String) -> Int? {
    guard let d = dayNumber(date), let n = dayNumber(now) else { return nil }
    return n - d
  }

  private static func weekdayShort(_ day: Int) -> String {
    ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"][(day + 1) % 7]
  }
}
