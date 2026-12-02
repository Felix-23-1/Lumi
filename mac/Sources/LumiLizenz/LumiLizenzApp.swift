// Kleines Programm für den Besitzer: Lizenzschlüssel ausstellen, ohne Terminal.
// Läuft nur dort, wo der private Schlüssel im Schlüsselbund liegt. Bauen: scripts/license-app.sh.
import AppKit
import LumiLicenseKit
import SwiftUI

@main
struct LumiLizenzApp: App {
  var body: some Scene {
    WindowGroup("Lumi Lizenz") { IssueView().frame(width: 460) }
      .windowResizability(.contentSize)
  }
}

struct IssueView: View {
  @State private var name = ""
  @State private var email = ""
  @State private var edition = "lifetime"
  @State private var result = ""
  @State private var error: String?
  @State private var copied = false

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Lizenzschlüssel ausstellen").font(.system(size: 17, weight: .semibold))
      Form {
        TextField("Name", text: $name)
        TextField("E-Mail", text: $email)
        Picker("Edition", selection: $edition) {
          Text("Lifetime (läuft nie ab)").tag("lifetime")
          Text("Standard").tag("standard")
        }
      }
      HStack {
        Button("Ausstellen") { issue() }.keyboardShortcut(.defaultAction)
        if !result.isEmpty {
          Button(copied ? "Kopiert" : "Kopieren") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result, forType: .string)
            copied = true
          }
        }
        Spacer()
      }
      if let error { Text(error).foregroundStyle(.red).font(.system(size: 12)) }
      if !result.isEmpty {
        Text(result).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
        Text("Schick diese Zeile an den Käufer. Er trägt sie in Lumi unter Einstellungen → Allgemein → Lizenz ein.")
          .font(.system(size: 12)).foregroundStyle(.secondary)
      }
    }
    .padding(20)
  }

  private func issue() {
    error = nil; result = ""; copied = false
    do {
      result = try LicenseIssuer.issue(name: name, email: email, edition: edition, issued: LicenseIssuer.today(),
                                       key: try LicenseIssuer.loadKey())
    } catch {
      self.error = error.localizedDescription
    }
  }
}
