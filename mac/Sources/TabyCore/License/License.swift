// Lizenz: 14 Tage Testphase, danach sanft (nichts wird gesperrt). Ein Lizenzschlüssel ist offline prüfbar:
// "<base64 JSON {email,name,issued,edition}>.<base64 Ed25519-Signatur über genau diese JSON-Bytes>".
// Ausgestellt mit mac/scripts/license-issue.swift; keine Netzprüfung, keine Telemetrie.
import CryptoKit
import Foundation

/// Alle Produktwerte an einer Stelle.
public enum LicenseConfig {
  public static let trialDays = 14
  /// PLATZHALTER: nach `swift scripts/license-keygen.swift` durch den ausgegebenen öffentlichen Schlüssel ersetzen.
  /// Solange das ein Platzhalter ist, gilt jeder Schlüssel als ungültig (die App bleibt in Testphase bzw. sanftem Hinweis).
  public static let publicKey = "REPLACE_WITH_LICENSE_PUBLIC_KEY"
  /// PLATZHALTER: Kauf-Adresse.
  public static let buyURL = "https://example.com/lumi-kaufen"
  /// Schlüsselbund-Konto (Dienst: `KeychainApiKeyStore.defaultService`).
  public static let keychainAccount = "license-key"
  /// Schlüsselbund-Konto für das früheste Startdatum der Testphase.
  public static let trialStartAccount = "trial-started-on"
  public static let trialOverHint = "Testphase vorbei – Lumi kaufen oder Lizenz eintragen"
}

public enum LicenseState: Equatable, Sendable {
  case trial(daysLeft: Int)
  case trialOver
  case licensed(name: String, email: String)
}

public struct LicensePayload: Codable, Equatable, Sendable {
  public var email: String
  public var name: String
  public var issued: String
  public var edition: String
  public init(email: String, name: String, issued: String, edition: String) {
    self.email = email; self.name = name; self.issued = issued; self.edition = edition
  }
}

public enum LicenseRules {
  public static let invalidMessage = "Der Lizenzschlüssel ist ungültig oder gehört nicht zu Lumi."

  /// Prüft Aufbau und Signatur. Fehler tragen die deutsche Meldung.
  public static func validate(key: String, publicKey: String) -> Result<LicensePayload, LicenseError> {
    let parts = key.filter { !$0.isWhitespace }.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 2, let payload = Data(base64Encoded: String(parts[0])),
          let sig = Data(base64Encoded: String(parts[1])),
          let keyData = Data(base64Encoded: publicKey),
          let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
          pub.isValidSignature(sig, for: payload),
          let info = try? JSONDecoder().decode(LicensePayload.self, from: payload)
    else { return .failure(LicenseError(message: invalidMessage)) }
    return .success(info)
  }

  /// Rein und mit eingespeister Uhr. Ungültiger Schlüssel zählt wie keiner.
  public static func state(trialStartedOn: String, today: String, key: String?, publicKey: String) -> LicenseState {
    if let key, !key.isEmpty, case .success(let p) = validate(key: key, publicKey: publicKey) {
      return .licensed(name: p.name, email: p.email)
    }
    // Nicht gestartet (oder unlesbar): die Testphase beginnt heute.
    guard let start = dayNumber(trialStartedOn), let now = dayNumber(today) else { return .trial(daysLeft: LicenseConfig.trialDays) }
    let left = LicenseConfig.trialDays - max(0, now - start)
    return left > 0 ? .trial(daysLeft: left) : .trialOver
  }

  /// Frühestes gültiges Startdatum; leer nur, wenn keines gültig ist. Ein gesetztes Datum wird so nie wieder geleert oder verschoben.
  public static func earliestStart(_ dates: [String]) -> String {
    dates.filter { dayNumber($0) != nil }.min() ?? ""
  }

  /// Ob die leise Zeile in Heute gilt: Testphase vorbei und heute noch nicht weggeklickt.
  public static func showsHint(_ state: LicenseState, dismissedOn: String, today: String) -> Bool {
    state == .trialOver && dismissedOn != today
  }

  public static func statusText(_ state: LicenseState) -> String {
    switch state {
    case .trial(let d): "Testphase: noch \(d) \(d == 1 ? "Tag" : "Tage")"
    case .trialOver: "Testphase vorbei – alles läuft weiter"
    case .licensed(let name, _): "Lizenziert für \(name)"
    }
  }

  /// Tage seit 1970-01-01 für "yyyy-MM-dd" (nil bei ungültigem Datum).
  static func dayNumber(_ text: String) -> Int? {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
    guard text.count == 10, let d = f.date(from: text) else { return nil }
    return Int((d.timeIntervalSince1970 / 86400).rounded())
  }
}

public struct LicenseError: Error, Equatable, Sendable {
  public let message: String
}
