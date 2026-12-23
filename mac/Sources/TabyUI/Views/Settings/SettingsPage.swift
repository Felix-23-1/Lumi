// Seiten der Einstellungen. Die Seitenleiste im eigenen Fenster und die Menüs in der Notch nutzen dieselben Seiten.
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
  case general, notch, model, agents, tasks, rhythm, assistant, privacy
  case connections, music, network, connect, jobs, shortcuts, updates
  var id: String { rawValue }
  /// Seite, die beim Öffnen gewählt wird (z. B. aus dem Chat zum Datenschutz); danach leer.
  @MainActor static var requested: SettingsPage?
  /// Löst aus, wenn Einstellungen schon offen sind und eine Seite gewünscht wird (Menüleiste).
  static let openNotification = Notification.Name("taby.settings.open")
  /// Seitenleiste in vier Gruppen; alle Seiten sind immer sichtbar.
  static let sections: [(label: String, pages: [SettingsPage])] = [
    ("Lumi", [.general, .notch, .rhythm, .tasks, .shortcuts]),
    ("Assistent", [.model, .assistant, .agents, .jobs, .privacy]),
    ("Verbindungen", [.connections, .music, .network, .connect]),
    ("System", [.updates]),
  ]

  var title: String {
    switch self {
    case .general: "Allgemein"
    case .notch: "Notch"
    case .model: "KI-Modell"
    case .agents: "Agenten"
    case .tasks: "Aufgaben"
    case .rhythm: "Tagesablauf"
    case .assistant: "Stimme & Persönlichkeit"
    case .privacy: "Datenschutz"
    case .connections: "Verbindungen"
    case .music: "Musik"
    case .network: "Netzwerk"
    case .connect: "Export & Schnittstellen"
    case .jobs: "Aufträge"
    case .shortcuts: "Tastenkürzel"
    case .updates: "Updates"
    }
  }

  /// Ein Satz unter der Überschrift jeder Seite.
  var summary: String {
    switch self {
    case .general: "Darstellung, Start, Chatverlauf, Reiter in der Notch und Sicherungen."
    case .notch: "Was die geschlossene Notch zeigt: Wohnort, eigener Text und durchrollende Zeilen."
    case .model: "Welches KI-Modell Lumi nutzt, mit welchem Schlüssel und was es kostet."
    case .agents: "Welcher Agent arbeitet, wie er sich anmeldet und wo seine Grenzen sind."
    case .tasks: "Kategorien für Aufgaben und Ordner: eigene Namen, Symbole und Reihenfolge."
    case .rhythm: "Wann Lumi plant, dich am Abend fragt und wann Fokus und „Nicht stören“ gelten."
    case .assistant: "Stimme, Persönlichkeit, Vorgaben und was Lumi sich merkt."
    case .privacy: "Was Lumi speichert, wohin Daten gehen und was im Protokoll steht."
    case .connections: "Alle Dienste auf einen Blick: Kalender, Erinnerungen, Mail, Notion, Spotify und mehr, verbunden, aus oder mit Problem."
    case .music: "Liedtext, Effekt, YouTube und Wunsch-Dienst für die Musikseite. Spotify verbindest du unter Verbindungen."
    case .network: "Netzwerk-Werkzeuge und der Wächter für neue Geräte und Ausfälle."
    case .connect: "Markdown-Export, Schnittstelle für andere KI-Programme und fremde MCP-Server."
    case .jobs: "Geplante Aufträge, die Lumi zu festen Zeiten ausführt."
    case .shortcuts: "Tastenkürzel, mit denen du Lumi von überall bedienst."
    case .updates: "Lumi auf die neueste Version bringen."
    }
  }

  var symbol: String {
    switch self {
    case .general: "slider.horizontal.3"
    case .notch: "menubar.rectangle"
    case .model: "cpu"
    case .agents: "sparkles.rectangle.stack"
    case .tasks: "checklist"
    case .rhythm: "moon.stars"
    case .assistant: "person.wave.2"
    case .privacy: "hand.raised"
    case .connections: "link"
    case .music: "music.note"
    case .network: "network"
    case .connect: "point.3.connected.trianglepath.dotted"
    case .jobs: "clock.arrow.circlepath"
    case .shortcuts: "command"
    case .updates: "arrow.down.circle"
    }
  }
}

/// Einstieg aus der Menüleiste: wählt die Seite, auch wenn das Einstellungsfenster schon offen ist.
public enum SettingsEntry {
  @MainActor public static func showUpdates() { show(.updates) }

  @MainActor static func show(_ page: SettingsPage) {
    SettingsPage.requested = page
    NotificationCenter.default.post(name: SettingsPage.openNotification, object: nil)
  }
}

/// Wo die Einstellungen stehen: kompakt in der Notch oder im eigenen Fenster mit Seitenleiste.
enum SettingsLayout {
  case compact, window
  /// Nur die Verbindungen, eingebettet in die Seite „Erweiterungen“ des Chats (dieselbe Ansicht wie Einstellungen › Verbindungen).
  case embedded
}

// MARK: - Suche

extension SettingsPage {
  /// Stichworte der Seite für die Suche (Namen von Schaltern, Karten und Diensten, wie sie auf der Seite stehen).
  var keywords: [String] {
    switch self {
    case .general: ["Darstellung", "Thema", "Ruhig dunkel", "Pfirsich", "Salbei", "Fliederwolke", "Rosenerde", "Pflaumenabend",
                    "Innenfläche als Karte", "Hell", "Dunkel", "Start", "Chatverlauf", "Reiter", "Lizenz", "Lizenzschlüssel",
                    "Sicherungen", "Backup", "Diagnose"]
    case .notch: ["Geschlossene Notch", "Wohnort", "Wetter", "Eigener Text", "Durchrollende Zeilen"]
    case .model: ["OpenRouter", "Modell", "API-Schlüssel", "Schlüssel", "Ollama", "LM Studio", "Apple Intelligence",
                  "Eigener Anbieter", "Kosten", "Verbrauch", "Briefing-Modell"]
    case .agents: ["Claude Code", "Agent", "Anmelden", "Login", "Lumi Agenten", "Arbeitsordner", "Grenzen", "Sandbox"]
    case .tasks: ["Kategorien", "Ordner", "Symbole", "Reihenfolge"]
    case .rhythm: ["Tagesstart", "Feierabend", "Planung", "Arbeitszeiten", "Freie Tage", "Fokus", "Nicht stören"]
    case .assistant: ["Stimme", "Sprechen", "Persönlichkeit", "Ton", "Vorgaben", "Gedächtnis", "Merken", "Diktat"]
    case .privacy: ["Datenschutz", "Nur lokal", "Protokoll", "Einwilligung", "Cloud", "Daten"]
    case .connections: ["Kalender", "Kalenderquellen", "Apple Kalender", "Google", "Microsoft", "Outlook", "CalDAV", "ICS",
                        "Apple Erinnerungen", "Erinnerungen", "Konten", "Spotify", "Musik verbinden", "Mail", "Apple Mail", "IMAP", "Notion", "Notion-Aufgaben", "Telegram", "Lumi unterwegs", "Eigener Server", "lumi-relay", "Relay", "Hermes", "Aufträge an Hermes",
                        "Webhooks", "n8n", "Zapier", "Element", "Matrix", "Slack", "Teams", "iMessage", "Tailscale",
                        "PIN", "Erinnerungen per Telegram", "Apple Notizen", "Kurzbefehle"]
    case .music: ["Liedtext", "Effekt", "YouTube", "Wunsch-Dienst"]
    case .network: ["Netzwerk", "Wächter", "Geräte", "Ausfälle", "WLAN"]
    case .connect: ["Export", "Markdown", "MCP", "Schnittstelle", "Obsidian", "Vault"]
    case .jobs: ["Aufträge", "Geplant", "Zeitplan"]
    case .shortcuts: ["Tastenkürzel", "Kurzbefehl", "Taste", "Sprechen-Taste"]
    case .updates: ["Update", "Aktualisieren", "Version", "Neueste Version"]
    }
  }

  /// Treffer für die Suche: je Seite höchstens ein Eintrag, mit dem gefundenen Stichwort (oder dem Seitentitel).
  /// Groß-/Kleinschreibung und Umlaute zählen nicht („lizenz“ findet „Lizenzschlüssel“, „stoeren“ nicht – „storen“ schon).
  static func search(_ query: String) -> [(page: SettingsPage, hit: String)] {
    func norm(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
    let q = norm(query.trimmingCharacters(in: .whitespacesAndNewlines))
    guard !q.isEmpty else { return [] }
    return sections.flatMap(\.pages).compactMap { p in
      if norm(p.title).contains(q) { return (p, p.title) }
      if let k = p.keywords.first(where: { norm($0).contains(q) }) { return (p, k) }
      if norm(p.summary).contains(q) { return (p, p.title) }
      return nil
    }
  }
}
