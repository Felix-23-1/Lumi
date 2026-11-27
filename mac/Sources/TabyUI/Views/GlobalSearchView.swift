// Suche über Aufgaben, Notizen, Termine und Dateien; erreichbar über die Lupe in jedem Reiter der Notch.
import AppKit
import SwiftUI
import TabyCore

struct GlobalSearchView: View {
  let onClose: () -> Void
  @EnvironmentObject private var model: AppModel
  @State private var query = ""
  @State private var hits: [SearchHit] = []
  @State private var files: [FileHit] = []
  @State private var fileNotes: [String: String] = [:]

  private var appleOn: Bool {
    guard let s = model.state else { return false }
    return FileSearch.appleActive(model: s.settings.llmModel, available: s.appleIntelligenceAvailable)
  }

  var body: some View {
    SearchPanel(query: $query, hits: hits, files: files, appleOn: appleOn, fileNotes: fileNotes,
                onSummarize: summarize, onOpen: openHit, onClose: onClose)
      .task(id: query) { await runSearch() }
  }

  private func runSearch() async {
    let q = query.trimmingCharacters(in: .whitespaces)
    guard !q.isEmpty else { hits = []; files = []; return }
    // Verzögerung: tippt man weiter, wird diese Aufgabe abgebrochen und nicht gesucht.
    try? await Task.sleep(nanoseconds: ViewSupportLogic.debounceNanos)
    guard !Task.isCancelled else { return }
    hits = await model.services.search(q)
    guard !Task.isCancelled else { return }
    files = await model.services.findFiles(q)
  }

  private func summarize(_ file: FileHit) {
    fileNotes[file.path] = "Fasst zusammen…"
    Task {
      let r = await model.services.summarizeFile(file.path)
      fileNotes[file.path] = r.value ?? r.errorMessage ?? "Zusammenfassung nicht möglich."
    }
  }

  /// Suchtreffer öffnet seinen Reiter in der Notch und schließt die Suche.
  private func openHit(_ hit: SearchHit) {
    // Vault-Treffer: die Markdown-Datei in der Standard-App öffnen (id trägt den Pfad).
    if hit.id.hasPrefix(CoreServices.vaultHitPrefix) {
      onClose()
      NSWorkspace.shared.open(URL(fileURLWithPath: String(hit.id.dropFirst(CoreServices.vaultHitPrefix.count))))
      return
    }
    // Mail- und Chat-Treffer kommen als Notiz-Art mit Präfix (Vertrag kennt keine eigene Art).
    let tab: TabyTab? = hit.title.hasPrefix("Mail: ") ? .mail
      : hit.title.hasPrefix("Chat: ") ? .messages : ViewSupportLogic.tab(for: hit.kind)
    guard let tab else { return }
    onClose()
    // Direkt zur Aufgabe bzw. Notiz springen, nicht nur den Reiter öffnen.
    if tab == .tasks { model.focusedTaskId = hit.id }
    if tab == .notes { model.focusedNoteId = hit.id }
    model.onOpenTab?(tab)
  }
}
