// Mitschrift in der Meeting-Karte: Einwilligung vor dem Start (Nur ich / Alle mit Häkchen und
// kopierbarem Ankündigungssatz) und die Aufgaben-Prüfung nach dem Termin (Sicher / Unklar).
import AppKit
import SwiftUI
import TabyCore

struct ListeningStartView: View {
  let meeting: MeetingBrief
  let onClose: () -> Void
  @EnvironmentObject private var model: AppModel
  @State private var mode: MeetingListenMode
  @State private var consent = false
  @State private var busy = false
  @State private var error: String?
  @State private var copied = false

  /// `initialMode`: Startauswahl (Snapshots/Prüfungen).
  init(meeting: MeetingBrief, initialMode: MeetingListenMode = .onlyMe, onClose: @escaping () -> Void) {
    self.meeting = meeting; self.onClose = onClose
    _mode = State(initialValue: initialMode)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      header(symbol: "record.circle", title: "Mitschreiben: \(meeting.title)",
             subtitle: "Lokal, nur Text – es wird kein Ton gespeichert.")
      VStack(alignment: .leading, spacing: 0) {
        ForEach(MeetingListenMode.allCases, id: \.self) { m in modeRow(m) }
      }
      if mode == .everyone {
        Text(ListeningLogic.allHint)
          .font(.system(size: 12)).foregroundStyle(Theme.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
        Text(ListeningLogic.announcement)
          .font(.system(size: 12)).foregroundStyle(Theme.text)
          .frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: 8) {
          Button(copied ? "Kopiert" : "Satz kopieren") { copy() }
            .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
          Spacer(minLength: 0)
        }
        Toggle(ListeningLogic.consentLabel, isOn: $consent)
          .toggleStyle(.checkbox)
          .font(.system(size: 12))
          .foregroundStyle(Theme.text)
      }
      if let error {
        Banner(symbol: "exclamationmark.circle", text: error, tint: Theme.warn)
      }
      HStack(spacing: 8) {
        Button("Abbrechen") { onClose() }
          .buttonStyle(PillButtonStyle(kind: .ghost, compact: true))
        Spacer(minLength: 0)
        Button(mode == .onlyMe ? "Starten" : "Alle haben zugestimmt – starten") { start() }
          .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          .disabled(!ListeningLogic.canStart(mode: mode, consent: consent))
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .disabled(busy)
  }

  private func modeRow(_ m: MeetingListenMode) -> some View {
    let on = mode == m
    return RuhigRow(minHeight: 34) {
      RuhigDot(kind: on ? .accent : .off)
      Text(ListeningLogic.modeTitle(m))
        .font(.system(size: 13, weight: on ? .semibold : .regular))
        .foregroundStyle(Theme.text)
      Spacer(minLength: 0)
    }
    .onTapGesture { withAnimation(Theme.snappy) { mode = m } }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
  }

  private func copy() {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(ListeningLogic.announcement, forType: .string)
    copied = true
  }

  private func start() {
    busy = true
    error = nil
    Task {
      let err = await ViewActions.startListening(model, meeting.id, mode: mode,
                                                 consentGiven: ListeningLogic.consentGiven(mode: mode, consent: consent))
      busy = false
      if let err { error = err } else { onClose() }
    }
  }

  private func header(symbol: String, title: String, subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(Theme.text)
        .lineLimit(2)
      Text(subtitle)
        .font(.system(size: 12))
        .foregroundStyle(Theme.tertiary)
        .lineLimit(2)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
