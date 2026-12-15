// Seite „Aktivität“ (Kopf „Was hat Lumi getan?“): alles, was Lumi angelegt, geändert, verschoben, gelöscht oder
// gesendet hat, mit Rückgängig. Reiner Code im Kern, läuft ohne Modell. Design „Ruhig (Flow)“: Segment, Listenzeile, Toast.
import SwiftUI
import TabyCore

enum ActivityRange: String, Hashable { case day, week }

/// Rechte Seite einer Zeile.
enum ActivityTrailing: Equatable {
  case undo
  case note(String)
  case none
}

enum ActivityLogic {
  static func sourceTitle(_ s: ActivitySource) -> String {
    switch s {
    case .chat: "Chat"
    case .dayStart: "Tagesstart"
    case .agent: "Agent"
    case .telegram: "Telegram"
    case .other: "Automatik"
    }
  }

  /// Einträge des Zeitraums, neueste oben. Woche = heute und die sechs Tage davor.
  static func visible(_ entries: [ActivityEntry], range: ActivityRange, today: String) -> [ActivityEntry] {
    let first = range == .day ? today : StoreDates.shiftDateOnly(today, -6)
    return entries.filter { let d = LocalTime.datePart($0.at); return d >= first && d <= today }
      .sorted { $0.at > $1.at }
  }

  static func sentence(count: Int, range: ActivityRange) -> String {
    let when = range == .day ? "Heute" : "Diese Woche"
    guard count > 0 else { return "\(when) noch nichts." }
    return "\(when) hat Lumi \(count) \(count == 1 ? "Ding" : "Dinge") getan."
  }

  static func trailing(_ e: ActivityEntry) -> ActivityTrailing {
    switch e.undo {
    case .available: .undo
    case .sent: .note("gesendet")
    case .reverted: .note("Zurückgenommen")
    case .expired: .note("Zeit vorbei")
    case .notPossible: .none
    }
  }

  /// Zweite Zeile: nur bei Agentenläufen, ehrlich, dass es kein Zurücksetzen gibt.
  static func detail(_ e: ActivityEntry) -> String? {
    guard e.source == .agent, e.undo == .notPossible else { return nil }
    let files = e.files.prefix(4).joined(separator: " · ") + (e.files.count > 4 ? " · …" : "")
    return (files.isEmpty ? "" : files + "\n") + "Zurücksetzen gibt es noch nicht. Die Dateien liegen im Projektordner."
  }

  /// Wochenansicht: nach Tag gruppiert (neuester Tag zuerst); Tagesansicht: eine Gruppe ohne Kopf.
  static func groups(_ entries: [ActivityEntry], range: ActivityRange, today: String) -> [(title: String?, entries: [ActivityEntry])] {
    guard range == .week else { return entries.isEmpty ? [] : [(nil, entries)] }
    var out: [(title: String?, entries: [ActivityEntry])] = []
    for e in entries {
      let d = LocalTime.datePart(e.at)
      if let i = out.firstIndex(where: { $0.title == GermanDate.dayLabel(d, today: today) }) { out[i].entries.append(e) }
      else { out.append((GermanDate.dayLabel(d, today: today), [e])) }
    }
    return out
  }
}

/// Darstellung ohne Dienste (prüfbar und für Snapshots): Zeilen, leerer Zustand, Hinweis.
struct ActivityListView: View {
  let entries: [ActivityEntry]
  let range: ActivityRange
  let today: String
  var busy: String?
  let onRange: (ActivityRange) -> Void
  let onUndo: (ActivityEntry) -> Void

  var body: some View {
    let shown = ActivityLogic.visible(entries, range: range, today: today)
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center) {
        Text(ActivityLogic.sentence(count: shown.count, range: range))
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary).contentTransition(.numericText())
        Spacer(minLength: 0)
        RuhigSeg(items: [(id: ActivityRange.day, title: "Tag"), (id: .week, title: "Woche")], selected: range, onPick: onRange)
      }
      if shown.isEmpty {
        HStack {
          Text("Wenn Lumi etwas anlegt, ändert, verschiebt, löscht oder sendet, steht es hier – mit Rückgängig.")
            .font(.system(size: 13)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 8)
          if range == .day { Button("Woche ansehen") { onRange(.week) }.buttonStyle(RuhigLinkStyle()) }
        }
      } else {
        CappedScroll(maxHeight: 300) {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(ActivityLogic.groups(shown, range: range, today: today).enumerated()), id: \.offset) { _, g in
              if let title = g.title { RuhigCap(text: title).padding(.top, 10).padding(.bottom, 4) }
              ForEach(g.entries) { e in ActivityRow(entry: e, busy: busy == e.id) { onUndo(e) } }
            }
          }
        }
      }
      Text("Nur was Lumi selbst getan hat, ohne Inhalte aus Mails oder Nachrichten. Die Liste führt Lumi im Code, sie geht auch ohne Modell und offline.")
        .font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct ActivityRow: View {
  let entry: ActivityEntry
  var busy = false
  let onUndo: () -> Void

  var body: some View {
    let reverted = entry.undo == .reverted
    RuhigRow(minHeight: 38) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Text(GermanDate.time(entry.at) ?? "")
            .font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.tertiary).frame(width: 40, alignment: .leading)
          HStack(spacing: 6) {
            Text(entry.text).font(.system(size: 13)).foregroundStyle(reverted ? Theme.tertiary : Theme.text)
              .strikethrough(reverted, color: Theme.tertiary).lineLimit(1)
            Text(ActivityLogic.sourceTitle(entry.source)).font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          }
          Spacer(minLength: 8)
          switch ActivityLogic.trailing(entry) {
          case .undo:
            Button("Rückgängig", action: onUndo).buttonStyle(RuhigLinkStyle()).disabled(busy)
              .accessibilityLabel("\(entry.text) rückgängig machen")
          case .note(let t): RuhigMeta(text: t)
          case .none: EmptyView()
          }
        }
        if let d = ActivityLogic.detail(entry) {
          Text(d).font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.leading, 50)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(.vertical, 6)
    }
    .accessibilityElement(children: .combine)
  }
}

struct ActivityView: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabyNow) private var nowEnv
  @State private var entries: [ActivityEntry] = []
  @State private var range: ActivityRange = .day
  @State private var busy: String?
  @State private var toast: (text: String, ok: Bool)?
  @State private var toastTask: Task<Void, Never>?

  var body: some View {
    ActivityListView(entries: entries, range: range, today: NowResolver.today(nowEnv), busy: busy,
                     onRange: { r in withAnimation(Theme.ease(0.32)) { range = r } }, onUndo: undo)
      .calm(Theme.ease(0.32), value: entries)
      .task { await reload() }
      .onReceive(model.$state) { _ in Task { await reload() } }
      .safeAreaInset(edge: .bottom) {
        if let toast { ActivityToast(text: toast.text, ok: toast.ok).transition(.opacity) }
      }
  }

  private func reload() async { entries = await model.services.listActivity(limit: 500) }

  private func undo(_ e: ActivityEntry) {
    busy = e.id
    Task {
      let r = await model.services.undoActivity(e.id)
      await model.refresh()
      await reload()
      busy = nil
      show(r.isOk ? "Zurückgenommen: \(e.text)" : (r.errorMessage ?? "Das ging nicht."), ok: r.isOk)
    }
  }

  private func show(_ text: String, ok: Bool) {
    toastTask?.cancel()
    withAnimation(Theme.ease(0.32)) { toast = (text, ok) }
    toastTask = Task {
      try? await Task.sleep(nanoseconds: 3_400_000_000)
      guard !Task.isCancelled else { return }
      withAnimation(Theme.ease(0.32)) { toast = nil }
    }
  }
}

/// Toast (§5): s3, Radius 12, Schatten, mittig.
struct ActivityToast: View {
  let text: String
  var ok = true
  var body: some View {
    HStack(spacing: 8) {
      if !ok { RuhigDot(kind: .warn) }
      Text(text).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(2)
    }
    .padding(.horizontal, 14).frame(minHeight: 40)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface3))
    .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
  }
}
