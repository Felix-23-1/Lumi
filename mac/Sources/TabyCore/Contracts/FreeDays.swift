// Freie Tage: wann Arbeit Pause hat (Wochenende über `TabySettings.workHours`, dazu Feiertage,
// Urlaub, optional Feierabend) und was dann still bleibt. Auswertung: Productivity/FreeDayRules.swift.
import Foundation

public struct FreeDays: Codable, Equatable, Sendable {
  /// Gesetzliche Feiertage des Bundeslands zählen als frei.
  public var holidays: Bool
  /// Bundesland-Kürzel: BW, BY, BE, BB, HB, HH, HE, MV, NI, NW, RP, SL, SN, ST, SH, TH.
  public var region: String
  /// Urlaub als Zeiträume "yyyy-MM-dd..yyyy-MM-dd" (beide Tage eingeschlossen).
  public var vacations: [String]
  /// Nach Arbeitsende gilt auch ein Arbeitstag als frei.
  public var afterHours: Bool

  /// Was an freien Tagen still bleibt.
  public var hideWorkTasks: Bool
  public var muteWorkMail: Bool
  public var noOverdueAsk: Bool
  public var quietWorkCalendar: Bool
  public var noWorkDayStart: Bool
  /// Markierte Mails und Termine mit Erinnerung kommen trotzdem durch.
  public var letUrgentThrough: Bool

  /// Mail-Konten (`MailMessage.account`), die als Arbeit gelten.
  public var workMailAccounts: [String]
  /// Aufgaben-Kategorien (`TaskCategoryDef.id`), die als Arbeit gelten.
  public var workCategories: [String]

  public init(holidays: Bool = true, region: String = "NW", vacations: [String] = [], afterHours: Bool = false,
              hideWorkTasks: Bool = true, muteWorkMail: Bool = true, noOverdueAsk: Bool = true,
              quietWorkCalendar: Bool = false, noWorkDayStart: Bool = true, letUrgentThrough: Bool = true,
              workMailAccounts: [String] = [], workCategories: [String] = ["arbeit"]) {
    self.holidays = holidays; self.region = region; self.vacations = vacations; self.afterHours = afterHours
    self.hideWorkTasks = hideWorkTasks; self.muteWorkMail = muteWorkMail; self.noOverdueAsk = noOverdueAsk
    self.quietWorkCalendar = quietWorkCalendar; self.noWorkDayStart = noWorkDayStart
    self.letUrgentThrough = letUrgentThrough; self.workMailAccounts = workMailAccounts; self.workCategories = workCategories
  }

  public static let regions: [(code: String, name: String)] = [
    ("BW", "Baden-Württemberg"), ("BY", "Bayern"), ("BE", "Berlin"), ("BB", "Brandenburg"), ("HB", "Bremen"),
    ("HH", "Hamburg"), ("HE", "Hessen"), ("MV", "Mecklenburg-Vorpommern"), ("NI", "Niedersachsen"),
    ("NW", "Nordrhein-Westfalen"), ("RP", "Rheinland-Pfalz"), ("SL", "Saarland"), ("SN", "Sachsen"),
    ("ST", "Sachsen-Anhalt"), ("SH", "Schleswig-Holstein"), ("TH", "Thüringen"),
  ]
}
