// Lizenzschlüssel ausstellen: gleiches Format wie scripts/license-issue.swift und LicenseRules.validate in der App.
// "<base64 JSON {edition,email,issued,name} mit sortierten Schlüsseln>.<base64 Ed25519-Signatur über genau diese Bytes>".
import CryptoKit
import Foundation
import Security

public enum LicenseIssuer {
  /// Schlüsselbund-Eintrag des privaten Schlüssels (von scripts/license-keygen.swift angelegt).
  public static let keychainService = "lumi-license-signing-key"
  public static let keychainAccount = "Lumi"
  public static let editions = ["lifetime", "standard"]

  public enum Failure: Error, Equatable, LocalizedError {
    case missingKey
    case invalidInput(String)
    public var errorDescription: String? {
      switch self {
      case .missingKey: "Kein Lizenz-Schlüssel im Schlüsselbund. Erst scripts/license-keygen.swift ausführen (einmalig)."
      case .invalidInput(let m): m
      }
    }
  }

  /// Stellt einen Schlüssel aus. `issued` als "JJJJ-MM-TT".
  public static func issue(name: String, email: String, edition: String, issued: String,
                           key: Curve25519.Signing.PrivateKey) throws -> String {
    let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !n.isEmpty else { throw Failure.invalidInput("Der Name fehlt.") }
    guard e.contains("@"), !e.contains(" ") else { throw Failure.invalidInput("Die E-Mail-Adresse sieht nicht richtig aus.") }
    guard editions.contains(edition) else { throw Failure.invalidInput("Unbekannte Edition.") }
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]  // stabile Bytes, wie das Skript
    let payload = try enc.encode(["edition": edition, "email": e, "issued": issued, "name": n])
    return payload.base64EncodedString() + "." + (try key.signature(for: payload)).base64EncodedString()
  }

  /// Heutiges Datum lokal als "JJJJ-MM-TT".
  public static func today(_ now: Date = Date()) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
    return f.string(from: now)
  }

  /// Privater Schlüssel aus dem Schlüsselbund (macOS fragt beim ersten Mal nach dem Passwort).
  public static func loadKey() throws -> Curve25519.Signing.PrivateKey {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keychainService,
                                kSecAttrAccount as String: keychainAccount, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
    var out: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
          let raw = Data(base64Encoded: String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { throw Failure.missingKey }
    return key
  }
}
