// Energiesparmodus des Macs als Quelle (Uhr-artig, damit Prüfungen ihn setzen können).
// Der Planer verdoppelt seine Abfrage-Intervalle, das Maskottchen ruht wie in Ruhe.
import Foundation

public protocol PowerState: Sendable {
  var isLowPowerMode: Bool { get }
}

/// Echter Zustand des Macs; Änderungen kommen über `NSProcessInfoPowerStateDidChange`.
public final class SystemPowerState: PowerState {
  public static let shared = SystemPowerState()
  public static let didChange = Notification.Name.NSProcessInfoPowerStateDidChange

  public init() {}
  public var isLowPowerMode: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
}

/// Steuerbarer Zustand für Prüfungen und den Testmodus.
public final class ControllablePowerState: PowerState, @unchecked Sendable {
  private var value: Bool
  private let lock = NSLock()

  public init(lowPower: Bool = false) { value = lowPower }

  public var isLowPowerMode: Bool {
    lock.lock(); defer { lock.unlock() }
    return value
  }

  public func set(lowPower: Bool) {
    lock.lock(); defer { lock.unlock() }
    value = lowPower
  }
}

public enum PowerPace {
  /// Sekunden bis zum nächsten Planer-Tick: im Energiesparmodus das Doppelte.
  public static func delay(interval: TimeInterval, lowPower: Bool) -> TimeInterval {
    lowPower ? interval * 2 : interval
  }
}

enum PowerStateChecks {
  static let cases: [CheckCase] = [
    CheckCase("Energiesparmodus: Planer-Takt verdoppelt sich, sonst unverändert") {
      try expectEqual(PowerPace.delay(interval: 30, lowPower: false), 30)
      try expectEqual(PowerPace.delay(interval: 30, lowPower: true), 60)
    },
    CheckCase("Energiesparmodus: steuerbare Quelle liefert den gesetzten Zustand") {
      let power = ControllablePowerState()
      try expect(!power.isLowPowerMode, "Start aus")
      power.set(lowPower: true)
      try expect(power.isLowPowerMode, "nach set an")
      power.set(lowPower: false)
      try expect(!power.isLowPowerMode, "nach set aus")
    },
  ]
}
