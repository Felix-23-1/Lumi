// Chats „für immer“ löschen (Bauplan O, Paket 3). Reihenfolge: Turn und Karten des Chats beenden → Zeilen in EINER Transaktion löschen →
// Rückgängig-Stapel säubern → WAL leeren → Zusammenfassungen im Vault ausschneiden → Relay-Kopie neu schieben.
// App-Sicherungen werden NICHT umgeschrieben (Entscheidung des Nutzers); der Bericht nennt, wann der Chat auch dort verschwunden ist.
// Bleibt bewusst: angelegte Aufgaben/Notizen, ins Vault gesicherte Chats und Dokumente, `action_log`/`audit_log`.
import Foundation

extension CoreServices {
  /// Tag, an dem der Chat auch aus der letzten automatischen Sicherung verschwunden ist (Sicherungen ab `since` enthalten ihn bis dahin).
  /// shortcut: „enthält den Chat“ = Sicherung entstand nach seiner ersten Nachricht; die Dateien werden nicht geöffnet.
  /// Die Rotation löscht erst beim nächsten Tagesbackup, und die neueste Sicherung bleibt immer; das Datum ist die früheste Zusage.
  func backupsExpireAt(since: String?) -> String? {
    guard let dir = backupDirectory(), let since else { return nil }
    let days = max(1, settings.backupRetentionDays)
    guard let newest = DatabaseBackup.backups(dir: dir).last(where: { BackupNames.createdAt($0) >= since }) else { return nil }
    return StoreDates.shiftDateOnly(DatabaseBackup.day(of: newest), days)
  }

  /// Wie viele Gesprächs-Dateien im Vault keine Marke tragen (von vor den Chats): sie lassen sich keinem Chat zuordnen und bleiben liegen.
  /// Der Lösch-Dialog nennt das. Vertragswunsch: `ChatDeleteReport.unmarkedSummaryFiles`.
  public func unmarkedConversationFiles() async -> Int {
    let root = settings.markdownVaultPath
    guard !root.isEmpty else { return 0 }
    let lumi = Self.vaultLumiFolder(settings.vaultWriteFolder)
    return await Blocking.run { (try? ConversationSections.cutFiles(root: root, lumiFolder: lumi, ids: [])) ?? .init() }.legacyFiles
  }

  // MARK: - Turn und Karten

  /// Beendet alles, was zu diesem Chat läuft oder wartet, und wartet, bis der Turn wirklich zu Ende ist (sonst schriebe er nach dem Löschen weiter).
  /// Gibt zurück, ob ein laufender oder wartender Turn abgebrochen wurde.
  private func stopThreadWork(_ id: String) async -> Bool {
    let rt = chatRuntime
    var stopped = false
    for w in rt.waiters where w.thread == id { cancelWaiterNow(w.id); stopped = true }
    for card in pending where confirmations.cardThread[card.confirmation.id] == id {
      let cardId = card.confirmation.id
      pending.removeAll { $0.confirmation.id == cardId }
      confirmations.auto.remove(cardId)
      confirmations.cardThread[cardId] = nil
      telegramReadRuns[cardId] = nil
      confirmations.waiters.removeValue(forKey: cardId)?
        .resume(returning: Self.decisionFailure(code: "CANCELLED", error: "Der Chat wurde gelöscht. Nichts wurde ausgeführt."))
    }
    confirmations.remembered[id] = nil
    if rt.runningThread == id {
      stopped = true
      rt.turnCancel[id]?()
      // Der Turn gibt seinen Platz erst frei, wenn er fertig ist; höchstens ~5 s warten (kein Zeitlesen: die Uhr bleibt unberührt).
      for _ in 0..<250 where rt.runningThread == id { try? await Task.sleep(nanoseconds: 20_000_000) }
    }
    confirmations.held.removeAll { $0.thread == id }
    rt.stopped.remove(id); rt.titleTried.remove(id)
    if rt.pendingNew == id { rt.pendingNew = nil }
    if rt.activeThread == id { rt.activeThread = ChatThreadRepository.mainId; resolveCardWaitsOutside(rt.activeThread) }
    return stopped
  }

  private func cancelWaiterNow(_ id: UUID) {
    guard let i = chatRuntime.waiters.firstIndex(where: { $0.id == id }) else { return }
    chatRuntime.waiters.remove(at: i).cont.resume(throwing: CancellationError())
  }

  /// Nimmt Zeilen gelöschter Chats aus „Verlauf geleert“-Einträgen des Rückgängig-Stapels (`nil` = alle Einträge dieser Art).
  private func purgeClearedChatUndo(messageIds: Set<String>?) {
    timersUndo.undo = timersUndo.undo.compactMap { e in
      guard case .clearedChat(let rows) = e.snapshot else { return e }
      guard let messageIds else { return nil }
      let kept = rows.filter { !messageIds.contains($0.id) }
      if kept.count == rows.count { return e }
      return kept.isEmpty ? nil : UndoEntry(snapshot: .clearedChat(kept), label: e.label, at: e.at)
    }
  }

  // MARK: - TabyServices

  public func chatDelete(_ id: String) async -> ToolResult<ChatDeleteReport> {
    guard id != ChatThreadRepository.mainId else {
      return .failure(code: "MAIN", error: "Der Hauptchat bleibt bestehen und wird nur geleert („Verlauf leeren“).")
    }
    guard store.chatThreads.exists(id) else {
      guard chatRuntime.pendingNew == id else { return .failure(code: "NOT_FOUND", error: "Diesen Chat gibt es nicht mehr.") }
      _ = await stopThreadWork(id)   // ein neuer Chat ohne Zeile: nichts gespeichert, nur die Ansicht zurücksetzen
      emit(.stateChanged)
      return .ok(ChatDeleteReport())
    }
    return await purgeChats([id], everything: false)
  }

  public func chatDeleteAll() async -> ToolResult<ChatDeleteReport> {
    let ids = store.chatThreads.list().map(\.id).filter { $0 != ChatThreadRepository.mainId } + [ChatThreadRepository.mainId]
    return await purgeChats(ids, everything: true)
  }

  private func purgeChats(_ ids: [String], everything: Bool) async -> ToolResult<ChatDeleteReport> {
    var report = ChatDeleteReport()
    let since = ids.compactMap { store.chatThreads.firstSeen($0) }.min()
    for id in ids { if await stopThreadWork(id) { report.cancelledTurn = true } }
    var gone = Set<String>()
    for id in ids {
      guard let rows = store.chatThreads.purge(id) else {
        return .failure(code: "ERROR", error: "Das Löschen ist fehlgeschlagen. Nichts wurde gelöscht.")
      }
      gone.formUnion(rows)
      report.messages += rows.count
    }
    purgeClearedChatUndo(messageIds: everything ? nil : gone)
    try? store.db.execute("PRAGMA wal_checkpoint(TRUNCATE);")
    report.backupsExpireAt = backupsExpireAt(since: since)
    emit(.stateChanged)
    let vaultProblem = await removeVaultSections(ids: everything ? nil : Set(ids), report: &report)
    if settings.connections.relayAssistant, let key = relay.lastSnapshotKey {
      await relayPushSnapshot(tasks: (try? store.tasks.list()) ?? [], settings, key: key)   // gelöschte Zeilen fallen aus der Kopie
    }
    changed()
    if let vaultProblem { return vaultProblem }
    return .ok(report)
  }

  /// Schneidet die Gesprächs-Abschnitte aus dem Vault. Notaus: nichts wird geschrieben (Fehler LOCKED), die Datenbank ist trotzdem schon bereinigt.
  private func removeVaultSections(ids: Set<String>?, report: inout ChatDeleteReport) async -> ToolResult<ChatDeleteReport>? {
    let root = settings.markdownVaultPath
    guard !root.isEmpty else { return nil }
    do { try requireNotStopped() } catch {
      return .failure(code: "LOCKED", error: "Der Chat ist gelöscht. Seine Zusammenfassung im Obsidian-Ordner bleibt, solange der Notaus gilt (dort wird nichts geschrieben).")
    }
    let lumi = Self.vaultLumiFolder(settings.vaultWriteFolder)
    do {
      let cut = try await Blocking.run { try ConversationSections.cutFiles(root: root, lumiFolder: lumi, ids: ids) }
      report.vaultSections = cut.sections
      if cut.files > 0 { await syncVaultIndex(force: true) }
      return nil
    } catch {
      return .failure(code: "VAULT", error: "Der Chat ist gelöscht. Seine Zusammenfassung im Obsidian-Ordner konnte nicht entfernt werden (Ordner nicht sicher oder nicht erreichbar).")
    }
  }
}
