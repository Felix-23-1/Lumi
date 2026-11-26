// Eingangsfilter: erkennt offensichtliche personenbezogene Daten in einem Text, bevor er ans Modell geht.
// Reine Regeln, kein Modell. Erkannt werden E-Mail-Adressen, Telefonnummern, IBANs (mit Prüfsumme)
// und Straßenadressen bzw. „PLZ Ort“. Der Filter warnt und kann schwärzen; er entscheidet nichts allein.
import Foundation

public struct PIIFinding: Equatable, Sendable {
  public enum Kind: String, Sendable, CaseIterable {
    case email, phone, iban, address

    /// Platzhalter beim Schwärzen.
    public var placeholder: String {
      switch self {
      case .email: "[E-MAIL]"
      case .phone: "[TELEFON]"
      case .iban: "[IBAN]"
      case .address: "[ADRESSE]"
      }
    }

    func label(count: Int) -> String {
      switch self {
      case .email: count == 1 ? "1 E-Mail-Adresse" : "\(count) E-Mail-Adressen"
      case .phone: count == 1 ? "1 Telefonnummer" : "\(count) Telefonnummern"
      case .iban: count == 1 ? "1 IBAN" : "\(count) IBANs"
      case .address: count == 1 ? "1 Adresse" : "\(count) Adressen"
      }
    }
  }

  public var kind: Kind
  /// Der gefundene Text.
  public var text: String
  /// Position im Original (UTF-16, wie `NSRange`).
  public var range: NSRange
}

public enum PIIFilter {
  private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
    // Muster sind Konstanten; ein Fehler wäre ein Programmierfehler und fiele in den Prüfungen auf.
    // swiftlint:disable:next force_try
    try! NSRegularExpression(pattern: pattern, options: options)
  }

  private static let emailRx = regex(#"[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}"#)
  private static let ibanRx = regex(#"\b[A-Z]{2}\d{2}(?:[ ]?[A-Z0-9]{4}){2,7}(?:[ ]?[A-Z0-9]{1,3})?\b"#)
  /// Kandidaten für Telefonnummern: Ziffern mit Leerzeichen, Bindestrichen, Klammern, Schrägstrichen.
  private static let phoneRx = regex(#"(?<![\w.,])(?:\+|00)?\d[\d \t\-/()]{5,}\d(?![\w])"#)
  private static let dateRx = regex(#"^\d{1,2}\.\d{1,2}\.\d{2,4}$"#)
  private static let streetRx = regex(
    #"(?:[A-ZÄÖÜ][\wäöüß.\-]+\s)?[A-ZÄÖÜ]?[\wäöüß.\-]*(?:straße|strasse|str\.|weg|allee|platz|gasse|ring|damm|ufer|chaussee)\s+\d{1,4}\s?[a-zA-Z]?\b"#,
    .caseInsensitive)
  private static let zipCityRx = regex(#"\b\d{5}\s+[A-ZÄÖÜ][a-zäöüß]{2,}(?:[\-\s][A-ZÄÖÜ][a-zäöüß]+)?"#)

  /// Alle Funde, nach Position sortiert, ohne Überschneidungen (IBAN vor Telefon, längere zuerst).
  public static func scan(_ text: String) -> [PIIFinding] {
    let ns = text as NSString
    let whole = NSRange(location: 0, length: ns.length)
    var found: [PIIFinding] = []

    func add(_ kind: PIIFinding.Kind, _ r: NSRange) {
      found.append(PIIFinding(kind: kind, text: ns.substring(with: r), range: r))
    }
    func overlaps(_ r: NSRange) -> Bool {
      found.contains { NSIntersectionRange($0.range, r).length > 0 }
    }

    for m in emailRx.matches(in: text, range: whole) { add(.email, m.range) }

    for m in ibanRx.matches(in: text, range: whole) where !overlaps(m.range) {
      if isValidIban(ns.substring(with: m.range)) { add(.iban, m.range) }
    }

    for m in streetRx.matches(in: text, range: whole) where !overlaps(m.range) {
      add(.address, m.range)
    }
    for m in zipCityRx.matches(in: text, range: whole) where !overlaps(m.range) {
      add(.address, m.range)
    }

    for m in phoneRx.matches(in: text, range: whole) where !overlaps(m.range) {
      let s = ns.substring(with: m.range).trimmingCharacters(in: .whitespaces)
      if looksLikePhone(s) { add(.phone, m.range) }
    }

    return found.sorted { $0.range.location < $1.range.location }
  }

  static func looksLikePhone(_ s: String) -> Bool {
    let digits = s.filter(\.isNumber)
    guard (7...15).contains(digits.count) else { return false }
    // Datum (12.10.2026), Dezimalzahl oder Betrag ist keine Telefonnummer.
    if dateRx.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil { return false }
    // Muss wie eine Nummer beginnen: „+49…“, „0049…“ oder Vorwahl mit führender 0.
    return s.hasPrefix("+") || s.hasPrefix("00") || s.hasPrefix("0")
  }

  /// IBAN-Prüfsumme (ISO 13616, Modulo 97). Verhindert, dass beliebige Buchstaben-Zahlen-Folgen auffallen.
  static func isValidIban(_ raw: String) -> Bool {
    let iban = raw.replacingOccurrences(of: " ", with: "").uppercased()
    guard (15...34).contains(iban.count) else { return false }
    let rearranged = iban.dropFirst(4) + iban.prefix(4)
    var remainder = 0
    for ch in rearranged {
      guard let v = ch.isNumber ? ch.wholeNumberValue : ch.asciiValue.map({ Int($0) - 55 }), v >= 0 else { return false }
      let digits = v < 10 ? 1 : 2
      remainder = (remainder * (digits == 1 ? 10 : 100) + v) % 97
    }
    return remainder == 1
  }

  /// Ersetzt alle Funde durch Platzhalter wie „[E-MAIL]“.
  public static func redact(_ text: String, findings: [PIIFinding]? = nil) -> String {
    let list = findings ?? scan(text)
    guard !list.isEmpty else { return text }
    var ns = text as NSString
    for f in list.sorted(by: { $0.range.location > $1.range.location }) {
      ns = ns.replacingCharacters(in: f.range, with: f.kind.placeholder) as NSString
    }
    return ns as String
  }

  /// „2 E-Mail-Adressen, 1 Telefonnummer“ für die Warnung.
  public static func summary(_ findings: [PIIFinding]) -> String {
    PIIFinding.Kind.allCases.compactMap { kind in
      let n = findings.filter { $0.kind == kind }.count
      return n > 0 ? kind.label(count: n) : nil
    }.joined(separator: ", ")
  }
}
