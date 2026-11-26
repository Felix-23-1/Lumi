// Signiert Lumi-Updates mit Ed25519 (CryptoKit). Aufruf (in mac/):
//   swift scripts/update-sign.swift keygen                 public key ausgeben (Schlüssel einmal anlegen)
//   swift scripts/update-sign.swift sign <build> <commit> <datei>   gibt "<sha256> <signatur>" aus
//   swift scripts/update-sign.swift verify <build> <commit> <datei> <signatur>
//   swift scripts/update-sign.swift lock                    bestehenden Schlüssel mit leerer Vertrauensliste neu anlegen
//   swift scripts/update-sign.swift check-secret            Schlüssel von stdin prüfen (Format, öffentlicher Teil, passt zur App?)
//   swift scripts/update-sign.swift import                  Schlüssel von stdin in den Schlüsselbund legen (nur wenn er zur App passt)
// Der private Schlüssel steht nur im Schlüsselbund, nie in Argumenten, Ausgabe oder Logs.
// Mit -T "" ist keine App vertrauenswürdig: macOS fragt beim Lesen nach (kein stilles Auslesen).
// Test-Override: TABY_UPDATE_KEY_SERVICE (Standard "taby-update-signing-key").
// Die Nachricht "<build>\n<commit>\n<sha256>" muss mit UpdateSignature.message in der App übereinstimmen.
import CryptoKit
import Foundation

let env = ProcessInfo.processInfo.environment
let service = env["TABY_UPDATE_KEY_SERVICE"] ?? "taby-update-signing-key"
let account = "Taby"

func fail(_ text: String) -> Never {
  FileHandle.standardError.write(Data((text + "\n").utf8))
  exit(1)
}

/// Ruft /usr/bin/security auf. Stdin wird nur für `-i` gebraucht; stdout kommt zurück, stderr bleibt stumm.
func security(_ args: [String], stdin: String? = nil) -> (status: Int32, out: String) {
  let process = Process()
  let output = Pipe()
  let input = Pipe()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
  process.arguments = args
  process.standardOutput = output
  process.standardError = FileHandle.nullDevice
  process.standardInput = input
  do { try process.run() } catch { return (1, "") }
  input.fileHandleForWriting.write(Data((stdin ?? "").utf8))
  try? input.fileHandleForWriting.close()
  let data = output.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}

/// Gespeichertes Geheimnis (base64, nie ausgeben). nil, wenn kein Eintrag da ist.
func readStoredSecret() -> String? {
  let result = security(["find-generic-password", "-s", service, "-a", account, "-w"])
  return result.status == 0 && !result.out.isEmpty ? result.out : nil
}

/// Privater Schlüssel aus dem Schlüsselbund (nil, wenn keiner da ist).
func loadPrivateKey() -> Curve25519.Signing.PrivateKey? {
  guard let secret = readStoredSecret(), let raw = Data(base64Encoded: secret) else { return nil }
  return try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
}

/// Legt einen Eintrag mit leerer Vertrauensliste (-T "") an. Das Geheimnis geht über stdin
/// an `security -i`, nie über argv. Ob der Eintrag danach da ist, prüft der Aufrufer.
func addSecret(service: String, secret: String) -> Bool {
  security(["-i"], stdin: "add-generic-password -U -T \"\" -s \(service) -a \(account) -w \(secret)\n").status == 0
}

func hasEntry(_ service: String) -> Bool {
  security(["find-generic-password", "-s", service, "-a", account]).status == 0
}

func message(build: String, commit: String, sha: String) -> Data {
  Data("\(build)\n\(commit)\n\(sha)".utf8)
}

func sha256Hex(_ data: Data) -> String {
  SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}


// MARK: Schlüssel von stdin lesen (Format erkennen, nie ausgeben)

/// Liest den privaten Schlüssel aus rohem Text: Base64 mit 32 Byte (das Format dieses Skripts), Base64 mit 64 Byte
/// (Seed + öffentlicher Teil), oder Hex (64 bzw. 128 Zeichen). Gibt die 32 Byte Seed und eine Beschreibung zurück.
func parseSecret(_ raw: String) -> (seed: Data?, format: String) {
  var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
  text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
  text = text.filter { !$0.isWhitespace }
  if text.isEmpty { return (nil, "leer") }
  let hexChars = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
  if text.unicodeScalars.allSatisfy({ hexChars.contains($0) }), text.count == 64 || text.count == 128 {
    var bytes = Data()
    var index = text.startIndex
    while index < text.endIndex {
      let next = text.index(index, offsetBy: 2)
      guard let b = UInt8(text[index..<next], radix: 16) else { return (nil, "Hex ungültig") }
      bytes.append(b); index = next
    }
    return (bytes.prefix(32), text.count == 64 ? "Hex (32 Byte)" : "Hex (64 Byte, die ersten 32 gelten)")
  }
  var b64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
  while b64.count % 4 != 0 { b64 += "=" }
  guard let data = Data(base64Encoded: b64) else { return (nil, "weder Base64 noch Hex") }
  switch data.count {
  case 32: return (data, "Base64 (32 Byte)")
  case 64: return (data.prefix(32), "Base64 (64 Byte: Seed + öffentlicher Teil, die ersten 32 gelten)")
  default: return (nil, "Base64, aber \(data.count) Byte statt 32")
  }
}

/// Der öffentliche Schlüssel, den die App fest eingebaut hat (aus dem Quelltext gelesen).
func appPublicKey() -> String? {
  let path = "Sources/TabyCore/Integration/AppUpdates.swift"
  guard let text = try? String(contentsOfFile: path, encoding: .utf8),
        let r = text.range(of: #"updatePublicKey = "([A-Za-z0-9+/=]+)""#, options: .regularExpression) else { return nil }
  let line = String(text[r])
  return line.split(separator: "\"").dropFirst().first.map(String.init)
}

func readStdinText() -> String {
  String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { fail("Aufruf: keygen | lock | sign <build> <commit> <datei> | verify <build> <commit> <datei> <signatur>") }

switch command {
case "keygen":
  // Idempotent: vorhandenen Schlüssel nur ausgeben.
  if let existing = loadPrivateKey() {
    print(existing.publicKey.rawRepresentation.base64EncodedString())
    break
  }
  let key = Curve25519.Signing.PrivateKey()
  guard addSecret(service: service, secret: key.rawRepresentation.base64EncodedString()), hasEntry(service) else {
    fail("Der Update-Schlüssel konnte nicht im Schlüsselbund gespeichert werden.")
  }
  FileHandle.standardError.write(Data("Schlüssel im Schlüsselbund angelegt (ohne vertrauenswürdige App). Schlüssel sichern, sonst können keine Updates mehr signiert werden.\n".utf8))
  print(key.publicKey.rawRepresentation.base64EncodedString())

case "check-secret":
  let (seed, format) = parseSecret(readStdinText())
  print("Format: \(format)")
  guard let seed, let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: seed) else {
    print("Das ist kein brauchbarer privater Schlüssel.")
    exit(1)
  }
  let pub = key.publicKey.rawRepresentation.base64EncodedString()
  print("Öffentlicher Schlüssel daraus: \(pub)")
  if let app = appPublicKey() {
    print(pub == app ? "Passt zur App: JA – das ist der richtige, alte Schlüssel." : "Passt zur App: NEIN – ein anderer Schlüssel als der in der App.")
    exit(pub == app ? 0 : 3)
  }
  print("Hinweis: Die App-Datei wurde nicht gefunden (Aufruf aus dem Ordner mac/ nötig).")

case "import":
  let (seed, format) = parseSecret(readStdinText())
  guard let seed, let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: seed) else {
    fail("Das ist kein brauchbarer privater Schlüssel (\(format)). Nichts gespeichert.")
  }
  let pub = key.publicKey.rawRepresentation.base64EncodedString()
  guard let app = appPublicKey() else { fail("App-Datei nicht gefunden (Aufruf aus dem Ordner mac/ nötig). Nichts gespeichert.") }
  guard pub == app else {
    fail("Der Schlüssel gehört nicht zur App (öffentlicher Teil \(pub)). Nichts gespeichert.")
  }
  guard service.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
    fail("Ungültiger Dienstname (TABY_UPDATE_KEY_SERVICE). Nichts gespeichert.")
  }
  // Neu anlegen statt -U, damit die leere Vertrauensliste (-T "") sicher gilt. Erst eine Kopie unter
  // Hilfsnamen, dann den alten Eintrag ersetzen – so ist nie gar kein Schlüssel im Schlüsselbund.
  let secret = seed.base64EncodedString()
  let copy = service + ".import-tmp"
  guard addSecret(service: copy, secret: secret), hasEntry(copy) else {
    fail("Konnte den Schlüssel nicht im Schlüsselbund speichern. Der bisherige Eintrag ist unverändert.")
  }
  _ = security(["delete-generic-password", "-s", service, "-a", account])
  guard addSecret(service: service, secret: secret), hasEntry(service) else {
    fail("Speichern fehlgeschlagen. Der Schlüssel liegt noch unter „\(copy)“ im Schlüsselbund.")
  }
  _ = security(["delete-generic-password", "-s", copy, "-a", account])
  print("Schlüssel (\(format)) im Schlüsselbund gespeichert, mit leerer Vertrauensliste. Er passt zur App.")

case "lock":
  // Bestehenden Eintrag neu anlegen, ohne dass eine App ihn still lesen kann. Reihenfolge:
  // Kopie unter Hilfsnamen, Original löschen, mit -T "" neu anlegen, Kopie entfernen.
  // Der Wert bleibt nur im Speicher und wird nie ausgegeben.
  guard let secret = readStoredSecret(), Data(base64Encoded: secret) != nil else {
    fail("Kein Update-Schlüssel zum Sperren gefunden.")
  }
  let copy = service + ".lock-tmp"
  guard addSecret(service: copy, secret: secret), hasEntry(copy) else {
    fail("Sperren abgebrochen: Kopie konnte nicht angelegt werden. Der Schlüssel ist unverändert.")
  }
  _ = security(["delete-generic-password", "-s", service, "-a", account])
  guard addSecret(service: service, secret: secret), hasEntry(service) else {
    fail("Sperren fehlgeschlagen. Die Kopie liegt noch unter „\(copy)“ im Schlüsselbund und muss von Hand zurückbenannt werden.")
  }
  _ = security(["delete-generic-password", "-s", copy, "-a", account])
  print("Update-Schlüssel gesperrt: macOS fragt jetzt bei jedem Lesen nach.")

case "sign":
  guard args.count == 4 else { fail("Aufruf: sign <build> <commit> <datei>") }
  guard let key = loadPrivateKey() else { fail("Kein Update-Schlüssel – einmal ./scripts/make-update-key.sh ausführen.") }
  // Nur mit dem Schlüssel signieren, der in der App eingebaut ist. Sonst wären Updates nie installierbar.
  guard let app = appPublicKey(), key.publicKey.rawRepresentation.base64EncodedString() == app else {
    fail("Der Schlüssel im Schlüsselbund passt nicht zur App (oder die App-Datei fehlt). Nichts signiert.")
  }
  guard let data = FileManager.default.contents(atPath: args[3]) else { fail("DMG nicht lesbar: \(args[3])") }
  let sha = sha256Hex(data)
  let signature = try! key.signature(for: message(build: args[1], commit: args[2], sha: sha))
  print("\(sha) \(signature.base64EncodedString())")

case "verify":
  guard args.count == 5 else { fail("Aufruf: verify <build> <commit> <datei> <signatur>") }
  guard let key = loadPrivateKey() else { fail("Kein Update-Schlüssel – einmal ./scripts/make-update-key.sh ausführen.") }
  guard let data = FileManager.default.contents(atPath: args[3]), let sig = Data(base64Encoded: args[4]) else {
    fail("Ungültige Datei oder Signatur")
  }
  let ok = key.publicKey.isValidSignature(sig, for: message(build: args[1], commit: args[2], sha: sha256Hex(data)))
  print(ok ? "OK: Signatur gültig" : "FEHLER: Signatur ungültig")
  exit(ok ? 0 : 1)

default:
  fail("Unbekannter Befehl: \(command)")
}
