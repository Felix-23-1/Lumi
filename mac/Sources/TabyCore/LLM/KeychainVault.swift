// Alle Geheimnisse in EINEM Schlüsselbund-Eintrag („Tresor“). Ohne Apple-Team-ID hängt
// die Freigabe eines Eintrags an der Code-Signatur des Builds; mit einem Eintrag je
// Geheimnis fragte macOS nach jedem Update ~20-mal nach dem Passwort, jetzt einmal.
// Der Tresor-Inhalt (JSON { Konto: Wert }) liegt nur im Schlüsselbund und im Speicher,
// nie in einer Datei oder einem Log.
import Foundation
import Security

/// Grenze zum Schlüsselbund. Prüfungen nutzen `MemoryKeychainBackend`.
public protocol KeychainBackend: AnyObject {
  /// Wert lesen (kann einen Freigabe-Dialog auslösen). nil = nicht vorhanden.
  func read(service: String, account: String) throws -> Data?
  /// Nur Attribute, ohne Dialog: nil = nicht vorhanden, sonst `kSecAttrGeneric` (evtl. leer).
  func info(service: String, account: String) -> Data?
  /// Alle Konten eines Service (nur Attribute, ohne Dialog).
  func accounts(service: String) -> [String]
  /// Aktualisieren oder anlegen.
  func write(service: String, account: String, data: Data, generic: Data?, label: String) throws
  /// Nicht vorhanden gilt als Erfolg.
  func delete(service: String, account: String) throws
}

public final class SystemKeychainBackend: KeychainBackend, @unchecked Sendable {
  public init() {}

  private func base(_ service: String, _ account: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: service, kSecAttrAccount as String: account]
  }

  public func read(service: String, account: String) throws -> Data? {
    var q = base(service, account)
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &item)
    switch status {
    case errSecSuccess: return item as? Data
    case errSecItemNotFound: return nil
    default:
      throw ApiKeyStoreError("Der Schlüssel konnte nicht aus dem Schlüsselbund gelesen werden.", status: status)
    }
  }

  public func info(service: String, account: String) -> Data? {
    var q = base(service, account)
    q[kSecReturnAttributes as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess else { return nil }
    return (item as? [String: Any])?[kSecAttrGeneric as String] as? Data ?? Data()
  }

  public func accounts(service: String) -> [String] {
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                            kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
    var items: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &items) == errSecSuccess,
          let list = items as? [[String: Any]] else { return [] }
    return list.compactMap { $0[kSecAttrAccount as String] as? String }
  }

  public func write(service: String, account: String, data: Data, generic: Data?, label: String) throws {
    var update: [String: Any] = [kSecValueData as String: data]
    if let generic { update[kSecAttrGeneric as String] = generic }
    var status = SecItemUpdate(base(service, account) as CFDictionary, update as CFDictionary)
    if status == errSecItemNotFound {
      var add = base(service, account)
      add.merge(update) { $1 }
      add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
      add[kSecAttrLabel as String] = label
      status = SecItemAdd(add as CFDictionary, nil)
    }
    guard status == errSecSuccess else {
      throw ApiKeyStoreError("Der Schlüssel konnte nicht im Schlüsselbund gespeichert werden.", status: status)
    }
  }

  public func delete(service: String, account: String) throws {
    let status = SecItemDelete(base(service, account) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw ApiKeyStoreError("Der Schlüssel konnte nicht aus dem Schlüsselbund entfernt werden.", status: status)
    }
  }
}

/// Schlüsselbund im Arbeitsspeicher: Prüfmodus und Prüfungen. Zählt Lesezugriffe,
/// kann Ablehnung (Nutzer klickt „Abbrechen“) nachstellen.
public final class MemoryKeychainBackend: KeychainBackend, @unchecked Sendable {
  private let lock = NSLock()
  private var items: [String: (data: Data, generic: Data?)] = [:]
  private var _reads = 0
  /// "service|account" → Lesen wird abgelehnt.
  public var denied: Set<String> {
    get { lock.lock(); defer { lock.unlock() }; return _denied }
    set { lock.lock(); _denied = newValue; lock.unlock() }
  }
  private var _denied: Set<String> = []
  public var reads: Int { lock.lock(); defer { lock.unlock() }; return _reads }

  public init() {}

  private func k(_ s: String, _ a: String) -> String { "\(s)|\(a)" }

  public func read(service: String, account: String) throws -> Data? {
    lock.lock(); defer { lock.unlock() }
    _reads += 1
    if _denied.contains(k(service, account)) { throw ApiKeyStoreError("abgelehnt", status: -128) }
    return items[k(service, account)]?.data
  }

  public func info(service: String, account: String) -> Data? {
    lock.lock(); defer { lock.unlock() }
    guard let item = items[k(service, account)] else { return nil }
    return item.generic ?? Data()
  }

  public func accounts(service: String) -> [String] {
    lock.lock(); defer { lock.unlock() }
    return items.keys.filter { $0.hasPrefix(service + "|") }.map { String($0.dropFirst(service.count + 1)) }.sorted()
  }

  public func write(service: String, account: String, data: Data, generic: Data?, label: String) throws {
    lock.lock(); defer { lock.unlock() }
    let old = items[k(service, account)]
    items[k(service, account)] = (data, generic ?? old?.generic)
  }

  public func delete(service: String, account: String) throws {
    lock.lock(); items[k(service, account)] = nil; lock.unlock()
  }
}

public struct VaultMigrationReport: Equatable {
  /// Kontonamen (nie Werte), die in den Tresor gewandert sind.
  public var migrated: [String] = []
  /// Konten, deren Altdaten nicht gelesen werden konnten; bleiben stehen, nächster Start versucht es neu.
  public var kept: [String] = []
}

public final class KeychainVault: @unchecked Sendable {
  public static let vaultService = "de.felix.taby.vault"
  public static let vaultAccount = "vault"
  /// Weitere Alt-Services außer dem Standard (Notion-OAuth).
  public static let extraLegacyServices = ["notion-oauth-client-secret"]

  private static let systemVault = KeychainVault(backend: SystemKeychainBackend())
  private static let memoryVault = KeychainVault(backend: MemoryKeychainBackend())
  /// Prüfmodus (`KeychainApiKeyStore.memoryOnly`) fasst den echten Schlüsselbund nie an.
  public static var shared: KeychainVault { KeychainApiKeyStore.memoryOnly ? memoryVault : systemVault }

  let backend: KeychainBackend
  let defaultService: String

  /// Schützt nur den Zustand; wird nie während eines Schlüsselbund-Lesens gehalten,
  /// damit `hasKey` auf dem Hauptthread nicht hinter einem Dialog wartet.
  private let stateLock = NSLock()
  /// Serialisiert Laden und Schreiben (ein Schreiben ersetzt immer den ganzen Tresor).
  private let ioLock = NSLock()
  private var cache: [String: String]?
  private var legacyDone: Set<String> = []
  private var loadDenied: ApiKeyStoreError?
  private var _problem: String?
  /// Letztes Problem (beschädigter Tresor), ohne Geheimnisse.
  public var problem: String? { stateLock.lock(); defer { stateLock.unlock() }; return _problem }

  public init(backend: KeychainBackend, defaultService: String = KeychainApiKeyStore.defaultService) {
    self.backend = backend; self.defaultService = defaultService
  }

  func key(_ service: String, _ account: String) -> String {
    service == defaultService ? account : "\(service)/\(account)"
  }

  private func state<T>(_ body: () -> T) -> T { stateLock.lock(); defer { stateLock.unlock() }; return body() }

  // MARK: öffentliche Schnittstelle

  public func get(service: String, account: String) throws -> String? {
    let k = key(service, account)
    if let hit = state({ () -> String?? in
      guard let c = cache else { return nil }
      if let v = c[k] { return .some(v) }
      return legacyDone.contains(k) ? .some(nil) : nil
    }) { return hit }
    ioLock.lock(); defer { ioLock.unlock() }
    let dict = try loadLocked()
    if let v = dict[k] { return v }
    return migrateLocked([(service, account)], into: dict).dict[k]
  }

  public func set(service: String, account: String, value: String) throws {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { try delete(service: service, account: account); return }
    let k = key(service, account)
    ioLock.lock(); defer { ioLock.unlock() }
    state { loadDenied = nil }  // bewusste Eingabe: Tresor erneut versuchen
    var dict = try loadLocked()
    dict[k] = trimmed
    try saveLocked(dict)
    removeLegacyLocked(service, account)
  }

  public func delete(service: String, account: String) throws {
    let k = key(service, account)
    ioLock.lock(); defer { ioLock.unlock() }
    state { loadDenied = nil }
    var dict = try loadLocked()
    if dict[k] != nil { dict[k] = nil; try saveLocked(dict) }
    if backend.info(service: service, account: account) != nil {
      try backend.delete(service: service, account: account)
    }
    state { _ = legacyDone.insert(k) }
  }

  /// Ohne Datenzugriff und ohne Dialog.
  public func hasKey(service: String, account: String) -> Bool {
    let k = key(service, account)
    if state({ cache?[k] != nil }) { return true }
    if state({ cache == nil }), let generic = backend.info(service: Self.vaultService, account: Self.vaultAccount),
       let names = try? JSONDecoder().decode([String].self, from: generic), names.contains(k) {
      return true
    }
    return backend.info(service: service, account: account) != nil
  }

  /// Einmal beim Start: alle Alt-Einträge in einem Rutsch in den Tresor holen.
  public func migrateAll(accounts: [String], service: String? = nil) throws -> VaultMigrationReport {
    let service = service ?? defaultService
    ioLock.lock(); defer { ioLock.unlock() }
    let dict = try loadLocked()
    return migrateLocked(accounts.map { (service, $0) }, into: dict).report
  }

  /// Alle Alt-Einträge finden (nur Attribute, ohne Dialog) und übernehmen.
  public func migrateLegacy() throws -> VaultMigrationReport {
    var total = VaultMigrationReport()
    for service in [defaultService] + Self.extraLegacyServices {
      let accounts = backend.accounts(service: service)
      if accounts.isEmpty { continue }
      let r = try migrateAll(accounts: accounts, service: service)
      total.migrated += r.migrated; total.kept += r.kept
    }
    return total
  }

  // MARK: intern (ioLock gehalten)

  private func loadLocked() throws -> [String: String] {
    if let c = state({ cache }) { return c }
    if let denied = state({ loadDenied }) { throw denied }
    let data: Data?
    do {
      data = try backend.read(service: Self.vaultService, account: Self.vaultAccount)
    } catch let e as ApiKeyStoreError where CachedApiKeyStore.deniedStatuses.contains(e.status) {
      state { loadDenied = e }  // nicht bei jedem Zugriff erneut fragen; set/delete setzen zurück
      throw e
    }
    guard let data else { state { cache = [:] }; return [:] }
    if let dict = try? JSONDecoder().decode([String: String].self, from: data) {
      state { cache = dict }
      return dict
    }
    // Beschädigt: nie blind überschreiben. Erst sichern, sonst verweigern.
    let taken = Set(backend.accounts(service: Self.vaultService))
    let backup = (1...).lazy.map { "vault-backup-\($0)" }.first { !taken.contains($0) }!
    do {
      try backend.write(service: Self.vaultService, account: backup, data: data, generic: nil,
                        label: "Lumi – Tresor (Sicherung)")
    } catch {
      throw ApiKeyStoreError("Der Schlüsselbund-Tresor ist beschädigt und konnte nicht gesichert werden; er bleibt unverändert.")
    }
    state {
      _problem = "Der Schlüsselbund-Tresor war beschädigt und wurde als „\(backup)“ gesichert."
      cache = [:]
    }
    return [:]
  }

  private func saveLocked(_ dict: [String: String]) throws {
    let enc = JSONEncoder()
    enc.outputFormatting = .sortedKeys
    let data = try enc.encode(dict)
    let names = try enc.encode(dict.keys.sorted())  // nur Kontonamen, damit hasKey ohne Dialog antwortet
    try backend.write(service: Self.vaultService, account: Self.vaultAccount, data: data, generic: names,
                      label: "Lumi – Tresor")
    state { cache = dict }
  }

  private func removeLegacyLocked(_ service: String, _ account: String) {
    if backend.info(service: service, account: account) != nil {
      try? backend.delete(service: service, account: account)
    }
    state { _ = legacyDone.insert(key(service, account)) }
  }

  private func migrateLocked(_ items: [(String, String)], into start: [String: String])
    -> (dict: [String: String], report: VaultMigrationReport) {
    var dict = start
    var report = VaultMigrationReport()
    var moved: [(String, String)] = []
    for (service, account) in items {
      let k = key(service, account)
      if state({ legacyDone.contains(k) }) { continue }
      guard backend.info(service: service, account: account) != nil else {
        state { _ = legacyDone.insert(k) }
        continue
      }
      if dict[k] != nil {  // Tresor gewinnt; Altlast nur aufräumen
        removeLegacyLocked(service, account)
        continue
      }
      do {
        let value = try backend.read(service: service, account: account)
          .map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        if !value.isEmpty { dict[k] = value; moved.append((service, account)) }
        else { state { _ = legacyDone.insert(k) } }
      } catch {
        // Abgelehnt: Alt-Eintrag bleibt, in diesem Lauf nicht erneut fragen, nächster Start versucht es wieder.
        state { _ = legacyDone.insert(k) }
        report.kept.append(k)
      }
    }
    guard !moved.isEmpty else { return (dict, report) }
    do {
      try saveLocked(dict)
      for (service, account) in moved {
        removeLegacyLocked(service, account)
        report.migrated.append(key(service, account))
      }
    } catch {
      // Speichern fehlgeschlagen: Altdaten bleiben, Werte gelten in diesem Lauf aus dem Speicher.
      state {
        cache = dict
        for (s, a) in moved { legacyDone.insert(key(s, a)) }
      }
      report.kept += moved.map { key($0.0, $0.1) }
    }
    return (dict, report)
  }
}
