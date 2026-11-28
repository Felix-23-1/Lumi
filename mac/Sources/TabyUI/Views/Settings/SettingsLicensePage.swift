// Abschnitt „Lizenz“ in Allgemein (ohne Karten, wie die Agenten-Seite). Der Schlüssel liegt nur im Schlüsselbund.
import AppKit
import SwiftUI
import TabyCore

struct LicenseSection: View {
  @Binding var trialStartedOn: String
  @Environment(\.tabyNow) private var nowEnv
  @Environment(\.tabySnapshot) private var snapshot
  @State private var draft = ""
  @State private var key: String?
  @State private var message: String?

  private var today: String { LocalTime.datePart(NowResolver.now(nowEnv)) }
  private var state: LicenseState {
    LicenseRules.state(trialStartedOn: trialStartedOn, today: today, key: key, publicKey: LicenseConfig.publicKey)
  }
  private var store: KeychainApiKeyStore { KeychainApiKeyStore(account: LicenseConfig.keychainAccount) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("LIZENZ")
        .font(.system(size: 10, weight: .semibold)).tracking(0.6)
        .foregroundStyle(Color.white.opacity(0.35))
        .padding(.top, 22).padding(.bottom, 4)
      Text(LicenseRules.statusText(state))
        .font(.system(size: 13)).foregroundStyle(Theme.text)
      if case .licensed(_, let email) = state {
        Text(email).font(.system(size: 11.5)).foregroundStyle(Theme.tertiary)
      } else {
        HStack(spacing: 8) {
          SecureField("Lizenzschlüssel eintragen", text: $draft)
            .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.text)
            .onSubmit(save)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Capsule().fill(Theme.capsule))
          Button("Lumi kaufen") {
            if let url = URL(string: LicenseConfig.buyURL) { NSWorkspace.shared.open(url) }
          }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        }
      }
      if let message {
        Text(message).font(.system(size: 11.5)).foregroundStyle(Theme.red)
      }
    }
    .onAppear {
      if trialStartedOn.isEmpty { trialStartedOn = today }
      if !snapshot, store.hasKey() { key = try? store.get() }
    }
  }

  private func save() {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    draft = ""
    if case .failure(let e) = LicenseRules.validate(key: text, publicKey: LicenseConfig.publicKey) {
      message = e.message
      return
    }
    guard (try? store.set(text)) != nil else { message = "Nicht im Schlüsselbund gespeichert."; return }
    key = text; message = nil
  }
}
