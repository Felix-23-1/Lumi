// „Meeting zusammenfassen“ im Chat (Mockup meeting-zusammenfassen-chat.html): Lumi fragt „Was davon sind
// Aufgaben?“, zeigt eine Vorschlagsliste (Haken, Zitat, [mm:ss], Datum, Konflikt) und fasst danach zusammen.
// Nur Bausteine aus „Ruhig (Flow)“: Abschnittskopf, Aufgaben-Ring, leise Werkzeugzeilen, Textknöpfe, Knöpfe.
import AppKit
import SwiftUI
import TabyCore

struct MeetingChatCard: View {
  @ObservedObject var session: MeetingChatSession
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @State private var mailNote: String?

  private var now: String { NowResolver.now(nowEnv) }
  private var today: String { NowResolver.today(nowEnv) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      contextLine
      switch session.phase {
      case .idle: EmptyView()
      case .loading:
        HStack(spacing: 8) {
          TypingDots()
          Text("Lumi liest die Mitschrift …").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
      case .empty(let msg): emptyBlock(msg)
      case .failed(let msg): failedBlock(msg)
      case .asking: askingBlock
      case .summary: summaryBlock
      case .working:
        HStack(spacing: 8) {
          TypingDots()
          Text(session.revising ? "Lumi ändert die Liste …"
               : (session.returnPhase == .summary ? "Lumi schreibt …" : "Lumi legt an und fasst zusammen …"))
            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        if session.returnPhase == .summary { summaryBlock } else { askingBlock }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .overlay(alignment: .bottom) {
      if let t = session.toast {
        StopToast(text: t.text, linkTitle: t.undoStepId == nil ? nil : "Rückgängig") {
          if let id = t.undoStepId { session.undo(id, model: model) }
          session.clearToast()
        }
        .padding(.bottom, 6).transition(.opacity)
      }
    }
    .animation(Theme.ease(0.2), value: session.toast)
    .disabled(session.phase == .working)
    .onAppear { session.now = now }
    .accessibilityElement(children: .contain)
  }

  // MARK: Kopf

  private var contextLine: some View {
    HStack(spacing: 4) {
      Text("\(MeetingChatLogic.subtitle(session.title)) · Aus der Meeting-Karte geöffnet")
        .font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
      if let id = noteId {
        Button("Termin-Notiz") { model.focusedNoteId = id; model.onDetach?(.notes) }.buttonStyle(RuhigLinkStyle())
      }
      Spacer(minLength: 0)
    }
  }

  private var noteId: String? { model.state?.notes.first { $0.meetingKey == session.meetingId }?.id }

  // MARK: Zustände

  private func emptyBlock(_ msg: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      steps
      Text("\(msg) Ergänze ein paar Stichpunkte – dann fasse ich zusammen.")
        .font(.system(size: 13)).foregroundStyle(Theme.text).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        Button("Später") { session.finish(model: model) }.buttonStyle(RuhigLinkStyle(muted: true))
        Spacer(minLength: 0)
        Button("Stichpunkte ergänzen") { if let id = noteId { model.focusedNoteId = id; model.onDetach?(.notes) } }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
      }
    }
  }

  private func failedBlock(_ msg: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Banner(symbol: "exclamationmark.circle", text: msg, tint: Theme.warn)
      Button("Schließen") { session.finish(model: model) }.buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
    }
  }

  private var steps: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(session.steps) { step in
        ToolRowView(row: step.toolRow(undoable: session.undoable(step)), onUndo: { session.undo(step.id, model: model) })
          .padding(.vertical, -3)
      }
      if session.showsCreatedList { createdList }
    }
  }

  /// Angelegte Einträge, je einer mit „Rückgängig“ (nimmt genau diesen zurück; die Sammelzeile oben bleibt).
  private var createdList: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(session.created) { c in
        let gone = session.undoneCreated.contains(c.id)
        HStack(spacing: 8) {
          Text(gone ? "\(c.title) · zurückgenommen" : c.title)
            .font(.system(size: 12)).foregroundStyle(gone ? Theme.tertiary : Theme.secondary)
            .strikethrough(gone).lineLimit(1)
          Spacer(minLength: 0)
          if !gone {
            Button("Rückgängig") { session.undoCreated(c.id, model: model) }
              .buttonStyle(RuhigLinkStyle()).help("Nimmt nur diesen Eintrag zurück")
          }
        }
      }
    }
    .padding(.leading, 26).padding(.top, 2)
  }

  // MARK: Frage

  private var askingBlock: some View {
    let s = session.start
    let started = s.map { MeetingChatLogic.lead($0, rows: session.rows) } ?? ""
    return VStack(alignment: .leading, spacing: 8) {
      Text(started).font(.system(size: 13)).foregroundStyle(Theme.text).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        .padding(.trailing, 30)
      steps
      if let note = session.reviseNote {
        Text(note).font(.system(size: 13)).foregroundStyle(Theme.text).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
      }
      ForEach(session.rows) { row in
        MeetingChatRowView(row: row, fromCode: s?.fromCode ?? false, today: today, editing: session.editing == row.id,
                           onToggle: { session.toggle(row.id) }, onEdit: { session.editing = row.id },
                           onCancel: { session.editing = nil },
                           onSave: { t, d in session.edit(row.id, title: t, dueText: d, model: model) },
                           onDrop: { session.drop(row.id) })
      }
      // Aufgaben anderer: Zeile ohne Ring, nur Hinweis (Mockup „oth“); mehr als drei werden zusammengefasst.
      ForEach(Array((s?.others ?? []).prefix(3))) { other in MeetingChatOtherRowView(candidate: other, today: today) }
      if let more = MeetingChatLogic.othersMore(s?.others ?? []) {
        Text(more).font(.system(size: 11)).foregroundStyle(Theme.tertiary).padding(.leading, 32)
      }
      if session.rows.contains(where: \.unclear) {
        Text("Bei Zeilen mit „Zuständig unklar“ weiß ich nicht, wer es macht – hak sie an, wenn es deine sind.")
          .font(.system(size: 11)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      }
      actions
    }
  }

  private var actions: some View {
    let n = MeetingChatLogic.selectedCount(session.rows)
    let talk = s.map { MeetingChatLogic.talkOnly(lineCount: $0.lineCount, rows: session.rows, others: $0.others.count) } ?? 0
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        if talk > 0 {
          Text("\(talk == 1 ? "1 Zeile ist" : "\(talk) Zeilen sind") nur Gespräch")
            .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
          if let id = noteId {
            Button("Ansehen") { model.focusedNoteId = id; model.onDetach?(.notes) }.buttonStyle(RuhigLinkStyle(muted: true))
              .help("Öffnet die Termin-Notiz mit der Mitschrift")
          }
        }
        if s?.hasModel == false {
          Button("Modell wählen") { model.onOpenTab?(.settings) }.buttonStyle(RuhigLinkStyle(muted: true))
        }
        Spacer(minLength: 0)
        if s?.hasModel != false {
          Button("Später zusammenfassen") { session.park(model: model) }.buttonStyle(RuhigLinkStyle(muted: true))
            .help("Die Meeting-Karte bleibt, Lumi erinnert dich")
        }
      }
      HStack(spacing: 8) {
        Spacer(minLength: 0)
        if s?.hasModel == false {
          Button("Später zusammenfassen") { session.park(model: model) }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
            .help("Die Meeting-Karte bleibt, Lumi erinnert dich")
        } else {
          Button("Nur Zusammenfassung") { session.summarizeOnly(model: model) }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        }
        Button(MeetingChatLogic.createLabel(n)) { session.createTasks(model: model) }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          .disabled(n == 0)
      }
      .fixedSize(horizontal: false, vertical: true)
      if s?.hasModel == false {
        Text("Der Wortlaut bleibt, bis ein Modell ihn kürzt.").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
      }
    }
    .padding(.top, 2)
  }

  private var s: MeetingChatStart? { session.start }

  // MARK: Zusammenfassung

  private var summaryBlock: some View {
    VStack(alignment: .leading, spacing: 8) {
      steps
      if let draft = session.summary {
        VStack(alignment: .leading, spacing: 10) {
          ForEach(Array(MeetingChatLogic.sections(draft).enumerated()), id: \.offset) { _, sec in
            VStack(alignment: .leading, spacing: 4) {
              RuhigCap(text: sec.heading.isEmpty ? "Kurz" : sec.heading, count: nil)
              ForEach(Array(sec.items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                  Text("·").foregroundStyle(Theme.tertiary)
                  Text(item).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 13))
              }
            }
          }
        }
        summaryActions(draft)
        if session.noteWritten {
          writtenLine
          if session.listDone {
            Text("Meeting fertig besprochen – die Karte auf Heute ist weg.").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          }
        }
        if let line = MeetingChatLogic.templateLine(s?.templateSections ?? []) {
          Text(line).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        }
      } else if let err = session.summaryError {
        Text(err).font(.system(size: 13)).foregroundStyle(Theme.text)
        HStack(spacing: 8) {
          if s?.hasModel == false { Button("Modell wählen") { model.onOpenTab?(.settings) }.buttonStyle(PillButtonStyle(kind: .secondary, compact: true)) }
          else { Button("Nochmal versuchen") { session.retrySummary(model: model) }.buttonStyle(PillButtonStyle(kind: .secondary, compact: true)) }
          Spacer(minLength: 0)
          Button("Fertig") { session.finish(model: model) }.buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        }
        if !session.rows.isEmpty { Text("Die Vorschläge oben bleiben, du kannst sie noch anlegen.").font(.system(size: 11)).foregroundStyle(Theme.tertiary) }
      }
      if !session.rows.isEmpty, session.phase == .summary, session.summary != nil {
        pendingTasks
      }
    }
  }

  /// Noch nicht angelegte Vorschläge nach „Nur Zusammenfassung“ bleiben abrufbar.
  private var pendingTasks: some View {
    HStack(spacing: 8) {
      Text("\(session.rows.count == 1 ? "1 Vorschlag" : "\(session.rows.count) Vorschläge") noch offen").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
      Spacer(minLength: 0)
      Button("Aufgaben ansehen") { session.showSuggestions() }.buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
      // Direkt im Ergebnis anlegen (nur deine abgehakten, nur auf Klick); „Aufgaben ansehen“ zeigt vorher die Zitate.
      if case let n = MeetingChatLogic.selectedCount(session.rows), n > 0 {
        Button(MeetingChatLogic.createLabel(n)) { session.createTasks(model: model) }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
      }
    }
  }

  private func summaryActions(_ draft: MeetingSummaryDraft) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 2) {
        Button("Kopieren") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(draft.text, forType: .string)
        }.buttonStyle(RuhigLinkStyle(muted: true))
        Button("Als Vorlage merken") { session.rememberTemplate(model: model) }.buttonStyle(RuhigLinkStyle(muted: true))
        Spacer(minLength: 0)
      }
      HStack(spacing: 8) {
        if let mailNote { Text(mailNote).font(.system(size: 11)).foregroundStyle(Theme.accent).lineLimit(2) }
        Spacer(minLength: 0)
        if session.noteWritten {
          Button("Nachbereitung entwerfen") { followUp() }.buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          Button("Fertig") { session.finish(model: model) }.buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        } else {
          // Mockup: „Verwerfen“ lässt die Zusammenfassung weg (die Karte verschwindet, wenn auch die Liste entschieden ist).
          Button(session.listDone ? "Verwerfen" : "Schließen") { session.finish(model: model) }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          Button("Nachbereitung entwerfen") { followUp() }.buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          Button("In die Notiz übernehmen") { session.now = now; session.writeNote(model: model) }
            .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
        }
      }
    }
  }

  private func followUp() {
    Task { let r = await model.services.draftMeetingFollowUp(eventId: session.meetingId); mailNote = r.isOk ? "Entwurf in Apple Mail geöffnet. Gesendet wird nichts." : r.errorMessage }
  }

  private var writtenLine: some View {
    HStack(spacing: 6) {
      Image(systemName: "checkmark.circle").font(.system(size: 11)).foregroundStyle(Theme.accent)
      Text(MeetingChatLogic.writtenText(now: session.noteWrittenAt ?? now)).font(.system(size: 12)).foregroundStyle(Theme.secondary)
      if let id = noteId { Button("Notiz öffnen") { model.focusedNoteId = id; model.onDetach?(.notes) }.buttonStyle(RuhigLinkStyle()) }
    }
  }
}

// MARK: - Zeilen

/// Aufgabe einer anderen Person: kein Ring, nur Hinweis „Für andere, wird nicht angelegt“.
struct MeetingChatOtherRowView: View {
  let candidate: ActionCandidate
  let today: String

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      Color.clear.frame(width: 22, height: 22)
      VStack(alignment: .leading, spacing: 2) {
        Text(candidate.text).font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        Text(MeetingChatLogic.otherMeta(candidate, today: today))
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

/// Ein Vorschlag: Ring zum Abhaken, Titel, darunter Zitat · [mm:ss] · Zuständig · Datum; „Ändern“ beim Überfahren.
struct MeetingChatRowView: View {
  let row: MeetingChatLogic.Row
  let fromCode: Bool
  let today: String
  var editing = false
  var onToggle: () -> Void = {}
  var onEdit: () -> Void = {}
  var onCancel: () -> Void = {}
  var onSave: (String, String) -> Void = { _, _ in }
  var onDrop: () -> Void = {}
  @State private var hover = false
  @State private var title = ""
  @State private var due = ""

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      RuhigRing(checked: row.selected, action: onToggle)
        .accessibilityLabel("Als Aufgabe anlegen: \(row.candidate.text)")
        .accessibilityValue(row.selected ? "ausgewählt" : "nicht ausgewählt")
      if editing { editor } else { content }
    }
    .padding(.vertical, 4)
    .overlay(alignment: .leading) {
      if row.changed { Capsule().fill(Theme.accent).frame(width: 2).padding(.leading, -10) }
    }
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover && !editing ? Theme.surface2 : .clear).padding(.horizontal, -8))
    .onHover { h in withAnimation(Theme.ease(0.18)) { hover = h } }
  }

  private var content: some View {
    HStack(alignment: .top, spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Text(row.candidate.text).font(.system(size: 13)).foregroundStyle(row.selected ? Theme.text : Theme.secondary)
          .fixedSize(horizontal: false, vertical: true)
        // Konflikt steht in der Meta-Zeile selbst, in Warnfarbe (Mockup: „… · Mo, 21. Dez. · Urlaub“).
        (Text(MeetingChatLogic.meta(row, fromCode: fromCode, today: today)).foregroundColor(Theme.tertiary)
         + (row.warning.map { Text(" · \($0)").foregroundColor(Theme.warn) } ?? Text("")))
          .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      Button("Ändern") { title = row.candidate.text; due = ""; onEdit() }
        .buttonStyle(RuhigLinkStyle(muted: true)).opacity(hover ? 1 : 0)
        .accessibilityLabel("\(row.candidate.text) ändern")
    }
  }

  private var editor: some View {
    VStack(alignment: .leading, spacing: 6) {
      Color.clear.frame(height: 0).onAppear { if title.isEmpty { title = row.candidate.text } }
      RuhigField(placeholder: "Aufgabe", text: $title, icon: "pencil", showsReturn: false)
      RuhigField(placeholder: "Datum, z. B. bis Freitag (leer = bleibt)", text: $due, icon: "calendar", showsReturn: false)
      HStack(spacing: 8) {
        Button("Nicht meine") { onDrop() }.buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        Spacer(minLength: 0)
        Button("Abbrechen") { onCancel() }.buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
        Button("Übernehmen") { onSave(title, due) }.buttonStyle(PillButtonStyle(kind: .primary, compact: true))
      }
    }
  }
}
