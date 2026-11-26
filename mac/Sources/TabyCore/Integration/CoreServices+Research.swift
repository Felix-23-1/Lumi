// Anbindung des Recherche-Agenten an den Kern: Modell-Client, Websuche, Notizen, Dateien.
import Foundation

extension CoreServices {
  /// Ordner des Recherche-Agenten: neben der Datenbank, in Prüfungen ein Ordner im Temp-Verzeichnis.
  var researchFiles: ResearchFiles {
    if let dir = options.researchDirectory { return ResearchFiles(directory: dir) }
    if let path = options.databasePath {
      return ResearchFiles(directory: URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("research"))
    }
    return ResearchFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent("lumi-research-ohne-datenbank"))
  }

  public func researchConfig() -> ResearchConfig {
    let files = researchFiles
    files.ensure()
    return files.loadConfig()
  }

  public func researchRun(query: String, ask: @escaping @Sendable ([String]) async -> String?,
                          onEvent: @escaping @Sendable (ResearchEvent) -> Void) async -> ResearchOutcome {
    let files = researchFiles
    files.ensure()
    let config = files.loadConfig()
    let log = ResearchRunLog(directory: files.runsDirectory, clock: clock)

    func refuse(_ message: String) -> ResearchOutcome {
      log.append("start", ["query": .string(query)])
      log.append("end", ["status": "error", "message": .string(message)])
      let outcome = ResearchOutcome(status: .error(message), rounds: 0, costUsd: 0, unknownCostResponses: 0,
                                    noteId: nil, noteTitle: nil, runId: log.id, message: message)
      onEvent(.finished(outcome))
      return outcome
    }

    let s = settings
    if s.localOnly { return refuse("Die Recherche braucht Internet und ein Cloud-Modell. Im Nur-lokal-Modus ist sie aus.") }
    if s.llmModel == TabySettings.appleIntelligenceModel {
      return refuse("Die Recherche braucht ein Cloud-Modell mit Werkzeugen. Apple Intelligence reicht dafür nicht.")
    }
    if PrivacyGate.needsConsent(s, model: s.llmModel) {
      return refuse("Bitte zuerst im Chat der Übertragung an den Modell-Anbieter zustimmen.")
    }
    if limitReached { return refuse(Self.limitMessage) }

    let meter = ResearchCostMeter()
    let keyStore = llmKeyStore(for: s.llmBaseUrl)
    let usageStore = store
    let (dailyLimit, monthlyLimit) = (s.dailyCostLimitUsd, s.monthlyCostLimitUsd)
    guard let llm = LlmConnection.makeClient(
      settings: s, keyStore: keyStore, session: options.session,
      onUsage: { u in
        _ = try? usageStore.usage.record(u)
        meter.add(u.costUsd)
      })
    else { return refuse("Kein Modell eingerichtet. Bitte in den Einstellungen Zugang und Modell eintragen.") }

    let searchModel = config.searchModel.trimmingCharacters(in: .whitespaces).isEmpty ? s.llmModel : config.searchModel
    let search = OpenRouterSearch(baseUrl: s.llmBaseUrl, apiKey: LlmConnection.keyToSend(baseUrl: s.llmBaseUrl, keyStore: keyStore),
                                  model: searchModel, maxResults: config.maxSearchResults, session: options.session)
    let fetcher = WebFetcher(session: options.session)
    let noteStore = store

    let deps = ResearchDeps(
      llm: llm,
      search: { query in
        let result = try await search.search(query)
        // In die Monatssumme eintragen; das Budget dieser Anfrage zählt der Agent selbst mit.
        _ = try? usageStore.usage.record(LlmUsage(model: "web-search", promptTokens: 0, completionTokens: 0,
                                                  costUsd: result.costUsd ?? OpenRouterSearch.assumedFeeUsd))
        return result
      },
      fetch: { url, max in await fetcher.fetch(url, maxChars: max) },
      ask: ask,
      saveNote: { title, content in
        let note = try noteStore.notes.add(title: title, content: content, tags: ["recherche"])
        return (note.id, note.title)
      },
      meter: meter, clock: clock, config: config, systemPrompt: files.loadPrompt(), log: log,
      onEvent: onEvent,
      globalLimitReached: {
        (try? usageStore.usage.summary(dailyLimit: dailyLimit, monthlyLimit: monthlyLimit))?.limitReached ?? false
      })
    let outcome = await ResearchAgent.run(query: query, deps: deps)
    if outcome.noteId != nil { emit(.stateChanged) }
    return outcome
  }
}
