// Echo-Schutz (Halbduplex): Lumi darf sich nicht selbst zuhören. Hier steht, wann Lumi spricht, was zuletzt
// gesprochen wurde und ob ein erkannter Text nur das Echo des Lautsprechers ist. Reine Logik mit
// eingespritzter Uhr; die Sprachausgabe meldet Anfang und Ende, Erkennung und Gesprächsmodus fragen.
import Foundation

public final class EchoGuard: @unchecked Sendable {
  /// Gemeinsamer Wächter für Sprachausgabe und Spracherkennung der App.
  public static let shared = EchoGuard(clock: SystemClock())

  /// Nachlaufzeit nach dem Ende der Ausgabe (Raumhall, Pufferreste der Erkennung).
  public static let tailSeconds = 0.8
  /// So lange gilt Gesprochenes als mögliches Echo.
  public static let memorySeconds = 30.0
  /// Notbremse: eine hängende Ausgabe hält die Erkennung nie länger als das stumm.
  public static let maxSpeakingSeconds = 600.0

  private let clock: Clock
  private let tail: TimeInterval
  private let lock = NSLock()
  private var pending = Set<Int>()
  private var nextToken = 0
  private var lastBegan: Date?
  private var endedAt: Date?
  private var spoken: [(text: String, at: Date)] = []

  public init(clock: Clock, tailSeconds: TimeInterval = EchoGuard.tailSeconds) {
    self.clock = clock
    self.tail = tailSeconds
  }

  /// Eine Ausgabe beginnt (Text wird als mögliches Echo gemerkt).
  @discardableResult
  public func began(_ text: String) -> Int {
    lock.lock(); defer { lock.unlock() }
    let now = clock.now()
    nextToken += 1
    pending.insert(nextToken)
    lastBegan = now
    spoken.append((text, now))
    prune(now)
    return nextToken
  }

  /// Eine Ausgabe ist zu Ende oder abgebrochen. Späte Meldungen einer schon per `reset` beendeten Ausgabe zählen nicht.
  public func finished(_ token: Int) {
    lock.lock(); defer { lock.unlock() }
    guard pending.remove(token) != nil, pending.isEmpty else { return }
    endedAt = clock.now()
  }

  /// Notaus: alles angehalten. Die Nachlaufzeit beginnt jetzt.
  public func reset() {
    lock.lock(); defer { lock.unlock() }
    pending.removeAll()
    endedAt = clock.now()
  }

  /// Lumi spricht gerade.
  public var isSpeaking: Bool {
    lock.lock(); defer { lock.unlock() }
    return speakingLocked(clock.now())
  }

  /// Die Erkennung ist stumm: Lumi spricht oder die Nachlaufzeit läuft noch.
  public var isMuted: Bool {
    lock.lock(); defer { lock.unlock() }
    let now = clock.now()
    if speakingLocked(now) { return true }
    guard let end = endedAt else { return false }
    return now.timeIntervalSince(end) < tail
  }

  /// Ja/Nein per Stimme gilt nur im Ruhezustand: Lumi schweigt und die Nachlaufzeit ist vorbei.
  public var canAcceptVoiceConfirmation: Bool { !isMuted }

  /// Ist `heard` (fast) nur das, was Lumi zuletzt gesagt hat?
  public func isEcho(_ heard: String) -> Bool {
    lock.lock()
    let now = clock.now()
    prune(now)
    let texts = spoken.map(\.text)
    lock.unlock()
    return EchoMatch.isEcho(heard: heard, spoken: texts)
  }

  /// Das zuletzt Gesprochene (für Wortvergleiche, z. B. beim Zwischenruf).
  public var recentSpoken: String {
    lock.lock(); defer { lock.unlock() }
    prune(clock.now())
    return spoken.map(\.text).joined(separator: " ")
  }

  private func speakingLocked(_ now: Date) -> Bool {
    guard !pending.isEmpty, let began = lastBegan else { return false }
    return now.timeIntervalSince(began) < Self.maxSpeakingSeconds
  }

  private func prune(_ now: Date) {
    let speaking = !pending.isEmpty
    spoken.removeAll { !speaking && now.timeIntervalSince($0.at) > Self.memorySeconds }
    if spoken.count > 40 { spoken.removeFirst(spoken.count - 40) }
  }
}

/// Reiner Textvergleich: ähnelt ein erkannter Text dem Gesprochenen so stark, dass er Echo sein muss?
public enum EchoMatch {
  /// Wörter ab dieser Länge zählen als Inhaltswörter (Füllwörter wie „ist“, „das“ stecken in jedem Satz).
  static let contentLength = 4
  static let ratio = 0.75

  public static func words(_ text: String) -> [String] {
    text.lowercased()
      .components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
      .filter { !$0.isEmpty }
  }

  /// Gleich oder nur durch die Endung verschieden („Termin“ / „Termine“): die Erkennung hört nie ganz genau.
  public static func same(_ a: String, _ b: String) -> Bool {
    if a == b { return true }
    let shortest = min(a.count, b.count)
    guard shortest >= 5 else { return false }
    return a.commonPrefix(with: b).count >= shortest - 1
  }

  public static func isEcho(heard: String, spoken: [String]) -> Bool {
    let h = words(heard)
    guard h.count >= 2 else { return false }
    let texts = spoken.map(words)
    // Kurz: nur eine zusammenhängende Wortfolge aus einem gesprochenen Text mit mindestens einem Inhaltswort.
    if h.count <= 2 {
      guard h.contains(where: { $0.count >= contentLength }) else { return false }
      return texts.contains { s in
        s.indices.contains { i in
          i + h.count <= s.count && h.indices.allSatisfy { same(h[$0], s[i + $0]) }
        }
      }
    }
    let pool = texts.flatMap { $0 }
    guard !pool.isEmpty else { return false }
    let matched = h.map { w in pool.contains { same(w, $0) } }
    let content = h.indices.filter { h[$0].count >= contentLength }
    guard content.count >= 2 else {
      // Nur Füllwörter: nur Echo, wenn es als Ganzes hintereinander im Gesprochenen steht.
      return texts.contains { s in
        s.indices.contains { i in i + h.count <= s.count && h.indices.allSatisfy { same(h[$0], s[i + $0]) } }
      }
    }
    let all = Double(matched.filter { $0 }.count) / Double(h.count)
    let core = Double(content.filter { matched[$0] }.count) / Double(content.count)
    return all >= ratio && core >= ratio
  }
}

/// Prüfungen des Echo-Schutzes: geskriptete Uhr und geskripteter Erkennungs-Strom, kein Mikrofon.
enum EchoGuardChecks {
  static let reply = "Dein nächster Termin ist morgen um zehn Uhr mit Anna im Büro."

  static func make() -> (EchoGuard, ControllableClock) {
    let clock = ControllableClock("2026-03-02T09:00")
    return (EchoGuard(clock: clock), clock)
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Echo-Schutz: stumm während Lumi spricht und 0,8 s danach, dann wieder offen") {
        let (g, clock) = make()
        try expect(!g.isMuted, "vorher nicht stumm")
        let t = g.began(reply)
        clock.advance(seconds: 5)
        try expect(g.isSpeaking && g.isMuted, "stumm während der Ausgabe")
        g.finished(t)
        try expect(!g.isSpeaking && g.isMuted, "Nachlaufzeit")
        clock.advance(seconds: 0.7)
        try expect(g.isMuted, "bei 0,7 s noch stumm")
        clock.advance(seconds: 0.15)
        try expect(!g.isMuted, "nach 0,85 s offen")
      },
      CheckCase("Echo-Schutz: zwei Ausgaben nacheinander, stumm bis die letzte fertig ist") {
        let (g, clock) = make()
        let a = g.began("Eins zwei drei vier"), b = g.began("Fünf sechs sieben acht")
        g.finished(a)
        clock.advance(seconds: 5)
        try expect(g.isMuted, "die zweite läuft noch")
        g.finished(b)
        clock.advance(seconds: 1)
        try expect(!g.isMuted, "beide fertig und Nachlauf vorbei")
      },
      CheckCase("Echo-Schutz: Notaus beendet die Ausgabe sofort, die Nachlaufzeit bleibt") {
        let (g, clock) = make()
        let old = g.began(reply); g.began(reply)
        clock.advance(seconds: 1)
        g.reset()
        try expect(!g.isSpeaking, "nichts mehr aktiv")
        let fresh = g.began("Neue Ansage direkt nach dem Stopp")
        g.finished(old)  // späte Abbruch-Meldung der alten Ausgabe
        try expect(g.isSpeaking, "alte Meldung beendet die neue Ausgabe nicht")
        g.finished(fresh)
        clock.advance(seconds: 0.1)
        try expect(!g.canAcceptVoiceConfirmation, "direkt nach Notaus noch keine Sprach-Bestätigung")
        clock.advance(seconds: 0.9)
        try expect(g.canAcceptVoiceConfirmation, "danach wieder")
      },
      CheckCase("Echo-Schutz: hängende Ausgabe hält nie länger als zehn Minuten stumm") {
        let (g, clock) = make()
        g.began(reply)
        clock.advance(seconds: EchoGuard.maxSpeakingSeconds + 1)
        try expect(!g.isMuted, "Notbremse")
      },
      CheckCase("Echo-Schutz: Bestätigung per Stimme nur im Ruhezustand") {
        let (g, clock) = make()
        let t = g.began("Soll ich mir das merken? Sag ja oder nein.")
        try expect(!g.canAcceptVoiceConfirmation, "Lumi spricht (ein „ja“ im Echo zählt nicht)")
        g.finished(t)
        clock.advance(seconds: 0.3)
        try expect(!g.canAcceptVoiceConfirmation, "Nachlaufzeit läuft")
        clock.advance(seconds: 0.6)
        try expect(g.canAcceptVoiceConfirmation, "ruhig")
      },
      CheckCase("Echo-Schutz: erkannter Text, der Lumis Satz gleicht, wird verworfen") {
        let (g, clock) = make()
        let t = g.began(reply)
        // Der Erkennungs-Strom hört den Lautsprecher: Teilstücke, Endungen anders, Satzzeichen.
        for heard in ["Dein nächster Termin", "dein nächster Termin ist morgen um 10 Uhr",
                      "Dein nächster Termine ist morgen um zehn Uhr mit Anna im Büro.",
                      "nächster Termin morgen zehn Uhr Anna"] {
          try expect(g.isEcho(heard), "Echo: \(heard)")
        }
        g.finished(t)
        clock.advance(seconds: 20)
        try expect(g.isEcho("Dein nächster Termin ist morgen um zehn Uhr"), "noch im 30-s-Gedächtnis")
        clock.advance(seconds: 15)
        try expect(!g.isEcho("Dein nächster Termin ist morgen um zehn Uhr"), "nach 30 s vergessen")
      },
      CheckCase("Echo-Schutz: ähnlicher, aber anderer Nutzertext bleibt erhalten") {
        let (g, _) = make()
        g.began(reply)
        for heard in ["Verschiebe den Termin morgen auf elf Uhr", "Wann ist mein Termin", "Was ist das",
                      "Lösche den Termin mit Anna", "Ja", "Ruf Anna an und sag den Termin ab", ""] {
          try expect(!g.isEcho(heard), "kein Echo: \(heard)")
        }
        try expect(!EchoGuard(clock: SystemClock()).isEcho("Dein nächster Termin ist morgen"), "ohne Ausgabe nie Echo")
      },
      CheckCase("Echo-Schutz: Erkennungs-Strom gegen Lumis Rede, nur Eigenes kommt durch") {
        // Skript: (Sekunde, Ereignis). Lumi spricht von 0 bis 6 s, der Nutzer sagt ab 8 s etwas.
        let (g, clock) = make()
        var sent: [String] = []
        func recognized(_ text: String) {
          guard !g.isMuted, !g.isEcho(text) else { return }
          sent.append(text)
        }
        let t = g.began(reply)
        clock.advance(seconds: 2); recognized("Dein nächster Termin")          // Echo, stumm
        clock.advance(seconds: 3); recognized("Termin morgen um zehn Uhr mit Anna")
        clock.advance(seconds: 1); g.finished(t)
        clock.advance(seconds: 0.4); recognized("im Büro")                       // Nachlaufzeit
        clock.advance(seconds: 0.5); recognized("Dein nächster Termin ist morgen")  // Rest-Echo, Gedächtnis
        clock.advance(seconds: 2); recognized("Danke, schieb ihn bitte auf elf")
        try expectEqual(sent, ["Danke, schieb ihn bitte auf elf"])
      },
      CheckCase("Echo-Schutz: Wortvergleich ignoriert Endungen, nicht aber fremde Wörter") {
        try expect(EchoMatch.same("termin", "termine"), "Endung")
        try expect(!EchoMatch.same("termin", "terrasse"), "fremd")
        try expect(!EchoMatch.same("ja", "jo"), "kurze Wörter nur gleich")
      },
    ]
  }
}
