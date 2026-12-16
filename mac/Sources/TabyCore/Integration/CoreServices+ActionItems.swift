// Aufgaben aus der Mitschrift: erkennen (nichts anlegen) und nach deiner Auswahl anlegen.
// Erkennung und Prüfungen liegen in Productivity/ActionItems.swift; das Modell formuliert nur.
import Foundation

extension CoreServices {
  public func extractMeetingActions(_ id: String) async -> ToolResult<[ActionCandidate]> {
    guard let note = try? store.notes.get(meetingKey: id) else {
      return .failure(code: "EMPTY", error: "Zu diesem Termin gibt es noch keine Notiz.")
    }
    let minutes = MeetingPrep.mitschrift(in: note.content)
    let lines = ActionItems.parse(minutes) + ActionItems.typedLines(minutes)
    guard !lines.isEmpty else {
      return .failure(code: "EMPTY", error: "Die Mitschrift ist leer. Es gibt nichts zu prüfen.")
    }
    return .ok(await meetingCandidates(id, lines: lines).items)
  }

  /// Aufgaben-Kandidaten aus den Zeilen: vom Modell, sonst nach Auslösern im Code (`fromCode`).
  /// `typed`: die von dir getippten Zeilen (stehen auch in `lines`); ohne Modell werden sie als Vermutung angeboten.
  func meetingCandidates(_ id: String, lines: [ActionItems.Line], typed: [ActionItems.Line] = []) async
    -> (items: [ActionCandidate], fromCode: Bool, hasModel: Bool) {
    let reference = (await meetingEvent(id)).flatMap { LocalTime.parse($0.start) } ?? clock.now()
    let llm = limitReached ? nil : cheapLlmClient()
    let maxChars = llm is AppleIntelligenceClient ? MeetingPrep.appleModelChars : MeetingPrep.modelChars

    var found: [ActionCandidate] = []
    for (marker, context) in ActionItems.markerContexts(lines: lines) {
      var text: String?
      if let llm, !context.isEmpty {
        let reply = try? await llm.chat(messages: [ChatMessage(role: .user, content: ActionItems.markerPrompt(context: context))], tools: nil)
        text = (reply?.content ?? "").components(separatedBy: .newlines).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
          .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-•* \t\"„“")) }
      }
      found.append(ActionItems.markedCandidate(marker: marker, context: context, modelText: text, today: reference))
    }
    var fromModel: [ActionCandidate] = []
    var modelAnswered = false
    if let llm {
      let prompt = ActionItems.prompt(lines: lines, maxChars: maxChars)
      let reply = try? await llm.chat(messages: [ChatMessage(role: .user, content: prompt)], tools: nil)
      if let raws = reply?.content.flatMap({ ActionItems.parseReply($0) }) {
        modelAnswered = true
        fromModel = ActionItems.candidates(from: raws, lines: lines, today: reference)
      }
    }
    // Hat das Modell geantwortet, gilt seine Antwort (auch „nichts“); sonst suchen Auslöser im Code.
    found += modelAnswered ? fromModel
      : ActionItems.fallbackCandidates(lines: lines, today: reference) + ActionItems.typedGuesses(typed, today: reference)
    return (ActionItems.merged(found), !modelAnswered, llm != nil)
  }

  /// Legt nur DEINE Aufgaben an (Zuständiger „ich“ oder von dir bestätigt, wenn unklar). Aufgaben anderer
  /// Personen legt Lumi nie an, auch nicht als „Warten auf …“. Jede Aufgabe ist einzeln rückgängig machbar.
  public func acceptMeetingActions(_ id: String, _ items: [ActionCandidate]) async -> ToolResult<[TabyTask]> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    let noteTitle = (try? store.notes.get(meetingKey: id))??.title ?? "Termin-Notiz"
    var open = Set(((try? store.tasks.list()) ?? []).filter { !$0.done }.map { $0.title.lowercased() })
    var created: [TabyTask] = []
    for item in items where ActionItems.ownership(item) != .other {
      guard open.insert(item.text.lowercased()).inserted else { continue }
      var notes = item.evidence.isEmpty ? "" : "„\(item.evidence)“ "
      notes += item.atSeconds > 0 ? "[\(ActionItems.stamp(item.atSeconds))]\nAus: \(noteTitle)" : "Aus: \(noteTitle)"
      var args: [String: JSONValue] = ["title": .string(item.text), "notes": .string(notes), "tags": .array([.string("meeting")])]
      if let due = item.due { args["due"] = .string(due) }
      let r = await runUndoable("add_task", .object(args), ctx: toolContext(actor: .user), confirmed: true, undoCreated: true)
      guard r["ok"]?.boolValue == true, let taskId = r["task"]?["id"]?.stringValue,
            let task = (try? store.tasks.get(taskId)) ?? nil else { continue }
      created.append(task)
    }
    emit(.stateChanged)
    return .ok(created)
  }
}
