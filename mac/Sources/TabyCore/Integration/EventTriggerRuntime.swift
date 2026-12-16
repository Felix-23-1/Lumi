// Ereignis-Auslöser für Aufträge (Paket E): Laufzeit. Mail, Termin, Ordner und Fokus lösen Aufträge aus.
// Der Code entscheidet (Abgleich, Entprellen, Obergrenze, Notaus), das Modell läuft höchstens im Lesemodus
// und ohne Werkzeuge, die etwas anlegen. Keine Hintergrund-Monitore: alles hängt am 30-s-Takt, am Mail-Abruf
// und an den Fokus-Haken. Was während „Alles anhalten“ passiert, wird nicht nachgeholt.
import CryptoKit
import Foundation

extension CoreServices {
  static let triggerForeignRefusal = "Auslöser entstehen nur aus deinen eigenen Worten, nicht aus Mail, Web oder fremden Notizen."
  /// Ereignis-Läufe bekommen fremden Text und legen darum nichts an.
  static let eventRunBlockedTools: Set<String> = ["add_task", "remind_me", "add_note"]

  private var nowText: String { LocalTime.format(clock.now()) }

  private func enabledEventJobs() -> [Job] {
    ((try? store.jobs.list()) ?? []).filter { $0.enabled && $0.rule.isEvent }
  }

  // MARK: Takt

  /// Aus `packageFourTick`: Termine, Ordner, Sammelmeldungen, Aufräumen.
  func eventTriggerTick(events: [CalendarEvent]) async {
    let now = clock.now()
    pruneJobFiresIfDue(now)
    let since = p4.eventCheckedAt ?? now.addingTimeInterval(-60)
    p4.eventCheckedAt = now
    let jobs = enabledEventJobs()
    guard !jobs.isEmpty else { return }
    let slept = now.timeIntervalSince(since) > EventTriggers.sleepGap
    for job in jobs {
      switch job.rule {
      case .eventStart, .eventEnd:
        let hits = eventObservations(job, events: events, since: since, now: now)
        if slept {
          for o in hits { recordFire(job, o, .stopped, "verpasst (Mac schlief)") }
        } else {
          dispatchObservations(job, hits)
        }
      case .folder(let path):
        _ = await folderTick(job, path: path, now: now, force: false)
      default: break
      }
    }
    bundleTick(jobs, now: now)
  }

  private func eventObservations(_ job: Job, events: [CalendarEvent], since: Date, now: Date) -> [TriggerObservation] {
    var hits: [(Date, TriggerObservation)] = []
    for e in events where !e.allDay && !LocalTime.isDateOnly(e.start) && e.declined != true {
      guard let start = LocalTime.parse(e.start) else { continue }
      let o: TriggerObservation, at: Date
      switch job.rule {
      case .eventStart(_, let minutes): o = .eventStart(e); at = start.addingTimeInterval(-Double(minutes) * 60)
      case .eventEnd: o = .eventEnd(e); at = e.end.flatMap(LocalTime.parse) ?? start.addingTimeInterval(3600)
      default: return []
      }
      if at > since, at <= now, EventTriggers.matches(job.rule, o) { hits.append((at, o)) }
    }
    return hits.sorted { $0.0 < $1.0 }.map(\.1)
  }

  private func pruneJobFiresIfDue(_ now: Date) {
    let hour = String(LocalTime.format(now).prefix(13))
    guard p4.firesPrunedHour != hour else { return }
    p4.firesPrunedHour = hour
    try? store.jobs.fires.prune(before: LocalTime.format(now.addingTimeInterval(-30 * 86400)))
  }

  /// Nach dem Entprell-Fenster: entprellte Ereignisse als eine Meldung ohne Modell, nichts geht still verloren.
  private func bundleTick(_ jobs: [Job], now: Date) {
    guard !isEmergencyStopped else { return }
    let repo = store.jobs.fires
    for job in jobs {
      guard let last = (try? repo.lastExecuted(jobId: job.id)) ?? nil, let lastAt = LocalTime.parse(last.at),
            now.timeIntervalSince(lastAt) >= EventTriggers.debounce,
            let held = try? repo.debounced(jobId: job.id, since: last.at), !held.isEmpty else { continue }
      let text = EventTriggers.bundleText(held.map(\.summary))
      let added = (try? repo.add(jobId: job.id, at: nowText, status: .notified, summary: text,
                                 key: JobFiresRepository.bundlePrefix + last.id)) ?? nil
      guard added != nil else { continue }
      modNotifier.send(TabyNotification(title: job.name, body: text))
      emit(.stateChanged)
    }
  }

  // MARK: Beobachtungen entgegennehmen

  /// Aus `refreshMail()` bei Erfolg. Beim ersten Mal je Auftrag nur Grundlinie, danach lösen nur neue Mails aus.
  func noteMailTrigger(_ messages: [MailMessage]) {
    let repo = store.jobs.fires
    for job in enabledEventJobs() {
      guard case .mail = job.rule else { continue }
      let ids = messages.map(\.id)
      guard let state = (try? repo.watchState(jobId: job.id)) ?? nil else {
        try? repo.setWatchState(JobWatchState(jobId: job.id, fingerprint: ids.prefix(EventTriggers.maxSeenMails).joined(separator: "\n"),
                                              checkedAt: nowText))
        recordFire(job, nil, .baseline, "Grundlinie gespeichert", key: "baseline:" + UUID().uuidString.lowercased())
        continue
      }
      let old = state.fingerprint.split(separator: "\n").map(String.init)
      let seen = Set(old)
      let created = LocalTime.parse(job.createdAt)
      let fresh = messages.filter { m in
        guard !seen.contains(m.id) else { return false }
        guard let created, let d = LocalTime.parse(m.date) else { return true }
        return d >= created
      }
      var next = state
      next.fingerprint = (ids.filter { !seen.contains($0) } + old).prefix(EventTriggers.maxSeenMails).joined(separator: "\n")
      next.checkedAt = nowText
      try? repo.setWatchState(next)
      let hits = fresh.sorted { $0.date < $1.date }.map { TriggerObservation.mail($0) }.filter { EventTriggers.matches(job.rule, $0) }
      dispatchObservations(job, hits)
    }
  }

  /// Aus den Fokus-Haken (Start, Ende, manuelles Stoppen).
  func noteFocusTrigger(started: Bool, sessionId: String) {
    let o = TriggerObservation.focus(started: started, sessionId: sessionId)
    for job in enabledEventJobs() where EventTriggers.matches(job.rule, o) { dispatchObservations(job, [o]) }
  }

  /// Mehrere Treffer in einer Runde: nur der jüngste läuft, die übrigen stehen als entprellt im Verlauf.
  private func dispatchObservations(_ job: Job, _ hits: [TriggerObservation]) {
    guard let newest = hits.last else { return }
    for o in hits.dropLast() { recordFire(job, o, isEmergencyStopped ? .stopped : .debounced, EventTriggers.summary(o, rule: job.rule)) }
    let id = UUID().uuidString
    p4.eventRuns[id] = Task { @MainActor [weak self] in
      await self?.fireEventJob(job, newest)
      self?.p4.eventRuns[id] = nil
    }
  }

  /// Wartet auf laufende Ereignis-Läufe (Prüfungen).
  func settleEventRuns() async {
    while !p4.eventRuns.isEmpty {
      for t in Array(p4.eventRuns.values) { await t.value }
    }
  }

  @discardableResult
  private func recordFire(_ job: Job, _ o: TriggerObservation?, _ status: JobFireStatus, _ summary: String, key: String? = nil) -> JobFire? {
    let k = key ?? o.map(EventTriggers.key) ?? UUID().uuidString
    return (try? store.jobs.fires.add(jobId: job.id, at: nowText, status: status, summary: summary, key: k)) ?? nil
  }

  // MARK: Ausführen

  /// Entscheidet im Code und führt dann aus. Bis zum ersten `await` läuft alles ohne Unterbrechung,
  /// so bleibt die Reihenfolge (Entprellen) in einer Runde fest.
  func fireEventJob(_ job: Job, _ o: TriggerObservation) async {
    let repo = store.jobs.fires
    let key = EventTriggers.key(o)
    if (try? repo.exists(jobId: job.id, key: key)) == true { return }
    let summary = EventTriggers.summary(o, rule: job.rule)
    // Notaus: nichts ausführen und später nicht nachholen.
    if isEmergencyStopped { _ = try? repo.add(jobId: job.id, at: nowText, status: .stopped, summary: summary, key: key); return }
    let now = clock.now()
    let last = ((try? repo.lastExecuted(jobId: job.id)) ?? nil).flatMap { LocalTime.parse($0.at) }
    let inHour = (try? repo.countSince(LocalTime.format(now.addingTimeInterval(-3600)))) ?? 0
    let maxPerHour = settings.eventJobsMaxPerHour  // jedes Mal frisch: der Nutzer bestimmt die Obergrenze
    switch EventTriggers.decide(lastFireAt: last, firesLastHour: inHour, maxPerHour: maxPerHour, now: now) {
    case .debounced:
      _ = try? repo.add(jobId: job.id, at: nowText, status: .debounced, summary: summary, key: key)
      return
    case .capped:
      _ = try? repo.add(jobId: job.id, at: nowText, status: .capped, summary: summary, key: key)
      let hour = String(LocalTime.format(now).prefix(13))
      if p4.cappedFlashHour != hour {
        p4.cappedFlashHour = hour
        modNotifier.send(TabyNotification(title: "Auslöser gedrosselt", body: "\(inHour) in der letzten Stunde."))
      }
      return
    case .run: break
    }
    guard let fire = (try? repo.add(jobId: job.id, at: nowText, status: .ran, summary: summary, key: key)) ?? nil else { return }
    let startedAt = nowText
    var ok = true
    var body = summary
    let prompt = job.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    if prompt.isEmpty {
      try? repo.setStatus(fire.id, .notified)  // nur melden: kein Modell
    } else {
      let result = await runJob(job, trigger: EventTriggers.modelContext(o))
      ok = result.ok
      body = result.output ?? (result.ok ? "Auftrag erledigt." : "Auftrag fehlgeschlagen.")
      try? repo.setStatus(fire.id, ok ? .ran : .failed)
      _ = try? store.jobs.addRun(jobId: job.id, scheduledFor: startedAt, startedAt: startedAt, status: ok ? .ok : .error, output: result.output)
    }
    try? store.jobs.markRan(job.id, at: startedAt)
    modNotifier.send(TabyNotification(title: job.name, body: body))
    audit(actor: AuditActor.job, tool: "job_event_run", confirmed: false, ok: ok, summary: "Auftrag „\(job.name)“ ausgelöst")
    emit(.stateChanged)
  }

  // MARK: Ordner

  enum FolderCheck: Equatable { case missing, baseline, unchanged, settling, changed }

  /// Prüft einen Ordner (höchstens alle 60 s je Auftrag). Eine Änderung zählt erst, wenn sie 30 s stabil ist;
  /// `force` („Jetzt prüfen“) wartet nicht.
  @discardableResult
  func folderTick(_ job: Job, path: String, now: Date, force: Bool) async -> FolderCheck {
    if !force, let last = p4.folderChecked[job.id], now.timeIntervalSince(last) < EventTriggers.folderEvery { return .unchanged }
    p4.folderChecked[job.id] = now
    let repo = store.jobs.fires
    let entries: [EventTriggers.FolderEntry]? = await Blocking.run { EventTriggers.scanFolder(path) }
    let state = (try? repo.watchState(jobId: job.id)) ?? nil
    guard let entries else {
      var st = state ?? JobWatchState(jobId: job.id, fingerprint: "")
      st.error = "Ordner nicht gefunden"; st.checkedAt = nowText
      try? repo.setWatchState(st)
      return .missing
    }
    let lines = EventTriggers.folderLines(entries)
    let joined = lines.joined(separator: "\n")
    let fp = SHA256.hash(data: Data(joined.utf8)).map { String(format: "%02x", $0) }.joined()
    guard var st = state, !st.fingerprint.isEmpty else {
      try? repo.setWatchState(JobWatchState(jobId: job.id, fingerprint: fp, excerpt: joined, checkedAt: nowText))
      recordFire(job, nil, .baseline, "Grundlinie gespeichert", key: "baseline:" + UUID().uuidString.lowercased())
      p4.folderPending[job.id] = nil
      return .baseline
    }
    st.checkedAt = nowText; st.error = nil
    if fp == st.fingerprint {
      p4.folderPending[job.id] = nil
      try? repo.setWatchState(st)
      return .unchanged
    }
    if !force {
      guard let p = p4.folderPending[job.id], p.fingerprint == fp, now.timeIntervalSince(p.since) >= EventTriggers.folderSettle else {
        if p4.folderPending[job.id]?.fingerprint != fp { p4.folderPending[job.id] = (fp, now) }
        try? repo.setWatchState(st)
        return .settling
      }
    }
    let changed = EventTriggers.changedNames(old: st.excerpt.split(separator: "\n").map(String.init), new: lines)
    st.fingerprint = fp; st.excerpt = joined; st.changedAt = nowText
    try? repo.setWatchState(st)
    p4.folderPending[job.id] = nil
    dispatchObservations(job, [.folder(path: path, changed: changed, fingerprint: fp)])
    return .changed
  }

  /// „Jetzt prüfen“ in den Einstellungen: nur Ordner (Webseiten kommen mit Paket B).
  public func checkJobNow(_ id: String) async -> ToolResult<String> {
    guard let job = (try? store.jobs.get(id)) ?? nil else { return .failure(code: "NOT_FOUND", error: "Auftrag nicht gefunden.") }
    guard case .folder(let path) = job.rule else {
      return .failure(code: "NOT_SUPPORTED", error: "Jetzt prüfen gibt es nur für Ordner und Webseiten.")
    }
    if isEmergencyStopped { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    switch await folderTick(job, path: path, now: clock.now(), force: true) {
    case .missing: return .ok("Ordner nicht gefunden.")
    case .baseline: return .ok("Stand gemerkt. Ab jetzt zählen Änderungen.")
    case .changed: return .ok("Änderung gefunden.")
    case .unchanged, .settling: return .ok("Keine Änderung.")
    }
  }
}
