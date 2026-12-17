// Einstellung „Entwurf für Meeting-Zusammenfassungen“ (Mockup meeting-zusammenfassen-chat.html, Insel 4):
// Abschnitte ziehen, anklicken zum Umbenennen, beim Überfahren entfernen, unten hinzufügen; rechts die Vorschau
// am letzten Meeting; darunter der Schalter „Immer so zusammenfassen, ohne Rückfrage“ (Standard aus).
// Gespeichert wird `meetingTemplate` (eine Zeile je Abschnitt, leer = Standard) und `meetingTemplateAuto`.
import SwiftUI
import TabyCore

/// Reine Änderungen an der Abschnittsliste (in MeetingChatChecks geprüft).
enum MeetingTemplateLogic {
  typealias Section = MeetingSummary.Section

  /// Zieht den Abschnitt `from` an die Stelle von `to`.
  static func move(_ list: [Section], from: Int, to: Int) -> [Section] {
    guard list.indices.contains(from), list.indices.contains(to), from != to else { return list }
    var out = list
    let item = out.remove(at: from)
    out.insert(item, at: to)
    return out
  }

  static func rename(_ list: [Section], at i: Int, to name: String) -> [Section] {
    guard list.indices.contains(i) else { return list }
    let n = MeetingSummary.sections(template: name).first?.name ?? ""
    guard !n.isEmpty, !list.enumerated().contains(where: { $0.offset != i && $0.element.name.lowercased() == n.lowercased() }) else { return list }
    var out = list
    out[i].name = n
    return out
  }

  /// Mindestens ein Abschnitt bleibt.
  static func remove(_ list: [Section], at i: Int) -> [Section] {
    guard list.indices.contains(i), list.count > 1 else { return list }
    var out = list
    out.remove(at: i)
    return out
  }

  static func add(_ list: [Section], name: String) -> [Section] {
    guard list.count < MeetingSummary.maxSections, let n = MeetingSummary.sections(template: name).first?.name,
          !MeetingSummary.sections(template: name).isEmpty, name.trimmingCharacters(in: .whitespaces) != "",
          !list.contains(where: { $0.name.lowercased() == n.lowercased() }) else { return list }
    return list + [Section(name: n)]
  }

  /// Vorschau am letzten Meeting: der Inhalt der letzten Zusammenfassung, je Abschnitt der Vorlage (nur Code, kein Modell).
  /// Fehlt ein Abschnitt dort, bleibt er leer („noch nichts“). nil = es gibt noch keine Zusammenfassung.
  static func preview(sections: [Section], notes: [Note]) -> (title: String, rows: [(name: String, items: [String])])? {
    guard let note = notes.filter({ $0.meetingKey != nil && MeetingOutline.summary(in: $0.content) != nil })
      .max(by: { $0.updatedAt < $1.updatedAt }), let sum = MeetingOutline.summary(in: note.content) else { return nil }
    let have = Dictionary(sum.subs.map { ($0.heading.lowercased(), $0.items) }, uniquingKeysWith: { a, _ in a })
    let rows = sections.map { (name: $0.name, items: Array((have[$0.name.lowercased()] ?? []).prefix(2))) }
    return (note.title.replacingOccurrences(of: " – Agenda", with: ""), rows)
  }

  static func autoText(_ on: Bool) -> String {
    on ? "An: Lumi fasst direkt nach dem Entwurf zusammen und schreibt in die Termin-Notiz. Aufgaben legst du mit einem Klick an."
       : "Aus: Lumi fragt im Chat, was Aufgaben sind (empfohlen, bis der Entwurf passt)."
  }
}

struct MeetingTemplateEditor: View {
  @Binding var template: String
  @Binding var auto: Bool
  let notes: [Note]
  @State private var renaming: Int?
  @State private var draftName = ""
  @State private var newName = ""
  @State private var hover: Int?
  /// Toast nach dem Umschalten (3,4 s) mit Rückgängig (Mockup 4b).
  @State private var toast: String?
  @State private var toastTask: Task<Void, Never>?
  @Environment(\.tabySnapshot) private var snapshot

  private var sections: [MeetingSummary.Section] { MeetingSummary.sections(template: template) }
  private func set(_ list: [MeetingSummary.Section]) { template = MeetingSummary.template(from: list) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "list.bullet.rectangle", title: "Entwurf für Meeting-Zusammenfassungen",
                    info: "Lumi fasst nach diesem Aufbau zusammen. Ziehen ordnet, Klick benennt um.")
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(Array(sections.enumerated()), id: \.element.name) { i, sec in row(i, sec) }
          RuhigField(placeholder: "Abschnitt hinzufügen, z. B. Risiken", text: $newName, icon: "plus", onSubmit: add) { EmptyView() }
            .padding(.top, 8)
          if MeetingSummary.hasTemplate(template) {
            Button("Auf Standard zurücksetzen") { template = "" }.buttonStyle(RuhigLinkStyle(muted: true)).padding(.top, 4)
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        previewColumn.frame(maxWidth: .infinity, alignment: .topLeading)
      }
      PillToggle(title: "Immer so zusammenfassen, ohne Rückfrage", isOn: $auto)
      Text(MeetingTemplateLogic.autoText(auto)).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .overlay(alignment: .bottom) {
      if let toast {
        StopToast(text: toast, linkTitle: "Rückgängig") { auto.toggle(); self.toast = nil }.transition(.opacity)
      }
    }
    .onChange(of: auto) { _, on in
      toast = on ? "Ab jetzt ohne Rückfrage zusammengefasst" : "Lumi fragt wieder im Chat nach"
      toastTask?.cancel()
      toastTask = Task {
        try? await Task.sleep(for: .milliseconds(3400))
        if !Task.isCancelled { toast = nil }
      }
    }
    .animation(Theme.ease(0.2), value: toast)
  }

  private func row(_ i: Int, _ sec: MeetingSummary.Section) -> some View {
    RuhigRow(minHeight: 34, spacing: 10) {
      Image(systemName: "line.3.horizontal").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        .accessibilityLabel("Ziehen zum Ordnen")
      if renaming == i {
        TextField("", text: $draftName).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.text)
          .onSubmit { set(MeetingTemplateLogic.rename(sections, at: i, to: draftName)); renaming = nil }
      } else {
        Button { draftName = sec.name; renaming = i } label: {
          HStack(spacing: 6) {
            Text(sec.name).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
            if !sec.hint.isEmpty { Text(sec.hint).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1) }
          }
        }
        .buttonStyle(.plain).accessibilityHint("Benennt den Abschnitt um")
      }
      Spacer(minLength: 0)
      if sections.count > 1 {
        Button("Entfernen") { set(MeetingTemplateLogic.remove(sections, at: i)) }
          .buttonStyle(RuhigLinkStyle(muted: true)).opacity(hover == i ? 1 : 0)
      }
    }
    .onHover { hover = $0 ? i : (hover == i ? nil : hover) }
    .modifier(SectionDrag(name: sec.name, enabled: !snapshot) { name in
      guard let from = sections.firstIndex(where: { $0.name == name }) else { return false }
      set(MeetingTemplateLogic.move(sections, from: from, to: i))
      return true
    })
  }

  private func add() {
    set(MeetingTemplateLogic.add(sections, name: newName))
    newName = ""
  }

  @ViewBuilder private var previewColumn: some View {
    VStack(alignment: .leading, spacing: 6) {
      RuhigCap(text: "Vorschau · letztes Meeting", count: nil)
      if let p = MeetingTemplateLogic.preview(sections: sections, notes: notes) {
        Text(p.title).font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
        ForEach(Array(p.rows.enumerated()), id: \.offset) { _, r in
          VStack(alignment: .leading, spacing: 2) {
            RuhigCap(text: r.name, count: nil)
            if r.items.isEmpty {
              Text("noch nichts").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
            } else {
              ForEach(r.items, id: \.self) { Text("· \($0)").font(.system(size: 12)).foregroundStyle(Theme.text).lineLimit(2) }
            }
          }
        }
      } else {
        Text("Sobald ein Meeting zusammengefasst ist, siehst du hier, wie dein Entwurf aussieht.")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// Ziehen und Ablegen (Snapshots zeichnen es als Verbotsschild, dort bleibt die Zeile ohne).
private struct SectionDrag: ViewModifier {
  let name: String
  let enabled: Bool
  let drop: (String) -> Bool

  func body(content: Content) -> some View {
    if enabled {
      content.draggable(name).dropDestination(for: String.self) { items, _ in items.first.map(drop) ?? false }
    } else {
      content
    }
  }
}
