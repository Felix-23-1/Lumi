// Oberflächen-Zustand der Bereichswahl in „Heute“ (Plan Y 6.2): UserDefaults mit Zeitpunkt und Herkunft, kein
// Einstellungsvertrag. Die Wahl hält bis zur nächsten Grenze (Mitternacht, Arbeitszeit), danach greift die Vorauswahl.
import AppKit
import Foundation
import TabyCore

enum TodayAreaStore {
  static let key = "taby.todayArea"
  static let focusSeenKey = "taby.todayAreaFocusSeen"

  static func encode(_ c: TodayAreaLogic.Choice) -> String {
    (try? JSONEncoder().encode(c)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
  }

  static func decode(_ s: String) -> TodayAreaLogic.Choice? {
    s.isEmpty ? nil : try? JSONDecoder().decode(TodayAreaLogic.Choice.self, from: Data(s.utf8))
  }

  /// Handwahl (auch aus der ⌘K-Palette); die geöffnete Seite liest den Wert live über `@AppStorage`.
  static func choose(_ id: String, now: String, defaults: UserDefaults = .standard) {
    defaults.set(encode(TodayAreaLogic.Choice(selection: id, manual: true, at: now)), forKey: key)
  }

  /// Erinnerungs-Klick (Regel 4): gehört der Eintrag nicht zum gewählten Bereich, schaltet Heute auf „Alle“,
  /// damit man nicht ins Leere läuft. Gibt zurück, ob umgeschaltet wurde.
  @discardableResult
  static func revealIfHidden(taskId: String, state: AppState, now: String, defaults: UserDefaults = .standard) -> Bool {
    let settings = state.settings
    let current = TodayAreaLogic.resolve(choice: decode(defaults.string(forKey: key) ?? ""), settings: settings, now: now)
    guard settings.showAreasInToday, current.selection != TodayAreaLogic.all,
          let task = state.tasks.first(where: { $0.id == taskId }) else { return false }
    let area = TaskCategoryRules.effective(task, folders: state.taskFolders, defs: settings.taskCategories,
                                           notionCategories: state.notionTaskCategories) ?? TodayAreaLogic.none
    guard area != current.selection else { return false }
    choose(TodayAreaLogic.all, now: now, defaults: defaults)
    return true
  }
}

/// Tastenkürzel von Heute: ⌥← / ⌥→ vorheriger/nächster Bereich, ⌥1…⌥9 direkt, ⌥0 = Alle. Nur ohne Textfeld-Fokus
/// (⌥ + Ziffer tippt sonst Sonderzeichen, ⌥ + Pfeil springt im Text). Die Ansicht füllt `segments`/`selected`/`onSelect`.
@MainActor final class TodayAreaKeys {
  var segments: [TodayAreaLogic.Segment] = []
  var selected = TodayAreaLogic.all
  var onSelect: (String) -> Void = { _ in }
  private var monitor: Any?

  /// Ziel für eine Taste (reine Zuordnung, prüfbar): Pfeil links/rechts (123/124) oder Ziffer 0…9; sonst nil.
  func target(keyCode: UInt16, digit: Int?) -> String? {
    guard segments.count > 1 else { return nil }
    switch keyCode {
    case 123: return TodayAreaLogic.step(from: selected, by: -1, in: segments)
    case 124: return TodayAreaLogic.step(from: selected, by: 1, in: segments)
    default: return digit.flatMap { TodayAreaLogic.target(forDigit: $0, in: segments) }
    }
  }

  func install() {
    guard monitor == nil else { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option,
            !(NSApp.keyWindow?.firstResponder is NSText) else { return event }
      let digit = event.charactersIgnoringModifiers.flatMap { Int($0) }
      let handled = MainActor.assumeIsolated { () -> Bool in
        guard let self, let id = self.target(keyCode: event.keyCode, digit: digit) else { return false }
        self.onSelect(id)
        return true
      }
      return handled ? nil : event
    }
  }

  func remove() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }
}
