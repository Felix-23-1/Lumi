// Agententeam an einer Aufgabe: Aktion „An das Agententeam“, Blatt mit bearbeitbarem Text, Status und Antwort vom Team.
// Gesendet wird nie hier: „Senden“ legt die Bestätigungskarte an (wie im Chat). Antworten sind Text von außen.
import SwiftUI
import TabyCore

enum TaskTeamLogic {
  static let foreignNote = "Text von außen"
  static let waitingForCard = "Der Auftrag wartet auf deine Bestätigung in der Notch."

  /// Die Verbindung ist aktiv: eine Adresse ist eingetragen (der Kern prüft beim Senden Adresse und Schlüssel).
  static func isActive(_ state: AppState?) -> Bool {
    !(state?.settings.connections.agentTeamURL.trimmingCharacters(in: .whitespaces).isEmpty ?? true)
  }

  /// Der neueste Auftrag dieser Aufgabe.
  static func job(for task: TabyTask, in state: AppState?) -> TeamJob? {
    state?.teamJobs.first { $0.taskId == task.id }
  }

  /// Vorbefüllter Auftragstext: Titel und Notizen der Aufgabe (bearbeitbar), höchstens 4000 Zeichen.
  static func draft(for task: TabyTask) -> String {
    let notes = task.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return String((notes.isEmpty ? task.title : task.title + "\n\n" + notes).prefix(4000))
  }

  static func status(_ job: TeamJob) -> (text: String, dot: RuhigDot.Kind) {
    switch job.status {
    case .sent: ("Beim Agententeam: gesendet", .accent)
    case .waiting: ("Beim Agententeam: wartet", .warn)
    case .done: ("Beim Agententeam: erledigt", .accent)
    case .rejected: ("Beim Agententeam: nicht erledigt", .warn)
    case .approved: ("Beim Agententeam: Mail liegt zur Prüfung bereit", .accent)
    case .failed: ("Beim Agententeam: Senden fehlgeschlagen", .warn)
    }
  }

  static func isOpen(_ job: TeamJob) -> Bool { job.status == .sent || job.status == .waiting }
}

struct TaskTeamBlock: View {
  let task: TabyTask
  /// Text im Blatt; nil = Blatt zu.
  @Binding var draft: String?
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot
  @State private var note: String?
  @State private var sending = false

  private var active: Bool { TaskTeamLogic.isActive(model.state) }
  private var job: TeamJob? { TaskTeamLogic.job(for: task, in: model.state) }

  var body: some View {
    if active || job != nil {
      VStack(alignment: .leading, spacing: 8) {
        if let job {
          let s = TaskTeamLogic.status(job)
          RuhigMeta(text: s.text, dot: s.dot)
          if !job.question.isEmpty {
            reply("Rückfrage vom Team", job.question)
            Text("Die Rückfrage beantwortest du im Dashboard des Teams.").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
          }
          if !job.answer.isEmpty { reply("Antwort vom Team", job.answer) }
        }
        if active, !task.done {
          if draft != nil { sheet } else if job.map(TaskTeamLogic.isOpen) != true {
            Button { draft = TaskTeamLogic.draft(for: task) } label: { Label("An das Agententeam", systemImage: "person.3").lineLimit(1) }
              .buttonStyle(RuhigButtonStyle())
              .fixedSize()
              .help("Titel und Notizen als Auftrag an dein Agententeam; du bestätigst vor dem Senden")
          }
        }
        if let note { Text(note).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
      }
    }
  }

  /// Text der Agenten, klar als „von außen“ gekennzeichnet.
  private func reply(_ title: String, _ text: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 6) {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
        Text("· " + TaskTeamLogic.foreignNote).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
      }
      Text(text).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        .lineLimit(12).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        .padding(.leading, 10)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 2) }
    }
  }

  /// Das Blatt: Text bearbeiten, dann „Senden“ (macht die Bestätigungskarte).
  private var sheet: some View {
    let text = Binding(get: { draft ?? "" }, set: { draft = $0 })
    let empty = (draft ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return VStack(alignment: .leading, spacing: 8) {
      Text("Auftrag an das Agententeam").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
      Group {
        if snapshot {
          Text(draft ?? "").frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
          TextEditor(text: text).scrollContentBackground(.hidden).frame(minHeight: 90, maxHeight: 180)
        }
      }
      .font(.system(size: 13)).foregroundStyle(Theme.text)
      .padding(8)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface2))
      HStack(spacing: 8) {
        Text("Du siehst den Text noch einmal und bestätigst, bevor etwas rausgeht.")
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button("Abbrechen") { draft = nil }.buttonStyle(RuhigLinkStyle())
        Button(sending ? "Einen Moment …" : "Senden") { send() }
          .buttonStyle(RuhigButtonStyle(primary: true)).disabled(empty || sending)
      }
    }
  }

  private func send() {
    guard !snapshot, let text = draft else { return }
    sending = true
    Task {
      switch await model.services.teamPropose(text: text, taskId: task.id, agent: nil) {
      case .ok(let msg): note = msg; draft = nil
      case .failure(_, let e): note = e
      }
      sending = false
      await model.refresh()
    }
  }
}
