// „Meeting zusammenfassen“ im Chat: Lumi liest die Mitschrift, schlägt DEINE Aufgaben vor (mit Zitat, Zeit,
// Datum, vom Code geprüft) und fasst nach deiner Vorlage zusammen. Angelegt wird nie ohne deinen Klick.
import Foundation

public struct MeetingSummaryDraft: Equatable, Sendable {
  /// Inhalt des Abschnitts „Zusammenfassung“ („### Kurz“ + Stichpunkte …).
  public var text: String
  public init(text: String) { self.text = text }
}

public struct MeetingChatStart: Equatable, Sendable {
  public var title: String
  /// Zeilen der Mitschrift mit Inhalt (ohne Meta-Zeilen) und ihre Dauer in Minuten (0 = unbekannt).
  public var lineCount: Int
  public var minutes: Int
  /// Deine Aufgaben und unklare (Zuständiger fehlt: nicht vorgewählt), nach Zeit, höchstens `MeetingPrep.maxSummaryTasks`.
  public var own: [ActionCandidate]
  /// Aufgaben anderer Personen: stehen nur in der Zusammenfassung, werden nie angelegt.
  public var others: [ActionCandidate]
  /// Kein Modell hat geantwortet: die Vorschläge stammen aus Auslösern im Code.
  public var fromCode: Bool
  public var hasModel: Bool
  /// Nur mit Vorlage und „ohne Rückfrage“: Zusammenfassung ist schon in der Notiz (rückgängig machbar).
  public var summary: MeetingSummaryDraft?
  public var summaryWritten: Bool
  /// Abschnittsnamen der Vorlage (leer = Standard, ohne eigene Vorlage).
  public var templateSections: [String]
  /// Der Chat zu diesem Meeting (ein Chat je Meeting, `kind = meeting`); die Sitzung hält ihn.
  public var threadId: String
  public init(title: String, lineCount: Int, minutes: Int, own: [ActionCandidate], others: [ActionCandidate],
              fromCode: Bool, hasModel: Bool, summary: MeetingSummaryDraft? = nil, summaryWritten: Bool = false,
              templateSections: [String] = [], threadId: String = "") {
    self.threadId = threadId
    self.title = title; self.lineCount = lineCount; self.minutes = minutes; self.own = own; self.others = others
    self.fromCode = fromCode; self.hasModel = hasModel; self.summary = summary; self.summaryWritten = summaryWritten
    self.templateSections = templateSections
  }
}

@MainActor
public protocol MeetingChatServices: AnyObject {
  /// Liest die Mitschrift und liefert Vorschläge; legt nichts an. Leere Mitschrift: Fehler „EMPTY“.
  /// `forceAsk`: einmalig nachfragen, auch wenn „ohne Rückfrage“ an ist.
  func meetingChatStart(_ id: String, forceAsk: Bool) async -> ToolResult<MeetingChatStart>
  /// Zusammenfassung nach der Vorlage (nil = gespeicherte); schreibt nichts. Ohne Modell: Fehler „NO_MODEL“.
  func meetingChatSummarize(_ id: String, template: String?) async -> ToolResult<MeetingSummaryDraft>
  /// Hängt die Zusammenfassung an die Termin-Notiz (mit Rückgängig).
  func meetingChatWriteSummary(_ id: String, text: String) async -> ToolResult<Note>
  /// Freitext zur offenen Vorschlagsliste („Aufgabe 2 heißt eigentlich …“): ändert die Liste, legt nichts an.
  /// `isChange == false` heißt: keine Änderung erkannt (z. B. eine Frage), dann gehört der Text in den normalen Chat.
  /// Ohne Modell: Fehler „NO_MODEL“; Notaus: „LOCKED“.
  func meetingChatRevise(_ id: String, proposals: [ActionCandidate], instruction: String) async -> ToolResult<MeetingChatRevision>
  /// Meldet Aktivität in der Sitzung: ab jetzt zählt die Erinnerung an offene Meeting-Notizen (bis „erledigt“).
  func meetingChatTouch(_ id: String)
  /// Hält den Stand der Sitzung fest (überlebt einen Neustart), holt ihn zurück und räumt ihn weg (erledigt, verworfen).
  func meetingChatSave(_ snapshot: MeetingChatSnapshot)
  func meetingChatRestore() async -> MeetingChatSnapshot?
  func meetingChatClear(_ id: String)
  /// Nimmt genau einen von der Sitzung angelegten Eintrag zurück (nur Einträge, die Lumi aus dem Meeting angelegt hat).
  func meetingChatUndoCreated(_ entry: MeetingChatCreated) async -> ToolResult<Empty>
}

extension MeetingChatServices {
  public func meetingChatSave(_ snapshot: MeetingChatSnapshot) {}
  public func meetingChatRestore() async -> MeetingChatSnapshot? { nil }
  public func meetingChatClear(_ id: String) {}
  public func meetingChatTouch(_ id: String) {}
  public func meetingChatUndoCreated(_ entry: MeetingChatCreated) async -> ToolResult<Empty> { .failure(code: "NOT_SUPPORTED", error: "Hier nicht verfügbar.") }
  public func meetingChatStart(_ id: String, forceAsk: Bool) async -> ToolResult<MeetingChatStart> { .failure(code: "NOT_SUPPORTED", error: "Hier nicht verfügbar.") }
  public func meetingChatSummarize(_ id: String, template: String?) async -> ToolResult<MeetingSummaryDraft> { .failure(code: "NOT_SUPPORTED", error: "Hier nicht verfügbar.") }
  public func meetingChatWriteSummary(_ id: String, text: String) async -> ToolResult<Note> { .failure(code: "NOT_SUPPORTED", error: "Hier nicht verfügbar.") }
  public func meetingChatRevise(_ id: String, proposals: [ActionCandidate], instruction: String) async -> ToolResult<MeetingChatRevision> { .failure(code: "NOT_SUPPORTED", error: "Hier nicht verfügbar.") }
  public func meetingChatStart(_ id: String) async -> ToolResult<MeetingChatStart> { await meetingChatStart(id, forceAsk: false) }
}

extension CoreServices: MeetingChatServices {
  public func meetingChatStart(_ id: String, forceAsk: Bool) async -> ToolResult<MeetingChatStart> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard let note = try? store.notes.get(meetingKey: id) else {
      return .failure(code: "EMPTY", error: "Zu diesem Termin gibt es noch keine Notiz.")
    }
    let minutes = MeetingPrep.mitschrift(in: note.content)
    let spoken = ActionItems.parse(minutes)
    let lines = spoken + ActionItems.typedLines(minutes)
    guard !lines.isEmpty else {
      return .failure(code: "EMPTY", error: "In der Termin-Notiz steht noch nichts.")
    }
    let title = (await meetingEvent(id))?.title ?? "Termin"
    let found = await meetingCandidates(id, lines: lines, typed: ActionItems.typedLines(minutes))
    let rank: [ActionCandidate.Confidence: Int] = [.marked: 0, .clear: 1, .guess: 2]
    let mine = found.items.filter { ActionItems.ownership($0) != .other }
    let own = mine.sorted { rank[$0.confidence]! < rank[$1.confidence]! }.prefix(MeetingPrep.maxSummaryTasks)
      .sorted { $0.atSeconds < $1.atSeconds }
    let s = settings
    var result = MeetingChatStart(
      title: title, lineCount: lines.count, minutes: Int((Double(spoken.map(\.seconds).max() ?? 0) / 60).rounded()),
      own: Array(own), others: found.items.filter { ActionItems.ownership($0) == .other }, fromCode: found.fromCode,
      hasModel: found.hasModel, templateSections: MeetingSummary.hasTemplate(s.meetingTemplate) || s.meetingTemplateAuto
        ? MeetingSummary.sections(template: s.meetingTemplate).map(\.name) : [],
      threadId: meetingThread(key: id, title: title))
    // Vorlage + „ohne Rückfrage“: sofort in die Notiz; Aufgaben bleiben trotzdem bei deinem Klick.
    if !forceAsk, MeetingSummary.isAuto(template: s.meetingTemplate, auto: s.meetingTemplateAuto), found.hasModel,
       case .ok(let draft) = await meetingChatSummarize(id, template: nil),
       case .ok = await meetingChatWriteSummary(id, text: draft.text) {
      result.summary = draft
      result.summaryWritten = true
    }
    return .ok(result)
  }

  public func meetingChatSummarize(_ id: String, template: String?) async -> ToolResult<MeetingSummaryDraft> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard let note = try? store.notes.get(meetingKey: id) else {
      return .failure(code: "EMPTY", error: "Zu diesem Termin gibt es noch keine Notiz.")
    }
    let minutes = MeetingPrep.mitschrift(in: note.content)
    guard !minutes.isEmpty else { return .failure(code: "EMPTY", error: "In der Termin-Notiz steht noch nichts.") }
    guard !limitReached, let llm = cheapLlmClient() else {
      return .failure(code: "NO_MODEL", error: "Ohne Modell kann ich nicht zusammenfassen.")
    }
    let title = (await meetingEvent(id))?.title ?? "Termin"
    let sections = MeetingSummary.sections(template: template ?? settings.meetingTemplate)
    let maxChars = llm is AppleIntelligenceClient ? MeetingPrep.appleModelChars : MeetingPrep.modelChars
    let prompt = MeetingSummary.summaryPrompt(title: title, minutes: minutes, sections: sections, maxChars: maxChars)
    let reply = try? await llm.chat(messages: [ChatMessage(role: .user, content: prompt)], tools: nil)
    let parsed = MeetingPrep.parseSummary(reply?.content ?? "")
    guard !parsed.summary.isEmpty else {
      return .failure(code: "FAILED", error: "Das Modell hat nicht geantwortet. Versuch es gleich noch einmal.")
    }
    // Zusätzlich als Lumi-Nachricht im Meeting-Chat, damit Suche und Sichern sie finden.
    appendMessages([ChatMessage(role: .assistant, content: "Zusammenfassung „\(title)“:\n" + parsed.summary)],
                   thread: meetingThread(key: id, title: title))
    emit(.stateChanged)
    return .ok(MeetingSummaryDraft(text: parsed.summary))
  }

  public func meetingChatWriteSummary(_ id: String, text: String) async -> ToolResult<Note> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard let note = try? store.notes.get(meetingKey: id) else {
      return .failure(code: "NOT_FOUND", error: "Zu diesem Termin gibt es noch keine Notiz.")
    }
    guard let updated = try? store.notes.update(note.id, content: MeetingPrep.withSummary(text, in: note.content)) else {
      return .failure(code: "ERROR", error: "Die Zusammenfassung konnte nicht gespeichert werden.")
    }
    pushUndo(.updatedNote(note), "Zusammenfassung in die Notiz übernommen")
    emit(.stateChanged)
    return .ok(updated)
  }

  public func meetingChatRevise(_ id: String, proposals: [ActionCandidate], instruction: String) async -> ToolResult<MeetingChatRevision> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    let text = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return .failure(code: "INVALID", error: "Es gibt nichts zu ändern.") }
    guard !limitReached, let llm = cheapLlmClient() else {
      return .failure(code: "NO_MODEL", error: "Ohne Modell kann ich das nicht umschreiben – ändere die Zeile mit „Ändern“.")
    }
    // Keine Werkzeuge, keine Mitschrift im Prompt: nur Liste und deine Worte.
    let prompt = MeetingRevision.prompt(proposals: proposals, instruction: text)
    guard let reply = try? await llm.chat(messages: [ChatMessage(role: .user, content: prompt)], tools: nil),
          let content = reply.content else {
      return .failure(code: "FAILED", error: "Das Modell hat nicht geantwortet. Versuch es gleich noch einmal.")
    }
    return .ok(MeetingRevision.apply(reply: content, to: proposals, now: clock.now()))
  }
}
