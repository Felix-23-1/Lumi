// Aufgabe an den Agenten abgeben: Lauf mit `taskId` starten, Ergebnis nach dem Ende an die Aufgabe hängen und
// einmal „Aufgabe abhaken?“ fragen (über den Vorschlags-Kanal). Abbruch und Fehler hängen nichts an.
import Foundation

extension CoreServices: TaskAgentServices {
  public func handOverTask(_ id: String, directory: String) async -> ToolResult<AgentRun> {
    guard let task = (try? store.tasks.get(id)) ?? nil, !task.done else { return .failure(code: "NOT_FOUND", error: "Aufgabe nicht gefunden.") }
    if agentBook.runs.contains(where: { $0.taskId == id && $0.isRunning }) {
      return .failure(code: "BUSY", error: "Ein Agent arbeitet schon an dieser Aufgabe.")
    }
    return await startAgentRun(prompt: TaskAgentRules.prompt(title: task.title, notes: task.notes), directory: directory, taskId: id)
  }

  /// Lauf einer Aufgabe ist ohne Stopp zu Ende: bei Erfolg Ergebnis anhängen und fragen, ob abgehakt wird.
  func taskAgentFinished(_ run: AgentRun) async {
    guard run.status == .done, let taskId = run.taskId, let task = (try? store.tasks.get(taskId)) ?? nil, !task.done else { return }
    let summary = TaskAgentRules.summary(run)
    if let summary {
      let notes = TaskAgentRules.attach(to: task.notes, runId: run.id, summary: summary, at: LocalTime.format(clock.now()))
      _ = await updateTask(taskId, TaskPatch(notes: notes))
    }
    let now = clock.now()
    let first = summary?.split(whereSeparator: \.isNewline).first.map { String($0.prefix(120)) } ?? "Ohne Zusammenfassung beendet."
    suggest(Suggestion(kind: .other, key: "agentdone:\(run.id)", rememberAsked: true, createdAt: now,
                       validUntil: now.addingTimeInterval(4 * 3600)) { [weak self] in
      guard let self, let t = (try? self.store.tasks.get(taskId)) ?? nil, !t.done else { return }
      self.emit(.flash(TabyNotification(title: "Agent fertig: \(t.title) – abhaken?", body: first, taskId: taskId)))
    })
  }
}
