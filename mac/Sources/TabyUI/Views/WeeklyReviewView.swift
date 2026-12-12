// Wochenplanung (Paket 4): Rückblick auf die Woche (Fokus, erledigt, Termine,
// Habits, Ziele von damals) und drei Ziele für die nächste Woche. Die Hülle
// zeigt diese Karte, solange `state.weeklyReviewPrompt` gesetzt ist.
import SwiftUI
import TabyCore

struct WeeklyReviewView: View {
  let review: WeeklyReview
  /// „‚Angebot‘ dauert bei dir meist 40 statt 25 Min.“ (gelernt aus Fokus-Sitzungen); nil = nichts Auffälliges.
  var learned: String?
  @EnvironmentObject private var model: AppModel
  @State private var goals = ["", "", ""]
  @State private var busy = false
  @State private var loadedLearned: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      // Der Titel „Wochenplanung“ steht schon in der Kopfzeile: hier nur die Zusammenfassung.
      Text("seit \(GermanDate.short(review.weekStart)) · \(DurationText.hm(review.focusMinutes)) Fokus · \(review.tasksDone) erledigt · \(review.events) Termine")
        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if let sentence = learned ?? loadedLearned {
        Text(sentence)
          .font(.system(size: 13)).foregroundStyle(Theme.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      CappedScroll(maxHeight: 270) {
        VStack(alignment: .leading, spacing: 14) {
          if !review.goals.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
              RuhigCap(text: "Ziele dieser Woche", count: review.goals.count)
              ForEach(review.goals) { g in
                RuhigRow(minHeight: 34) {
                  RuhigDot(kind: g.done ? .accent : .off)
                  Text(g.text)
                    .font(.system(size: 13))
                    .foregroundStyle(g.done ? Theme.tertiary : Theme.text)
                    .lineLimit(1)
                  Spacer(minLength: 0)
                  if g.done { RuhigMeta(text: "Erledigt") }
                }
              }
            }
          }
          VStack(alignment: .leading, spacing: 6) {
            RuhigCap(text: "Ziele für nächste Woche")
            ForEach(0..<3, id: \.self) { i in
              RuhigField(placeholder: "Ziel \(i + 1)", text: $goals[i], icon: "target", showsReturn: i == 2)
            }
          }
        }
      }
      HStack(spacing: 8) {
        Button("Diese Woche nicht") { answer(.skip) }
          .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        Spacer(minLength: 0)
        Button("Später") { answer(.later) }
          .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button("Speichern") { answer(.save(WeeklyLogic.goals(goals))) }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          .keyboardShortcut(.return, modifiers: [])
      }
      .disabled(busy)
    }
    .tabyCard(padding: 14)
    .tabyPage()
    .onAppear { loadedLearned = (model.services as? CoreServices)?.learnedDurationSentence() }
  }

  private func answer(_ a: WeeklyReviewAnswer) {
    busy = true
    Task {
      await model.services.answerWeeklyReview(a)
      if case .save = a { model.react(.celebrate) }
      await model.refresh()
      busy = false
    }
  }
}
