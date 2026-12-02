import CryptoKit
import Foundation
import LumiLicenseKit

enum LicenseChecks {
  private static func issue(_ owner: Curve25519.Signing.PrivateKey, name: String = "Anna", email: String = "a@b.de") throws -> String {
    let payload = try JSONEncoder().encode(LicensePayload(email: email, name: name, issued: "2026-11-01", edition: "standard"))
    return payload.base64EncodedString() + "." + (try owner.signature(for: payload)).base64EncodedString()
  }

  @MainActor static var cases: [CheckCase] {
    let owner = Curve25519.Signing.PrivateKey()
    let pub = owner.publicKey.rawRepresentation.base64EncodedString()
    func state(_ start: String, _ today: String, key: String? = nil, pub: String = pub) -> LicenseState {
      LicenseRules.state(trialStartedOn: start, today: today, key: key, publicKey: pub)
    }
    return [
      CheckCase("Lizenz-Programm: Schlüssel-Datei wird gelesen, Müll und leere Datei abgelehnt") {
        let k = Curve25519.Signing.PrivateKey()
        let line = k.rawRepresentation.base64EncodedString() + "\n"
        try expectEqual(LicenseIssuer.parseKey(line)?.publicKey.rawRepresentation, k.publicKey.rawRepresentation)
        try expectEqual(LicenseIssuer.parseKey("kein schluessel") == nil, true)
        try expectEqual(LicenseIssuer.parseKey("") == nil, true)
      },
      CheckCase("Lizenz-Programm: ausgestellter Schlüssel wird von der App angenommen, falsche Eingaben abgelehnt") {
        let k = try LicenseIssuer.issue(name: " Felix ", email: "f@x.de", edition: "lifetime", issued: "2026-12-02", key: owner)
        guard case .success(let p) = LicenseRules.validate(key: k, publicKey: pub) else { try expect(false, "App lehnt ab"); return }
        try expectEqual(p, LicensePayload(email: "f@x.de", name: "Felix", issued: "2026-12-02", edition: "lifetime"))
        let other = Curve25519.Signing.PrivateKey()
        let foreign = try LicenseIssuer.issue(name: "A", email: "a@b.de", edition: "standard", issued: "2026-12-02", key: other)
        if case .success = LicenseRules.validate(key: foreign, publicKey: pub) { try expect(false, "fremder Schlüssel angenommen") }
        for (n, e, ed) in [("", "a@b.de", "lifetime"), ("A", "kein-at", "lifetime"), ("A", "a@b.de", "gold")] {
          var failed = false
          do { _ = try LicenseIssuer.issue(name: n, email: e, edition: ed, issued: "2026-12-02", key: owner) } catch { failed = true }
          try expect(failed, "abgelehnt: \(n) \(e) \(ed)")
        }
      },
      CheckCase("Lizenz: Testtage zählen über Monats- und Jahreswechsel, 14 Tage dann vorbei") {
        try expectEqual(state("2026-12-25", "2026-12-25"), .trial(daysLeft: 14))
        try expectEqual(state("2026-12-25", "2027-01-03"), .trial(daysLeft: 5))
        try expectEqual(state("2026-02-20", "2026-03-01"), .trial(daysLeft: 5))
        try expectEqual(state("2026-12-25", "2027-01-07"), .trial(daysLeft: 1))
        try expectEqual(state("2026-12-25", "2027-01-08"), .trialOver)
      },
      CheckCase("Lizenz: Startdatum nie leer oder später") {
        try expectEqual(LicenseRules.earliestStart(["", "2026-05-02", "2026-04-01"]), "2026-04-01", "frühester gewinnt")
        try expectEqual(LicenseRules.earliestStart(["", "kaputt"]), "", "nichts Gültiges bleibt leer")
      },
      CheckCase("Lizenz: nicht gestartet oder Uhr zurückgestellt gibt volle Testphase") {
        try expectEqual(state("", "2026-11-28"), .trial(daysLeft: 14))
        try expectEqual(state("2026-12-01", "2026-11-28"), .trial(daysLeft: 14))
      },
      CheckCase("Lizenz: gültiger Schlüssel, auch nach der Testphase") {
        let key = try issue(owner)
        try expectEqual(state("2026-01-01", "2026-11-28", key: key), .licensed(name: "Anna", email: "a@b.de"))
      },
      CheckCase("Lizenz: manipulierter oder fremder Schlüssel gilt als ungültig, mit Meldung") {
        let key = try issue(owner)
        let parts = key.split(separator: ".").map(String.init)
        let forged = try JSONEncoder().encode(LicensePayload(email: "x@y.de", name: "Eve", issued: "2026-11-01", edition: "standard"))
        let tampered = forged.base64EncodedString() + "." + parts[1]
        let stranger = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        for (k, p) in [(tampered, pub), (key, stranger), ("müll", pub), ("", pub), (key, LicenseConfig.publicKey)] {
          try expectEqual(LicenseRules.validate(key: k, publicKey: p), .failure(LicenseError(message: LicenseRules.invalidMessage)))
          try expectEqual(state("2026-01-01", "2026-11-28", key: k, pub: p), .trialOver)
        }
      },
      CheckCase("Lizenz: sanft – nach der Testphase nur ein Hinweis, einmal am Tag") {
        let over = state("2026-01-01", "2026-11-28")
        try expectEqual(over, .trialOver)
        try expect(LicenseRules.showsHint(over, dismissedOn: "", today: "2026-11-28"))
        try expect(!LicenseRules.showsHint(over, dismissedOn: "2026-11-28", today: "2026-11-28"))
        try expect(LicenseRules.showsHint(over, dismissedOn: "2026-11-28", today: "2026-11-29"))
        try expect(!LicenseRules.showsHint(.trial(daysLeft: 3), dismissedOn: "", today: "2026-11-28"))
        try expectEqual(LicenseRules.statusText(.trial(daysLeft: 9)), "Testphase: noch 9 Tage")
      },
    ]
  }
}
