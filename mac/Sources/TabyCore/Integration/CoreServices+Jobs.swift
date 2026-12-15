import EventKit
import Foundation
import UserNotifications

extension CoreServices {
  /// Geplanter Auftrag: Agent-Schleife im Lesemodus, Ergebnis in den Chat
  /// (Szenario D), Benachrichtigung übernimmt der Planer.
  func runJob(_ job: Job) async -> JobRunResult {
    if isEmergencyStopped { return JobRunResult(ok: false, output: ToolRegistry.lockedMessage) }
    // Skill-Auftrag: nur wenn der Skill an und freigegeben ist; sonst überspringen.
    var skill: ModManifest?
    if job.prompt.hasPrefix(SkillCreation.jobPrefix) {
      let id = String(job.prompt.dropFirst(SkillCreation.jobPrefix.count))
      guard (try? mods.isRunnable(id)) == true, let m = try? mods.manifest(id), m.kind == .skill else {
        return JobRunResult(ok: false, output: "Skill nicht freigegeben")
      }
      skill = m
    }
    if limitReached { return JobRunResult(ok: false, output: Self.limitMessage) }
    guard let llm = cheapLlmClient() else {
      return JobRunResult(ok: false, output: "Kein Modell konfiguriert, Auftrag kann nicht ausgeführt werden.")
    }
    let s = settings
    let ctx = toolContext(actor: .job, mode: .readOnly)
    let deps = AgentDeps(
      llm: llm,
      tools: ToolRegistry.definitions(for: .readOnly).filter { skill.map(CoreServices.skillToolFilter)?($0.name) ?? true },
      executeTool: { name, argsJson in
        await ToolRegistry.execute(name: name, argumentsJSON: argsJson, ctx: ctx).jsonString()
      },
      personality: s.personality,
      customInstructions: [s.customInstructions, skill.map(CoreServices.skillNote) ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n"),
      getOverview: { [weak self] in await self?.overview() ?? .empty }, clock: clock,
      onMessage: { [store] m in _ = try? store.messages.add(m) },
      getMemories: { [store] in (try? store.memories.list()) ?? [] })
    defer { changed() }
    do {
      let jobText = skill.map { CoreServices.skillUserText($0, input: "") } ?? job.prompt
      let messages = try await stoppable { try await AgentLoop.run(deps, history: [], userText: jobText) }
      let last = messages.last(where: { $0.role == .assistant && ($0.content?.isEmpty == false) })
      return JobRunResult(ok: true, output: last?.content)
    } catch let e as LlmError {
      return JobRunResult(ok: false, output: isEmergencyStopped ? ToolRegistry.lockedMessage : e.message)
    } catch {
      return JobRunResult(ok: false, output: "Auftrag fehlgeschlagen.")
    }
  }

  public func scheduleJob(_ req: ScheduleJobRequest) async -> ToolResult<Job> {
    await mutate("schedule_job", ["name": .string(req.name), "prompt": .string(req.prompt),
                                  "rule": ToolJSON.encode(req.rule)], key: "job")
  }

  public func cancelJob(_ id: String) async -> ToolResult<Empty> {
    await mutateEmpty("cancel_job", ["id": .string(id)])
  }
}
