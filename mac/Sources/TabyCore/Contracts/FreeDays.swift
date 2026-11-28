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

  public init(from decoder: Decoder) throws {
    let d = FreeDays()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? fallback }
    holidays = v(.holidays, d.holidays); region = v(.region, d.region); vacations = v(.vacations, d.vacations)
    afterHours = v(.afterHours, d.afterHours); hideWorkTasks = v(.hideWorkTasks, d.hideWorkTasks)
    muteWorkMail = v(.muteWorkMail, d.muteWorkMail); noOverdueAsk = v(.noOverdueAsk, d.noOverdueAsk)
    quietWorkCalendar = v(.quietWorkCalendar, d.quietWorkCalendar); noWorkDayStart = v(.noWorkDayStart, d.noWorkDayStart)
    letUrgentThrough = v(.letUrgentThrough, d.letUrgentThrough); workMailAccounts = v(.workMailAccounts, d.workMailAccounts)
    workCategories = v(.workCategories, d.workCategories)
    if !Self.regions.contains(where: { $0.code == region }) { region = d.region }
  }

  public static let regions: [(code: String, name: String)] = [
    ("BW", "Baden-Württemberg"), ("BY", "Bayern"), ("BE", "Berlin"), ("BB", "Brandenburg"), ("HB", "Bremen"),
    ("HH", "Hamburg"), ("HE", "Hessen"), ("MV", "Mecklenburg-Vorpommern"), ("NI", "Niedersachsen"),
    ("NW", "Nordrhein-Westfalen"), ("RP", "Rheinland-Pfalz"), ("SL", "Saarland"), ("SN", "Sachsen"),
    ("ST", "Sachsen-Anhalt"), ("SH", "Schleswig-Holstein"), ("TH", "Thüringen"),
  ]
}
