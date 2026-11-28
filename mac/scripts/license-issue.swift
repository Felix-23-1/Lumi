// Stellt einen Lizenzschlüssel aus. Aufruf: swift scripts/license-issue.swift "<Name>" "<E-Mail>" [Edition]
// Liest den privaten Schlüssel aus dem Schlüsselbund (license-keygen.swift) und gibt den Schlüssel aus.
import CryptoKit
import Foundation

let service = ProcessInfo.processInfo.environment["LUMI_LICENSE_KEY_SERVICE"] ?? "lumi-license-signing-key"
let args = Array(CommandLine.arguments.dropFirst())
func fail(_ t: String) -> Never { FileHandle.standardError.write(Data((t + "\n").utf8)); exit(1) }
guard args.count >= 2 else { fail("Aufruf: license-issue.swift \"<Name>\" \"<E-Mail>\" [Edition]") }

let p = Process(), out = Pipe()
p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
p.arguments = ["find-generic-password", "-s", service, "-a", "Lumi", "-w"]
p.standardOutput = out; p.standardError = FileHandle.nullDevice
do { try p.run() } catch { fail("security nicht startbar") }
let secret = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
p.waitUntilExit()
guard p.terminationStatus == 0, let raw = Data(base64Encoded: secret),
      let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
else { fail("Kein Lizenz-Schlüssel im Schlüsselbund – erst license-keygen.swift ausführen.") }

let f = DateFormatter()
f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
// Feldnamen und -reihenfolge wie LicensePayload in der App; sortedKeys macht die Bytes stabil.
let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
let payload = try! enc.encode(["email": args[1], "name": args[0], "issued": f.string(from: Date()), "edition": args.count > 2 ? args[2] : "standard"])
let sig = try! key.signature(for: payload)
print(payload.base64EncodedString() + "." + sig.base64EncodedString())
