// Erzeugt das Lizenz-Schlüsselpaar (getrennt vom Update-Schlüssel). Aufruf: swift scripts/license-keygen.swift
// Der private Schlüssel geht nur in den Schlüsselbund (nie in Ausgabe oder Repo); ausgegeben wird der öffentliche.
// Ihn in TabyCore/License/License.swift als LicenseConfig.publicKey eintragen.
import CryptoKit
import Foundation

let service = ProcessInfo.processInfo.environment["LUMI_LICENSE_KEY_SERVICE"] ?? "lumi-license-signing-key"
let account = "Lumi"

func security(_ args: [String], stdin: String? = nil) -> (status: Int32, out: String) {
  let p = Process(), out = Pipe(), inp = Pipe()
  p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
  p.arguments = args; p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = inp
  do { try p.run() } catch { return (1, "") }
  inp.fileHandleForWriting.write(Data((stdin ?? "").utf8)); try? inp.fileHandleForWriting.close()
  let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
  return (p.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}

// Idempotent: ein vorhandener Schlüssel wird nie überschrieben, nur sein öffentlicher Teil ausgegeben.
let found = security(["find-generic-password", "-s", service, "-a", account, "-w"])
if found.status == 0, let raw = Data(base64Encoded: found.out), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) {
  print(key.publicKey.rawRepresentation.base64EncodedString())
  exit(0)
}
// 44 = nicht vorhanden. Alles andere (gesperrt, verweigert, unlesbarer Eintrag): nie einen neuen Schlüssel erzeugen.
guard found.status == 44 else {
  FileHandle.standardError.write(Data("Vorhandener Signierschlüssel nicht lesbar (Status \(found.status)). Abbruch, damit er nie ersetzt wird.\n".utf8)); exit(1)
}
let key = Curve25519.Signing.PrivateKey()
let added = security(["-i"], stdin: "add-generic-password -T \"\" -s \(service) -a \(account) -w \(key.rawRepresentation.base64EncodedString())\n")
guard added.status == 0 else {
  FileHandle.standardError.write(Data("Schlüssel konnte nicht im Schlüsselbund gespeichert werden.\n".utf8)); exit(1)
}
FileHandle.standardError.write(Data("Privater Schlüssel liegt im Schlüsselbund (\(service)). Sichere ihn, sonst lassen sich keine Lizenzen mehr ausstellen. Öffentlicher Schlüssel:\n".utf8))
print(key.publicKey.rawRepresentation.base64EncodedString())
