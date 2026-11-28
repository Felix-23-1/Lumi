// Freie Tage: Feiertage je Bundesland, Urlaub, Feierabend. Rein und ohne Uhr; "jetzt" kommt als Zeichenkette herein.
import Foundation

public enum GermanHolidays {
  /// Datum "yyyy-MM-dd" → Name für ein Jahr und Bundesland-Kürzel.
  public static func dates(year: Int, region: String) -> [String: String] {
    let r = region.uppercased()
    var out: [String: String] = [:]
    func fixed(_ m: Int, _ d: Int, _ name: String) { out[String(format: "%04d-%02d-%02d", year, m, d)] = name }
    let easter = easterSunday(year)
    func offset(_ days: Int, _ name: String) { out[shift(easter, days)] = name }

    fixed(1, 1, "Neujahr"); fixed(5, 1, "Tag der Arbeit"); fixed(10, 3, "Tag der Deutschen Einheit")
    fixed(12, 25, "1. Weihnachtstag"); fixed(12, 26, "2. Weihnachtstag")
    offset(-2, "Karfreitag"); offset(1, "Ostermontag"); offset(39, "Christi Himmelfahrt"); offset(50, "Pfingstmontag")
    // Ostersonntag und Pfingstsonntag sind nur in Brandenburg gesetzliche Feiertage.
    if r == "BB" { offset(0, "Ostersonntag"); offset(49, "Pfingstsonntag") }

    if ["BW", "BY", "ST"].contains(r) { fixed(1, 6, "Heilige Drei Könige") }
    if ["BE", "MV"].contains(r) { fixed(3, 8, "Internationaler Frauentag") }
    if ["BW", "BY", "HE", "NW", "RP", "SL"].contains(r) { offset(60, "Fronleichnam") }
    // Mariä Himmelfahrt gilt in Bayern nur in überwiegend katholischen Gemeinden: für BY weggelassen.
    if r == "SL" { fixed(8, 15, "Mariä Himmelfahrt") }
    if r == "TH" { fixed(9, 20, "Weltkindertag") }
    if ["BB", "HB", "HH", "MV", "NI", "SN", "ST", "SH", "TH"].contains(r) { fixed(10, 31, "Reformationstag") }
    if ["BW", "BY", "NW", "RP", "SL"].contains(r) { fixed(11, 1, "Allerheiligen") }
    if r == "SN" {  // Mittwoch vor dem 23.11.
      var day = String(format: "%04d-11-22", year)
      while WorkWeek.weekdayIndex(day) != 2 { day = shift(day, -1) }
      out[day] = "Buß- und Bettag"
    }
    return out
  }

  /// Anonymous-Gregorian-Algorithmus (Gauß/Meeus/Jones/Butcher).
  static func easterSunday(_ y: Int) -> String {
    let a = y % 19, b = y / 100, c = y % 100, d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
    let h = (19 * a + b - d - g + 15) % 30, i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7
    let m = (a + 11 * h + 22 * l) / 451, month = (h + l - 7 * m + 114) / 31, day = (h + l - 7 * m + 114) % 31 + 1
    return String(format: "%04d-%02d-%02d", y, month, day)
  }

  static func shift(_ date: String, _ days: Int) -> String {
    guard let d = LocalTime.parse(date), let n = LocalTime.calendar.date(byAdding: .day, value: days, to: d) else { return date }
    return LocalTime.formatDate(n)
  }
}

public enum FreeDayRules {
  private static func holiday(_ s: TabySettings, _ day: String) -> String? {
    guard s.freeDays.holidays, let y = Int(day.prefix(4)) else { return nil }
    return GermanHolidays.dates(year: y, region: s.freeDays.region)[day]
  }

  private static func onVacation(_ s: TabySettings, _ day: String) -> Bool {
    s.freeDays.vacations.contains { range in
      let p = range.components(separatedBy: "..")
      guard p.count == 2, LocalTime.parse(p[0]) != nil, LocalTime.parse(p[1]) != nil, p[0].count == 10, p[1].count == 10
      else { return false }
      return p[0] <= day && day <= p[1]
    }
  }

  public static func isFreeDay(settings: TabySettings, date: String) -> Bool {
    let day = LocalTime.datePart(date)
    return !WorkWeek.isWorkday(settings, date: day) || holiday(settings, day) != nil || onVacation(settings, day)
  }

  /// `now` = "yyyy-MM-ddTHH:mm".
  public static func isOffWork(settings: TabySettings, now: String) -> Bool {
    let day = LocalTime.datePart(now)
    if isFreeDay(settings: settings, date: day) { return true }
    guard settings.freeDays.afterHours, let h = WorkWeek.hours(settings, date: day) else { return false }
    let t = String(now.suffix(5))
    return t < h.start || t >= h.end
  }

  public static func reason(settings: TabySettings, now: String) -> String? {
    guard isOffWork(settings: settings, now: now) else { return nil }
    let day = LocalTime.datePart(now)
    if let name = holiday(settings, day) { return "Feiertag: \(name)" }
    if onVacation(settings, day) { return "Urlaub" }
    if !WorkWeek.isWorkday(settings, date: day) { return (WorkWeek.weekdayIndex(day) ?? 0) >= 5 ? "Wochenende" : "Frei" }
    return "Feierabend"
  }

  /// Nächster Arbeitsbeginn nach `after` ("yyyy-MM-ddTHH:mm"), höchstens 60 Tage voraus.
  public static func nextWorkStart(settings: TabySettings, after: String) -> String? {
    let first = LocalTime.datePart(after)
    for i in 0...60 {
      let day = GermanHolidays.shift(first, i)
      guard !isFreeDay(settings: settings, date: day), let h = WorkWeek.hours(settings, date: day) else { continue }
      if i == 0 && String(after.suffix(5)) >= h.start { continue }
      return "\(day)T\(h.start)"
    }
    return nil
  }

  public static func isWorkTask(_ task: TabyTask, free: FreeDays) -> Bool {
    task.category.map { free.workCategories.contains($0.rawValue) } ?? false
  }

  /// Nur für die Anzeige (Heute, Notch): blendet Arbeitsaufgaben aus, wenn `hideWorkTasks` gilt und der Tag frei ist
  /// oder (afterHours) schon Feierabend ist. Vor Arbeitsbeginn an einem Arbeitstag bleibt alles sichtbar.
  public static func displayTasks(_ tasks: [TabyTask], settings: TabySettings, now: String) -> [TabyTask] {
    let free = settings.freeDays
    guard free.hideWorkTasks else { return tasks }
    let day = LocalTime.datePart(now)
    var hide = isFreeDay(settings: settings, date: day)
    if !hide, free.afterHours, let h = WorkWeek.hours(settings, date: day) { hide = String(now.suffix(5)) >= h.end }
    return hide ? tasks.filter { !isWorkTask($0, free: free) } : tasks
  }

  public static func isWorkMail(_ m: MailMessage, free: FreeDays) -> Bool { free.workMailAccounts.contains(m.account) }
}
