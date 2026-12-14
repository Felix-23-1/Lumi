// Wiederholen mit Pause bei 429/5xx, danach ein Ausweichmodell. Reine Hülle um einen LlmClient;
// das Ausweichmodell wählt der Aufrufer (und achtet dabei auf PrivacyGate), die Pausen sind injizierbar.
import Foundation

extension LlmError {
  /// Vorübergehend: Rate-Limit (429) oder Serverfehler (5xx). Alles andere (Schlüssel, Guthaben, Abbruch) nicht.
  var isTransient: Bool {
    if code == .rateLimit { return true }
    return code == .unknown && message.range(of: #"\(HTTP 5\d\d\)"#, options: .regularExpression) != nil
  }
}

public final class RetryingLlmClient: LlmClient, @unchecked Sendable {
  private let primary: LlmClient
  private let fallback: LlmClient?
  private let pauses: [TimeInterval]
  private let sleep: @Sendable (TimeInterval) async throws -> Void
  /// Wird gemeldet, wenn das Ausweichmodell übernimmt (z. B. fürs Protokoll).
  public var onFallback: (@Sendable () -> Void)?

  public init(primary: LlmClient, fallback: LlmClient? = nil, pauses: [TimeInterval] = [2, 6],
              sleep: @escaping @Sendable (TimeInterval) async throws -> Void = {
                try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000))
              }) {
    self.primary = primary; self.fallback = fallback; self.pauses = pauses; self.sleep = sleep
  }

  public func chat(messages: [ChatMessage], tools: [ToolDef]?) async throws -> ChatMessage {
    try await attempt(started: { false }) { client in try await client.chat(messages: messages, tools: tools) }
  }

  public func chatStream(messages: [ChatMessage], tools: [ToolDef]?,
                         onDelta: @escaping @Sendable (String) -> Void) async throws -> ChatMessage {
    let flag = Flag()
    return try await attempt(started: { flag.value }) { client in
      return try await client.chatStream(messages: messages, tools: tools, onDelta: { flag.set(); onDelta($0) })
    } reset: { flag.clear() }
  }

  private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var v = false
    var value: Bool { lock.lock(); defer { lock.unlock() }; return v }
    func set() { lock.lock(); v = true; lock.unlock() }
    func clear() { lock.lock(); v = false; lock.unlock() }
  }

  /// Wiederholt nur, solange noch kein Text beim Nutzer ankam (sonst stünde er doppelt da).
  private func attempt(started: () -> Bool,
                       _ call: (LlmClient) async throws -> ChatMessage,
                       reset: () -> Void = {}) async throws -> ChatMessage {
    var last: LlmError?
    for (index, pause) in ([0] + pauses).enumerated() {
      if index > 0 {
        do { try await sleep(pause) } catch { throw LlmError(.cancelled, LlmMessages.cancelled) }
      }
      reset()
      do {
        return try await call(primary)
      } catch let e as LlmError where e.isTransient && !started() {
        last = e
      }
    }
    guard let error = last else { throw LlmError(.unknown, LlmMessages.unknown(status: 0)) }
    if let fallback {
      onFallback?()
      reset()
      do { return try await call(fallback) } catch let e as LlmError where e.code == .cancelled { throw e } catch {}
    }
    throw error
  }
}
