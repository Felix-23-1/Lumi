// H5: Tagesstart endet mit einem Plan, Feierabend mit einem Morgen. Nur Ruhig-Bausteine; gerechnet wird in
// `DayProposal` (Code, ohne Modell). Übernehmen läuft über planTasks bzw. updateTask.
import SwiftUI
import TabyCore

/// „So würde ich den Tag legen“ unter dem Briefing.
struct PlanProposalCard: View {
  let proposal: DayProposal.Today
  let onChange: () -> Void
  @EnvironmentObject private var model: AppModel
  @State private var busy = false
  @State private var error: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      RuhigCap(text: "So würde ich den Tag legen", count: proposal.blocks.count)
      ForEach(proposal.blocks) { b in
        RuhigRow(minHeight: 34) {
          Text(PlanLogic.timeRange(b)).font(.system(size: 12)).foregroundStyle(Theme.secondary).monospacedDigit()
            .frame(width: 98, alignment: .leading)
          Text(b.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
          Spacer(minLength: 0)
        }
      }
      HStack(spacing: 14) {
        Spacer(minLength: 0)
        Button("Ändern", action: onChange).buttonStyle(RuhigLinkStyle(muted: true))
        Button("Übernehmen") { apply() }.buttonStyle(RuhigLinkStyle())
      }
      .padding(.top, 4).disabled(busy)
      if let error { Text(error).font(.system(size: 12)).foregroundStyle(Theme.red) }
    }
  }

  private func apply() {
    busy = true
    Task {
      if case .failure(_, let msg) = await model.services.planTasks(proposal.items) { error = msg } else { error = nil }
      await model.refresh()
      busy = false
    }
  }
}

/// Konflikt mit einem eigenen Block: ein Knopf legt ihn in die nächste freie Lücke.
struct PlanConflictFixRow: View {
  let fix: DayProposal.Fix
  @EnvironmentObject private var model: AppModel
  @State private var busy = false

  var body: some View {
    RuhigRow(minHeight: 34) {
      Text("„\(fix.block.title)“ liegt über „\(fix.withTitle)“").font(.system(size: 13))
        .foregroundStyle(Theme.text).lineLimit(1)
      Spacer(minLength: 4)
      Button("auf \(fix.newStart) legen") {
        busy = true
        Task { _ = await model.services.planTasks(fix.items); await model.refresh(); busy = false }
      }
      .buttonStyle(RuhigLinkStyle()).disabled(busy)
      .accessibilityLabel("\(fix.block.title) auf \(fix.newStart) legen")
    }
  }
}

/// Feierabend: „Morgen um 09:00 einplanen?“ für das Liegengebliebene.
struct MorningProposalCard: View {
  let morning: DayProposal.Morning
  let onDone: () -> Void
  @EnvironmentObject private var model: AppModel
  @State private var busy = false

  private var summary: String {
    let first = morning.blocks.first.map { GermanDate.time($0.start) ?? "" } ?? ""
    return morning.blocks.count == 1 ? "Morgen um \(first) einplanen?" : "Morgen ab \(first) einplanen?"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      RuhigCap(text: summary)
      ForEach(morning.blocks) { b in
        RuhigRow(minHeight: 30) {
          Text(PlanLogic.timeRange(b)).font(.system(size: 12)).foregroundStyle(Theme.secondary).monospacedDigit()
            .frame(width: 98, alignment: .leading)
          Text(b.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
          Spacer(minLength: 0)
        }
      }
      HStack {
        Spacer(minLength: 0)
        Button("Übernehmen") { apply() }.buttonStyle(RuhigLinkStyle()).disabled(busy)
      }
      .padding(.top, 4)
    }
  }

  private func apply() {
    busy = true
    Task {
      for (id, due) in morning.due.sorted(by: { $0.key < $1.key }) {
        _ = await model.services.updateTask(id, TaskPatch(due: due))
      }
      await model.refresh()
      busy = false
      onDone()
    }
  }
}
