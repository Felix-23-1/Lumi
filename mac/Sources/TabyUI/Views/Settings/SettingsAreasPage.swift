// „Heute nach Bereich“ in den Einstellungen (Plan Y): Schalter, „Beim Öffnen“, Fokus-Verknüpfung (Seite Aufgaben, unter den
// Kategorien) und die Zuordnung Kalender → Bereich (Seite Kalender). Änderungen speichert das Formular wie bei den anderen Karten.
import SwiftUI
import TabyCore

/// Reine Logik der Zuordnung Kalender → Bereich (prüfbar ohne Oberfläche).
enum CalendarAreaLogic {
  struct Row: Equatable, Identifiable {
    /// Schlüssel in `calendarCategories`: "<Quelle>" oder "<Quelle>/<Kalender>".
    let key: String
    let title: String
    let subtitle: String
    var id: String { key }
  }

  /// Zeilen: Apple je Kalender (Quelle trägt „Apple Kalender“ als Zeile, wenn keine Kalenderliste bekannt ist), sonst je Quelle.
  static func rows(sources: [CalendarSourceConfig], apple: [AppleCalendarInfo]) -> [Row] {
    var out: [Row] = []
    for s in sources where s.enabled {
      if s.kind == .apple, !apple.isEmpty {
        let chosen = s.config["calendarIds"]?.arrayValue?.compactMap(\.stringValue) ?? []
        for c in apple where chosen.isEmpty || chosen.contains(c.id) {
          out.append(Row(key: EventCategoryLogic.calendarKey(sourceId: s.id, calendarId: c.id), title: c.title,
                         subtitle: c.account.isEmpty ? s.kind.germanName : "\(s.kind.germanName) · \(c.account)"))
        }
      } else {
        out.append(Row(key: s.id, title: s.kind.germanName, subtitle: "Ganze Quelle"))
      }
    }
    return out
  }

  /// Antwort der Frage beim Einrichten (Y3): nil oder unbekannter Bereich = keine Zuordnung, sonst gilt sie für die ganze neue Quelle.
  static func answered(_ area: String?, sourceId: String, in mapping: [String: String], defs: [TaskCategoryDef]) -> [String: String] {
    guard let area, defs.contains(where: { $0.id == area }) else { return mapping }
    var m = mapping
    m[sourceId] = area
    return m
  }

  /// Bereich einer Zeile (Kalender, sonst Quelle); nil = ohne.
  static func area(of key: String, in mapping: [String: String]) -> String? {
    if let v = mapping[key] { return v }
    if let slash = key.firstIndex(of: "/") { return mapping[String(key[..<slash])] }
    return nil
  }

  /// Neue Zuordnung für eine Zeile. Eine Zuordnung der ganzen Quelle wird dabei auf ihre Kalender verteilt, damit „ohne“
  /// für einen einzelnen Kalender möglich bleibt. `category` nil = ohne Bereich.
  static func set(_ category: String?, for key: String, rows: [Row], in mapping: [String: String]) -> [String: String] {
    var m = mapping
    if let slash = key.firstIndex(of: "/") {
      let source = String(key[..<slash])
      if let inherited = m[source] {
        m[source] = nil
        for r in rows where r.key.hasPrefix(source + "/") { m[r.key] = inherited }
      }
    }
    m[key] = category
    return m
  }

  /// Einträge, die es nicht mehr gibt (Konto gewechselt, Kalender gelöscht): als „nicht mehr vorhanden“ zeigen.
  static func orphans(_ mapping: [String: String], rows: [Row], sources: [CalendarSourceConfig]) -> [String] {
    let keys = Set(rows.map(\.key))
    return mapping.keys.sorted().filter { k in
      if keys.contains(k) { return false }
      let source = k.split(separator: "/", maxSplits: 1).first.map(String.init) ?? k
      // Quelle ohne Kalenderliste (z. B. Apple nicht freigegeben): nicht als verwaist melden.
      return !(k == source ? sources.contains { $0.id == source && $0.kind == .apple } : false)
    }
  }
}

struct TodayAreasCard: View {
  @Binding var show: Bool
  @Binding var mode: TodayAreaMode
  @Binding var follows: Bool

  private static let modes: [(TodayAreaMode, String)] = [
    (.alwaysAll, "Immer Alle"), (.byWorkHours, "Nach Arbeitszeit"), (.lastChosen, "Zuletzt gewählt"),
  ]

  private var modeText: String {
    switch mode {
    case .alwaysAll: "Heute startet immer mit „Alle“."
    case .byWorkHours: "Empfohlen: In deiner Arbeitszeit startet Heute mit „Arbeit“, sonst mit „Alle“. Deine Wahl gilt bis zur nächsten Grenze oder Mitternacht."
    case .lastChosen: "Deine letzte Wahl bleibt bis Mitternacht, danach „Alle“."
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionHeader(symbol: "square.stack.3d.up", title: "Heute nach Bereich",
                    info: "Der Umschalter „Alle · Arbeit · Privat …“ über der Liste in Heute blendet die anderen Bereiche aus, "
        + "damit nichts ablenkt. Er ändert nur die Anzeige: Erinnerungen, Konflikt-Prüfung, Tagesstart und die Notch sehen immer alles.")
      PillToggle(title: "Bereiche in Heute zeigen", isOn: $show,
                 info: "Der Umschalter über der Liste. Aus = Heute wie bisher. Er erscheint erst, wenn mindestens ein Eintrag oder Kalender einem Bereich zugeordnet ist.")
      FieldRow(label: "Beim Öffnen") {
        QuietSegment(items: Self.modes.map { (id: $0.0, title: $0.1) }, selection: $mode)
      }
      Text(modeText).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
      PillToggle(title: "Fokus-Timer wählt den Bereich", isOn: $follows,
                 info: "Beim Start des Fokus-Timers springt Heute zum Bereich der Fokus-Aufgabe (z. B. Homelab). Danach bleibt dein Bereich, bis du wechselst.")
    }
    .tabyCard()
  }
}

struct CalendarAreaCard: View {
  @Binding var mapping: [String: String]
  let sources: [CalendarSourceConfig]
  let categories: [TaskCategoryDef]
  @EnvironmentObject private var model: AppModel
  @State private var apple: [AppleCalendarInfo] = []

  private var rows: [CalendarAreaLogic.Row] { CalendarAreaLogic.rows(sources: sources, apple: apple) }

  var body: some View {
    let rows = rows
    VStack(alignment: .leading, spacing: 6) {
      SectionHeader(symbol: "square.stack.3d.up", title: "Kalender → Bereich",
                    info: "Jeder Kalender gehört zu einem Bereich. Einzelne Termine änderst du in Heute über ··· (gilt dann für die ganze Serie). "
        + "Beim Hinzufügen fragt Lumi nach dem Bereich; ohne Antwort bleibt der Kalender ohne Bereich. Du kannst das jederzeit ändern. Nichts wird in den Kalender zurückgeschrieben.")
      ForEach(rows) { r in row(r, rows) }
      ForEach(CalendarAreaLogic.orphans(mapping, rows: rows, sources: sources), id: \.self) { key in
        HStack(spacing: 8) {
          Text("Nicht mehr vorhanden").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          Spacer(minLength: 0)
          Button("Entfernen") { mapping[key] = nil }.buttonStyle(RuhigLinkStyle(muted: true))
        }
      }
    }
    .task { apple = await model.services.appleCalendars() }
  }

  private func row(_ r: CalendarAreaLogic.Row, _ rows: [CalendarAreaLogic.Row]) -> some View {
    let current = CalendarAreaLogic.area(of: r.key, in: mapping).flatMap { id in categories.first { $0.id == id } }
    return HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 1) {
        Text(r.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
        Text(r.subtitle).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
      }
      Spacer(minLength: 8)
      Menu {
        Button("Ohne Bereich") { mapping = CalendarAreaLogic.set(nil, for: r.key, rows: rows, in: mapping) }
        ForEach(categories) { c in
          Button(c.name) { mapping = CalendarAreaLogic.set(c.id, for: r.key, rows: rows, in: mapping) }
        }
      } label: {
        HStack(spacing: 6) {
          AreaDot(slot: current?.colorSlot)
          Text(current?.name ?? TodayAreaLogic.noneName).font(.system(size: 12)).foregroundStyle(Theme.text)
          Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(Theme.tertiary)
        }
        .padding(.horizontal, 12).frame(height: 28)
        .background(Capsule().fill(Theme.surface2))
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .accessibilityLabel("Bereich für \(r.title)")
    }
    .frame(minHeight: 40)
  }
}
