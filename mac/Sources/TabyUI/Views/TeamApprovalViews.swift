// Agententeam, Stufe 2: ruhige Zeile „Im Dashboard wartet etwas auf dich“ mit den offenen Freigaben und Rückfragen.
// Entschieden wird nie hier: Knöpfe legen die Bestätigungskarte (voller Text) in der Notch an. Texte der Agenten sind Text von außen.
import SwiftUI
import TabyCore

enum TeamApprovalLogic {
  static let title = "Im Dashboard wartet etwas auf dich"

  /// Die Verbindung ist aktiv und es gibt offene Einträge.
  static func visible(_ state: AppState?) -> Bool {
    guard let state else { return false }
    return !state.settings.connections.agentTeamURL.trimmingCharacters(in: .whitespaces).isEmpty && !state.teamApprovals.isEmpty
  }

  static func count(_ n: Int) -> String { "\(title) · \(n)" }

  static func kind(_ a: TeamApproval) -> String { a.isQuestion ? "Rückfrage" : "Zum Versenden" }

  struct Actions: Equatable {
    var approve: Bool
    var choices: [TeamApprovalOption]
    var reject: Bool
    /// Mehr als Ablehnen geht nicht: die Zeile verweist ins Dashboard.
    var dashboardHint: Bool
  }

  static func actions(_ a: TeamApproval, decideAll: Bool) -> Actions {
    let approve = TeamApprovalPolicy.canApprove(a, decideAll: decideAll)
    let choices = TeamApprovalPolicy.choices(a, decideAll: decideAll)
    return Actions(approve: approve, choices: choices, reject: TeamApprovalPolicy.canReject(a), dashboardHint: !approve && choices.isEmpty)
  }

  /// Höhe der zugeklappten Zeile, damit die Aufgabenliste darunter Platz behält.
  static let rowHeight: CGFloat = 26
  static let openHeight: CGFloat = 360
  static let unscrolled = 3
}

struct TeamApprovalsRow: View {
  @Binding var open: Bool
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  @State private var note: String?

  private var approvals: [TeamApproval] { model.state?.teamApprovals ?? [] }
  private var decideAll: Bool { model.state?.settings.connections.agentTeamDecideAll ?? false }

  var body: some View {
    if TeamApprovalLogic.visible(model.state) {
      VStack(alignment: .leading, spacing: 8) {
        Button {
          open.toggle()
          // Beim Aufklappen frisch holen: Text und Prüfsumme müssen zur Karte passen.
          if open, !snapshot { Task { _ = await model.services.teamApprovals(); await model.refresh() } }
        } label: {
          HStack(spacing: 6) {
            RuhigMeta(text: TeamApprovalLogic.count(approvals.count), dot: .warn, tone: Theme.secondary)
            Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.tertiary)
            Spacer(minLength: 0)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TeamApprovalLogic.count(approvals.count))
        if open {
          // Bis zu 3 Einträge stehen ohne Scrollen da; mehr scrollt.
          if approvals.count <= TeamApprovalLogic.unscrolled {
            VStack(alignment: .leading, spacing: 14) { ForEach(approvals) { entry($0) } }
          } else {
            CappedScroll(maxHeight: TeamApprovalLogic.openHeight) {
              VStack(alignment: .leading, spacing: 14) { ForEach(approvals) { entry($0) } }
            }
          }
          if let note { Text(note).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
        }
      }
    }
  }

  private func entry(_ a: TeamApproval) -> some View {
    let acts = TeamApprovalLogic.actions(a, decideAll: decideAll)
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Text(a.agent.isEmpty ? TeamApprovalLogic.kind(a) : "\(a.agent) · \(TeamApprovalLogic.kind(a))")
          .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
        Text("· " + TaskTeamLogic.foreignNote).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
      }
      Text(a.text).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .lineLimit(14).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        .padding(.leading, 10)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 2) }
      HStack(spacing: 8) {
        if acts.approve { Button("Freigeben …") { decide(a, "ja") }.buttonStyle(RuhigButtonStyle(primary: true)) }
        ForEach(acts.choices) { c in Button(c.label) { decide(a, c.id) }.buttonStyle(RuhigButtonStyle()).lineLimit(1) }
        if acts.reject { Button("Ablehnen …") { decide(a, "nein") }.buttonStyle(RuhigLinkStyle()) }
        if acts.dashboardHint {
          Text(TeamApprovalPolicy.dashboardHint).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        }
        Spacer(minLength: 0)
      }
    }
  }

  /// Legt nur die Karte an; gesendet wird erst nach „Bestätigen“ in der Notch.
  private func decide(_ a: TeamApproval, _ decision: String) {
    guard !snapshot else { return }
    Task {
      if case .failure(_, let e) = await model.services.teamDecide(id: a.id, checksum: a.checksum, decision: decision) { note = e }
      await model.refresh()
    }
  }
}
