// Bestätigungskarten: das Modell möchte etwas löschen oder einen Auftrag
// stoppen – erst der Klick auf "Löschen" führt es aus (Schutz gegen
// Prompt-Injection über Kalender-/Notiz-Inhalte).
import SwiftUI
import TabyCore

struct ConfirmationCards: View {
  let pending: [PendingConfirmation]
  @EnvironmentObject private var model: AppModel
  @State private var busy: Set<String> = []
  @State private var expanded: Set<String> = []
  @Environment(\.tabySnapshot) private var snapshot
  var showAllDetail = false

  /// Nur die Karten des Chats, in dem sie entstanden sind (`threadId == nil` gehört dem Hauptchat).
  static func visible(_ all: [PendingConfirmation], in thread: String) -> [PendingConfirmation] {
    all.filter { ($0.threadId ?? ChatThreadRepository.mainId) == thread }
  }

  var body: some View {
    VStack(spacing: 8) {
      ForEach(pending) { p in
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 6) {
            RuhigDot(kind: .warn)
            Text(Self.title(p)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
          }
          Text(p.summary).font(.system(size: 13)).foregroundStyle(Theme.secondary)
          if p.tool == "ask_hermes" {
            Text(Self.hermesNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
          }
          if p.tool == "team_decide" {
            Text(Self.decideNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
          }
          if p.tool == "team_mail_send" {
            Text(Self.mailNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
          }
          if p.tool == "team_send" {
            Text(Self.teamNote).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
          }
          if let detail = p.detail, !detail.isEmpty {
            Button {
              if expanded.contains(p.id) { expanded.remove(p.id) } else { expanded.insert(p.id) }
            } label: {
              Label(expanded.contains(p.id) ? "Ausblenden" : "Alles anzeigen",
                    systemImage: expanded.contains(p.id) ? "chevron.up" : "chevron.down")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            .buttonStyle(.plain)
            if showAllDetail || expanded.contains(p.id) {
              Text(Self.plainLine(p))
                .font(.system(size: 12)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
              detailText(detail)
              .padding(.leading, 10)
              .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 2) }
              Text("Geheimnisse sind nur in der Anzeige verborgen; ausgeführt wird der Originaltext.")
                .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
            }
          }
          HStack(spacing: 8) {
            if p.canRemember {
              // Nur harmlose Schreib-Aktionen; Löschen und Senden fragen immer.
              Button("Für dieses Gespräch erlauben") { resolve(p, confirm: true, remember: true) }
                .buttonStyle(RuhigLinkStyle())
            }
            Spacer()
            Button("Ablehnen") { resolve(p, confirm: false) }
              .buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
            Button(Self.confirmLabel(p)) { resolve(p, confirm: true) }
              .buttonStyle(PillButtonStyle(kind: .primary, compact: true))
          }
          .disabled(busy.contains(p.id))
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .transition(Theme.rowTransition)
      }
    }
    .calm(Theme.spring, value: pending)
  }

  /// Vollständiger Text, monospaced und scrollbar (im Snapshot ohne ScrollView, die dort nicht gezeichnet wird).
  @ViewBuilder private func detailText(_ detail: String) -> some View {
    let text = Text(detail)
      .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.text)
      .frame(maxWidth: .infinity, alignment: .topLeading)
      .textSelection(.enabled)
    if snapshot {
      text.frame(height: 160, alignment: .top).clipped()
    } else {
      ScrollView(.vertical) { text }.frame(height: 160)
    }
  }

  /// Satz unter der Hermes-Karte: warum gefragt wird.
  static let hermesNote = "Hermes arbeitet mit vollem Zugriff, auch auf dem Terminal. Deshalb fragt Lumi, bevor etwas rausgeht."

  /// Satz unter der Team-Karte: warum gefragt wird.
  static let teamNote = "Dein Agententeam arbeitet selbstständig weiter. Deshalb fragt Lumi, bevor etwas rausgeht."

  /// Satz unter der Entscheidungs-Karte: der Text darunter stammt vom Team.
  static let mailNote = "Der Text kommt vom Agententeam (Text von außen). Erst dein „Mail senden“ schickt die Mail ab."
  static let decideNote = "Der Text kommt vom Agententeam. Lumi hat nichts entschieden: Erst dein „Bestätigen“ geht ans Dashboard."

  static func decideTitle(_ p: PendingConfirmation) -> String {
    p.summary.hasPrefix(TeamApprovalPolicy.rejectPrefix) ? "Im Dashboard ablehnen?"
      : p.summary.hasPrefix(TeamApprovalPolicy.choosePrefix) ? "Im Dashboard antworten?" : "Im Dashboard freigeben und versenden?"
  }

  static func decideLabel(_ p: PendingConfirmation) -> String {
    p.summary.hasPrefix(TeamApprovalPolicy.rejectPrefix) ? "Ablehnen"
      : p.summary.hasPrefix(TeamApprovalPolicy.choosePrefix) ? "Antworten" : "Freigeben und versenden"
  }

  /// Wortlaut je Werkzeug: nichts wird ohne Name als „löschen“ angezeigt, unbekannte Werkzeuge bleiben neutral.
  static func title(_ p: PendingConfirmation) -> String {
    if p.tool == "ask_hermes" { return "Auftrag an Hermes senden?" }
    if p.tool == "team_send" { return "Auftrag an das Agententeam senden?" }
    if p.tool == "team_mail_send" { return "Mail vom Agententeam senden?" }
    if p.tool == "team_decide" { return decideTitle(p) }
    return switch ConfirmationKind(tool: p.tool) {
    case .delete: "\(ConfirmationKind.noun(p.tool) ?? "Eintrag") löschen?"
    case .create: "\(ConfirmationKind.noun(p.tool) ?? "Eintrag") anlegen?"
    case .send: "\(ConfirmationKind.noun(p.tool) ?? "Nachricht") senden?"
    case .stop: "Auftrag stoppen?"
    case .mod: "Lumi möchte einen Mod ausführen"
    case .other: "Lumi möchte eine Aktion ausführen"
    }
  }

  static func confirmLabel(_ p: PendingConfirmation) -> String {
    if p.tool == "ask_hermes" { return "An Hermes senden" }
    if p.tool == "team_send" { return "An das Team senden" }
    if p.tool == "team_mail_send" { return "Mail senden" }
    if p.tool == "team_decide" { return decideLabel(p) }
    return switch ConfirmationKind(tool: p.tool) {
    case .delete: "Löschen"
    case .create: "Anlegen"
    case .send: "Senden"
    case .stop: "Stoppen"
    case .mod, .other: "Ausführen"
    }
  }

  /// Klartext-Zeile über dem rohen JSON: Werkzeugname lesbar, dazu bis zu drei einfache Felder.
  static func plainLine(_ p: PendingConfirmation) -> String {
    var name = p.tool.hasPrefix("mcp_") ? String(p.tool.dropFirst(4)) : p.tool
    name = name.replacingOccurrences(of: "_", with: " ")
    let fields = keyFields(p.detail)
    return fields.isEmpty ? "Werkzeug: \(name)" : "Werkzeug: \(name) – \(fields.joined(separator: ", "))"
  }

  /// Einfache Felder (Text oder Zahl) aus den Argumenten, wichtige Namen zuerst.
  static func keyFields(_ detail: String?) -> [String] {
    guard let detail, let data = detail.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
    let args = (json["arguments"] as? [String: Any]) ?? json
    let preferred = ["title", "name", "summary", "content", "text", "due", "date", "start", "end"]
    let keys = args.keys.filter { key in
      key != "tool" && (args[key] is String || args[key] is NSNumber)
    }.sorted { a, b in
      let ia = preferred.firstIndex(of: a) ?? Int.max
      let ib = preferred.firstIndex(of: b) ?? Int.max
      return ia == ib ? a < b : ia < ib
    }
    return keys.prefix(3).map { key in "\(key): \(String(String(describing: args[key] ?? "").prefix(60)))" }
  }

  private func resolve(_ p: PendingConfirmation, confirm: Bool, remember: Bool = false) {
    busy.insert(p.id)
    Task {
      if confirm {
        let r = remember ? await model.services.confirmAction(p.id, rememberForChat: true)
                         : await model.services.confirmAction(p.id)
        if r.isOk { model.react(.itemDeleted) } else { model.react(.failed(r.errorMessage ?? "")) }
      } else {
        await model.services.rejectAction(p.id)
      }
      await model.refresh()
      busy.remove(p.id)
    }
  }
}

/// Art einer Bestätigung, aus den Wortteilen des Werkzeugnamens abgeleitet (reine Logik).
enum ConfirmationKind: Equatable {
  case delete, create, send, stop, mod, other

  init(tool: String) {
    let parts = Self.parts(tool)
    if tool.hasPrefix("mod_") { self = .mod }
    else if parts.contains(where: { ["cancel", "stop", "stoppen", "abbrechen"].contains($0) }) { self = .stop }
    else if parts.contains(where: { ["send", "senden"].contains($0) }) { self = .send }
    else if parts.contains(where: { ["delete", "remove", "löschen", "loeschen", "entfernen"].contains($0) }) { self = .delete }
    else if parts.contains(where: { ["create", "add", "anlegen", "insert"].contains($0) }) { self = .create }
    else { self = .other }
  }

  /// Deutscher Gegenstand aus dem Werkzeugnamen, z. B. „delete_task“ → „Aufgabe“.
  static func noun(_ tool: String) -> String? {
    let nouns = ["task": "Aufgabe", "note": "Notiz", "event": "Termin", "habit": "Gewohnheit",
                 "message": "Nachricht", "page": "Seite", "mail": "E-Mail", "draft": "Entwurf", "job": "Auftrag"]
    return parts(tool).lazy.compactMap { nouns[$0] }.first
  }

  private static func parts(_ tool: String) -> [String] {
    tool.lowercased().split(whereSeparator: { $0 == "_" || $0 == "-" }).map(String.init)
  }
}
