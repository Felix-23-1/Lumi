// Aktionen der Ansichten: rufen den Kern über `model.services`, laden danach
// den Zustand neu und lassen das Maskottchen reagieren. Getrennt von den
// Ansichten, damit ViewChecks sie gegen FakeServices prüfen kann.
import Foundation
import SwiftUI
import TabyCore

@MainActor
enum ViewActions {
  /// Fehlermeldung oder nil.
  @discardableResult
  /// `category` nil = ohne Kategorie; sonst direkt nach dem Anlegen gesetzt.
  /// `onCreated` läuft, sobald die Aufgabe existiert – auch wenn danach die Kategorie scheitert.
  /// Dann nur die Fehlermeldung zeigen: eine erneute Eingabe würde sonst ein Duplikat anlegen.
  /// `folderId` nil = in keinem Ordner; sonst wie `category` direkt nach dem Anlegen gesetzt.
  static func addTask(_ model: AppModel, title: String, due: String?, category: TaskCategory? = nil,
                      notes: String? = nil, folderId: String? = nil, recurrence: TaskRecurrence? = nil,
                      minutes: Int? = nil, tags: [String] = [], priority: TaskPriority = .none,
                      onCreated: () -> Void = {}) async -> String? {
    if let err = TaskLogic.validateTitle(title) { return err }
    let r = await model.services.addTask(title: title.trimmingCharacters(in: .whitespacesAndNewlines), notes: notes,
                                         due: due)
    var error = r.errorMessage
    if error == nil, r.value != nil { onCreated() }
    if error == nil, category != nil || folderId != nil || recurrence != nil || minutes != nil || !tags.isEmpty || priority != .none,
       let id = r.value?.id {
      let patch = TaskPatch(category: category?.rawValue, folderId: folderId,
                            recurrence: recurrence.map { ViewSupportLogic.recurrencePatch($0) }, minutes: minutes,
                            tags: tags.isEmpty ? nil : tags, priority: priority == .none ? nil : priority.rawValue)
      let u = await model.services.updateTask(id, patch)
      error = u.errorMessage.map { "Aufgabe angelegt, aber Kategorie, Ordner, Wiederholung, Dauer oder Kennzeichen fehlt: \($0)" }
    }
    return await finish(model, error, success: .itemAdded)
  }

  /// Kennzeichen einer Aufgabe setzen; [] entfernt alle.
  @discardableResult
  static func setTaskTags(_ model: AppModel, id: String, tags: [String]) async -> String? {
    let r = await model.services.updateTask(id, TaskPatch(tags: tags))
    return await finish(model, r.errorMessage, success: nil)
  }

  /// Kennzeichen einer Notiz setzen; [] entfernt alle.
  @discardableResult
  static func setNoteTags(_ model: AppModel, id: String, tags: [String]) async -> String? {
    let r = await model.services.updateNote(id, NotePatch(tags: tags))
    return await finish(model, r.errorMessage, success: nil)
  }

  /// Fälligkeit setzen; nil entfernt sie (leerer Patch-Wert "", wie bei der Kategorie).
  @discardableResult
  static func setTaskDue(_ model: AppModel, id: String, due: String?) async -> String? {
    let r = await model.services.updateTask(id, TaskPatch(due: due ?? ""))
    return await finish(model, r.errorMessage, success: nil)
  }

  @discardableResult
  static func setTaskDone(_ model: AppModel, id: String, done: Bool) async -> String? {
    let r: ToolResult<TabyTask>
    if done { r = await model.services.completeTask(id) } else { r = await model.services.reopenTask(id) }
    return await finish(model, r.errorMessage, success: done ? .taskCompleted : nil)
  }

  @discardableResult
  static func renameTask(_ model: AppModel, id: String, title: String) async -> String? {
    if let err = TaskLogic.validateTitle(title) { return err }
    let r = await model.services.updateTask(id, TaskPatch(title: title.trimmingCharacters(in: .whitespaces)))
    return await finish(model, r.errorMessage, success: nil)
  }

  @discardableResult
  static func deleteTask(_ model: AppModel, id: String) async -> String? {
    let r = await model.services.deleteTask(id)
    return await finish(model, r.errorMessage, success: .itemDeleted)
  }

  /// Aufgabe in einen Ordner setzen; nil nimmt sie heraus ("" im Patch).
  @discardableResult
  static func setTaskFolder(_ model: AppModel, id: String, folderId: String?) async -> String? {
    let r = await model.services.updateTask(id, TaskPatch(folderId: folderId ?? ""))
    return await finish(model, r.errorMessage, success: nil)
  }

  /// Bearbeitungsstand setzen (`.open` wird als "" gesendet, siehe `TaskStatusLogic.patchValue`).
  @discardableResult
  static func setTaskStatus(_ model: AppModel, id: String, status: TaskStatus) async -> String? {
    let r = await model.services.updateTask(id, TaskPatch(status: TaskStatusLogic.patchValue(status)))
    return await finish(model, r.errorMessage, success: nil)
  }

  @discardableResult
  static func addFolder(_ model: AppModel, name: String) async -> String? {
    let r = await model.services.addTaskFolder(name: name)
    return await finish(model, r.errorMessage, success: nil)
  }

  @discardableResult
  static func renameFolder(_ model: AppModel, id: String, name: String) async -> String? {
    let r = await model.services.renameTaskFolder(id, name: name)
    return await finish(model, r.errorMessage, success: nil)
  }

  /// Löscht nur den Ordner; die Aufgaben bleiben (der Kern nimmt sie heraus).
  @discardableResult
  static func deleteFolder(_ model: AppModel, id: String) async -> String? {
    let r = await model.services.deleteTaskFolder(id)
    return await finish(model, r.errorMessage, success: .itemDeleted)
  }

  @discardableResult
  static func addNote(_ model: AppModel, title: String, content: String) async -> String? {
    if let err = TaskLogic.validateTitle(title) { return err }
    let r = await model.services.addNote(title: title.trimmingCharacters(in: .whitespaces), content: content)
    return await finish(model, r.errorMessage, success: .itemAdded)
  }

  @discardableResult
  static func updateNote(_ model: AppModel, id: String, title: String, content: String) async -> String? {
    if let err = TaskLogic.validateTitle(title) { return err }
    let r = await model.services.updateNote(id, NotePatch(title: title.trimmingCharacters(in: .whitespaces),
                                                          content: content))
    return await finish(model, r.errorMessage, success: nil)
  }

  /// Ordnet eine Notiz einer Aufgabe zu; "" löst die Zuordnung.
  @discardableResult
  static func setNoteTask(_ model: AppModel, id: String, taskId: String) async -> String? {
    let r = await model.services.updateNote(id, NotePatch(taskId: taskId))
    return await finish(model, r.errorMessage, success: nil)
  }

  @discardableResult
  static func deleteNote(_ model: AppModel, id: String) async -> String? {
    let r = await model.services.deleteNote(id)
    return await finish(model, r.errorMessage, success: .itemDeleted)
  }

  static func acknowledgeMissed(_ model: AppModel, ids: [String]) async {
    await model.services.acknowledgeMissed(ids)
    await model.refresh()
  }

  /// Termin-Notiz mit Agenda anlegen (bzw. ergänzen); Fehlermeldung oder nil.
  @discardableResult
  static func prepareMeeting(_ model: AppModel, _ id: String, noteIds: [String], taskIds: [String]) async -> String? {
    let r = await model.services.prepareMeeting(id, noteIds: noteIds, taskIds: taskIds)
    return await finish(model, r.errorMessage, success: .itemAdded)
  }

  /// Zusammenfassung nach dem Termin: Fehlermeldung (oder nil) und Anzahl angelegter Aufgaben.
  static func summarizeMeeting(_ model: AppModel, _ id: String) async -> (error: String?, tasks: Int) {
    let r = await model.services.summarizeMeeting(id)
    let error = await finish(model, r.errorMessage, success: .celebrate)
    return (error, r.value?.tasks.count ?? 0)
  }

  /// Mitschrift starten; Fehlermeldung oder nil. Bei „Alle“ ohne Einwilligung meldet der Kern einen Fehler.
  @discardableResult
  static func startListening(_ model: AppModel, _ id: String, mode: MeetingListenMode, consentGiven: Bool) async -> String? {
    let r = await model.services.startMeetingListening(id, mode: mode, consentGiven: consentGiven)
    return await finish(model, r.errorMessage, success: .itemAdded)
  }

  /// Aufgaben-Kandidaten aus der Mitschrift (nichts wird angelegt): Liste und Fehlermeldung.
  static func extractListenActions(_ model: AppModel, _ id: String) async -> (items: [ActionCandidate], error: String?) {
    let r = await model.services.extractMeetingActions(id)
    let error = await finish(model, r.errorMessage, success: nil)
    return (r.value ?? [], error)
  }

  /// Bestätigte Kandidaten als Aufgaben anlegen: Anzahl und Fehlermeldung.
  static func acceptListenActions(_ model: AppModel, _ id: String, _ items: [ActionCandidate]) async -> (count: Int, error: String?) {
    let r = await model.services.acceptMeetingActions(id, items)
    let error = await finish(model, r.errorMessage, success: .itemAdded)
    return (r.value?.count ?? 0, error)
  }

  enum EventOutcome: Equatable {
    case saved(info: String?, unreachable: String?)
    case conflict(message: String, pending: NewEvent, tight: Bool = false)
    case failed(String)
  }

  /// Termin anlegen. Bei Konflikt wird NICHTS gespeichert; erst
  /// `allowConflict: true` (Knopf "Trotzdem speichern") speichert (Szenario A).
  static func addEvent(_ model: AppModel, _ event: NewEvent, allowConflict: Bool, today: String) async
    -> EventOutcome
  {
    let r = await model.services.addEvent(AddEventRequest(event: event, allowConflict: allowConflict))
    switch r {
    case .ok(_, let info, let unreachable):
      await model.refresh()
      model.react(.itemAdded)
      return .saved(info: CalendarLogic.infoMessage(info, today: today),
                    unreachable: CalendarLogic.unreachableMessage(unreachable))
    case .conflict(let error, let conflicts):
      return .conflict(message: CalendarLogic.conflictMessage(error: error, conflicts: conflicts, today: today,
                                                              bufferMinutes: model.state?.settings.bufferMinutes ?? 0),
                       pending: event, tight: CalendarLogic.onlyTooClose(conflicts))
    case .failure(_, let error):
      model.react(.failed(error))
      return .failed(error)
    }
  }

  /// Gemeinsamer Abschluss einer Aktion: lädt den Zustand neu, meldet Fehler und gibt sie zurück (nil = erledigt).
  static func finish(_ model: AppModel, _ error: String?, success: UIReaction?) async -> String? {
    await model.refresh()
    if let error {
      model.react(.failed(error))
      return error
    }
    if let success { model.react(success) }
    return nil
  }
}

// MARK: - Chat

/// Zustand des Chats (Eingabe, Warten, Fehler, Abbruch).
@MainActor
final class ChatController: ObservableObject {
  /// Ein Chat für die ganze App: überlebt Reiterwechsel, damit eine laufende Antwort fertig wird.
  static let shared = ChatController()
  @Published var input = ""
  @Published private(set) var thinking = false
  @Published private(set) var error: String?
  @Published private(set) var notices: [String] = []
  /// Gerade gesendeter Text, bis die Antwort da ist (sofort sichtbar).
  @Published private(set) var pendingUserText: String?
  /// Live-Teil der laufenden Antwort (gebündelt aus dem Strom), bis die fertigen Nachrichten da sind.
  @Published private(set) var partialText: String?
  /// Was Lumi gerade tut („Lumi schaut in deinen Kalender …“), bis die Antwort da ist.
  @Published private(set) var step: String?
  /// Zweite Nachricht während des Zuges: wartet, geht danach automatisch ab (nur eine, weitere werden angehängt).
  @Published private(set) var queued: String?
  /// Zeilen (tool_call_id), die in dieser Sitzung zurückgenommen wurden.
  @Published private(set) var undone: Set<String> = []
  private var task: Task<Void, Never>?

  init(thinking: Bool = false, error: String? = nil, pendingUserText: String? = nil, consentRetry: String? = nil,
       queued: String? = nil) {
    self.thinking = thinking; self.error = error; self.pendingUserText = pendingUserText
    self.consentRetry = consentRetry; self.queued = queued
  }

  /// Auch während eines Zuges: der Text wird eingereiht.
  var canSend: Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  /// Eingabe kam per Mikrofon: die Antwort wird vorgelesen (gesprochen rein → gesprochen raus).
  var dictated = false

  /// „/recherche <Frage>“ öffnet die Recherche-Karte in der Notch statt eine Chat-Nachricht zu senden.
  /// Gibt den Rest nach dem Befehl zurück (leer = nur öffnen) oder nil, wenn es kein Recherche-Befehl ist.
  static func researchCommand(_ text: String) -> String? {
    let lower = text.lowercased()
    guard lower == "/recherche" || lower.hasPrefix("/recherche ") else { return nil }
    return String(text.dropFirst("/recherche".count)).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  func send(_ model: AppModel) {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    // Angehalten: nichts senden (Diktat, Sprachgespräch), dafür ein Satz statt eines hängenden Zuges; der Text bleibt stehen.
    if StopLogic.inputLocked(stopped: model.stop.locked) { error = StopLogic.lockedMessage; return }
    if let rest = Self.researchCommand(text) {
      input = ""
      model.onOpenResearch?(rest.isEmpty ? nil : rest)
      return
    }
    // Vorschlagsliste „Meeting zusammenfassen“ offen: der Text ändert die Liste; ist es keine Änderung, wird normal geantwortet.
    if !thinking, MeetingChatSession.shared.listOpen {
      input = ""
      let speak = dictated
      dictated = false
      MeetingChatSession.shared.revise(text, model: model) { [weak self] outcome in
        switch outcome {
        case .handled: break
        case .passThrough: self?.submit(text, model, speak: speak)
        case .restore: self?.input = text
        }
      }
      return
    }
    input = ""
    let speak = dictated
    dictated = false
    if thinking {
      // Lumi arbeitet noch: einreihen statt ablehnen. Die Nachricht geht nach dem Zug automatisch ab.
      queued = queued.map { $0 + "\n" + text } ?? text
      return
    }
    submit(text, model, speak: speak)
  }

  /// Zieht die eingereihte Nachricht zurück: der Text steht wieder in der Eingabe.
  func withdrawQueued() {
    guard let q = queued else { return }
    queued = nil
    input = input.isEmpty ? q : q + "\n" + input
  }

  /// Nach einem Zug ohne Fehler geht die eingereihte Nachricht ab; sonst steht sie wieder in der Eingabe.
  private func releaseQueued(_ model: AppModel, send: Bool) {
    guard let text = queued else { return }
    if send { queued = nil; submit(text, model) } else { withdrawQueued() }
  }

  /// „Rückgängig“ an einer Werkzeugzeile: nimmt den obersten Schritt des Stapels zurück (Zeile steht nur dort).
  func undoRow(_ rowId: String, _ model: AppModel) async {
    let r = await model.services.undoLast()
    if r.isOk { undone.insert(rowId) } else { model.react(.failed(r.errorMessage ?? "Rückgängig ging nicht.")) }
    await model.refresh()
  }

  /// „Nochmal“ an einer fehlgeschlagenen Zeile: bittet Lumi, genau diesen Schritt zu wiederholen.
  func retryRow(_ row: ToolRow, _ model: AppModel) {
    guard !thinking else { return }
    submit("Versuch das bitte nochmal: " + ToolRowLogic.label(row.tool).action + (row.subject.map { " (\($0))" } ?? ""), model)
  }

  /// Einwilligung fehlt: der Text wartet, bis der Nutzer im Chat zustimmt (nichts ist gesendet).
  @Published private(set) var consentRetry: String?

  /// Bitte zu den abgelegten Dateien (Knöpfe der Datei-Karte).
  func ask(_ text: String, _ model: AppModel) {
    guard !thinking else { return }
    submit(text, model)
  }

  /// Zuletzt gesendeter Text, für „Nochmal versuchen“.
  private var lastText: String?
  var canRetry: Bool { lastText != nil && !thinking }

  func retry(_ model: AppModel) {
    guard let text = lastText, !thinking else { return }
    submit(text, model)
  }

  private func submit(_ text: String, _ model: AppModel, speak: Bool = false) {
    lastText = text
    error = nil
    notices = []
    consentRetry = nil
    pendingUserText = text
    step = nil
    setThinking(true, model)
    let files = model.takeDroppedFiles()
    task = Task { [weak self] in
      do {
        if files.isEmpty {
          _ = try await model.services.chatSendStreaming(text, onPartial: { [weak self] partial in
            self?.showPartial(partial)
          }, onStep: { [weak self] line in
            self?.step = line
          })
        } else {
          // Bilder gehen zusammen in einer Nachricht ab (Pfade durch Zeilenumbruch getrennt), der Rest einzeln.
          let images = files.filter(ImageEncoder.isImage)
          if !images.isEmpty { _ = try await model.services.askAboutFile(path: images.joined(separator: "\n"), request: text) }
          for path in files where !ImageEncoder.isImage(path) { _ = try await model.services.askAboutFile(path: path, request: text) }
        }
        try Task.checkCancellation()
        self?.partialText = nil
        await model.refresh()
        self?.done(model)
        self?.releaseQueued(model, send: true)
        if speak, let reply = VoiceChat.reply(after: text, in: model.state?.messages ?? []) {
          await model.services.speakReply(reply)
        }
      } catch {
        guard let self else { return }
        if Task.isCancelled { return }
        if (error as? LlmError)?.message == PrivacyGate.consentCode {
          model.droppedFiles = files  // nach „Einverstanden“ gehen die Dateien mit
          self.consentRetry = text
          self.done(model)
          self.releaseQueued(model, send: false)
          await model.refresh()
          return
        }
        self.error = ChatLogic.errorToGerman(error)
        if let e = self.error { model.react(.failed(e)) }
        self.done(model)
        self.releaseQueued(model, send: false)
        await model.refresh()
      }
    }
  }

  /// „Einverstanden“ (Zeitpunkt jetzt) oder „Nur lokal nutzen“; danach geht der wartende Text ab.
  func consent(_ model: AppModel, localOnly: Bool, now: String) {
    guard let text = consentRetry else { return }
    Task {
      let consent = PrivacyGate.consentValue(at: now, baseUrl: model.state?.settings.llmBaseUrl ?? "")
      let patch = localOnly ? SettingsPatch(localOnly: true) : SettingsPatch(cloudConsentAt: consent)
      _ = await model.services.updateSettings(patch, apiKey: nil)
      await model.refresh()
      submit(text, model)
    }
  }

  /// Wartet auf die laufende Anfrage (für Prüfungen).
  func wait() async { await task?.value }

  func cancel(_ model: AppModel) {
    guard thinking else { return }
    task?.cancel()
    task = nil
    notices.append("Abgebrochen.")
    done(model)
    releaseQueued(model, send: false)
  }

  func clear(_ model: AppModel) async {
    await model.services.chatClear()
    notices = []
    undone = []
    error = nil
    await model.refresh()
  }

  func dismissError() { error = nil }

  private func showPartial(_ text: String) {
    if thinking { partialText = text }
  }

  private func done(_ model: AppModel) {
    pendingUserText = nil
    partialText = nil
    step = nil
    setThinking(false, model)
  }

  private func setThinking(_ v: Bool, _ model: AppModel) {
    thinking = v
    model.isThinking = v
  }
}
