// Verbindungen, die über die Seite „Verbindungen“ eingerichtet werden: Webhooks, Telegram, Apple Notizen,
// Kurzbefehle aus dem Chat, Testphase. Geheimnisse nur im Schlüsselbund.
import Foundation


/// Ein ausgehender Webhook: Lumi ruft ihn nach Bestätigung auf (Werkzeug `call_webhook`).
public struct WebhookConfig: Codable, Equatable, Identifiable, Sendable {
  public var id: String
  /// Anzeigename, z. B. „n8n: Rechnung anlegen“.
  public var name: String
  /// Nur https (http nur für localhost).
  public var url: String
  /// Kurzbeschreibung für das Modell: wofür der Webhook da ist.
  public var purpose: String
  public var enabled: Bool

  public init(id: String, name: String, url: String, purpose: String = "", enabled: Bool = true) {
    self.id = id; self.name = name; self.url = url; self.purpose = purpose; self.enabled = enabled
  }

  /// Schlüsselbund-Konto für ein optionales Geheimnis (Header „Authorization: Bearer …“).
  public var keychainAccount: String { "webhook-\(id)" }
}

/// Was ein freigegebener Telegram-Chat lesen darf. Ein gekapertes Telegram-Konto soll nicht still Mail, Notizen
/// oder Vault abrufen können.
public enum TelegramAccess: String, Codable, CaseIterable, Sendable {
  /// Nur notieren: Aufgaben, Notizen, Termine anlegen (mit den üblichen Bestätigungen); keine Lese-Werkzeuge.
  case captureOnly
  /// Lesen nur nach Bestätigung am Mac (Insel), nie über Telegram selbst. Standard.
  case confirmOnMac
  /// Lesen ohne Nachfrage (altes Verhalten).
  case readAllowed
}

public struct ConnectionSettings: Codable, Equatable, Sendable {
  public var webhooks: [WebhookConfig]
  /// Eingehender Webhook auf 127.0.0.1 (für n8n/Zapier über Tunnel), aus = kein Port offen.
  public var incomingWebhook: Bool
  public var incomingWebhookPort: Int
  /// Telegram-Bot: Token im Schlüsselbund (`telegram-bot-token`); nur diese Chat-IDs dürfen mit Lumi reden.
  public var telegramEnabled: Bool
  public var telegramAllowedChats: [String]
  /// Was Telegram lesen darf; Standard: nur nach Bestätigung am Mac.
  public var telegramAccess: TelegramAccess
  /// Erinnerungen an Termine als Telegram-Nachricht an die freigegebenen Chats.
  public var telegramReminders: Bool
  /// So viele Minuten vor Terminbeginn kommt die Telegram-Erinnerung (5…120).
  public var telegramReminderLead: Int
  /// Sicherheits-PIN ist gesetzt (Hash im Schlüsselbund `telegram-pin`): mit PIN darf Telegram auch senden/schreiben.
  public var telegramPinEnabled: Bool
  /// Sprachnachrichten an den Bot (nur vom eigenen Konto, höchstens 2 Minuten) lokal in Text umwandeln und als Vorschläge zurückschicken. Standard aus.
  public var telegramVoice: Bool
  /// Eigener Relay-Server (lumi-relay, z. B. Ubuntu-VM): übernimmt Telegram-Abruf und Erinnerungen, auch wenn der Mac schläft.
  /// Gemeinsamer Schlüssel nur im Schlüsselbund (`relay-key`).
  public var relayEnabled: Bool
  /// Adresse des Relays, z. B. "http://192.168.1.20:8740" oder eine Tailscale-Adresse. Leer = aus.
  public var relayURL: String
  /// Lumi als MCP-Server übers Netz (z. B. für Hermes auf einer VM): nur auf der Tailscale-Adresse, nur mit Schlüssel
  /// (Schlüsselbund `remote-mcp-token`). Standard aus.
  public var remoteMCPEnabled: Bool
  public var remoteMCPPort: Int
  /// Über das Netz auch schreibende Werkzeuge (Bestätigung am Mac bleibt); Standard nur lesen.
  public var remoteMCPWrite: Bool
  /// Eingehender Webhook zusätzlich auf der Tailscale-Adresse (z. B. n8n auf einer VM); Standard nur 127.0.0.1.
  public var incomingWebhookTailscale: Bool
  /// Unterwegs-Modus: Schläft der Mac, beantwortet lumi-relay Telegram selbst (OpenRouter, Schlüssel nur auf dem
  /// Server) mit einer Kopie von Aufgaben und Terminen; Änderungen trägt Lumi beim Aufwachen per Code ein.
  public var relayAssistant: Bool
  /// Modell für den Server (OpenRouter-Kennung). Leer = Vorgabe des Servers.
  public var relayAssistantModel: String
  /// Hermes-API (OpenAI-kompatibel, z. B. "http://100.x.y.z:8642") für das Werkzeug ask_hermes. Leer = aus.
  /// Schlüssel (`API_SERVER_KEY`) nur im Schlüsselbund (`hermes-api-key`).
  public var hermesApiURL: String
  /// Wann Hermes-Aufträge ohne Rückfrage laufen. Standard: jeder Auftrag wird bestätigt.
  public var hermesConfirm: HermesConfirmMode
  /// Hermes-Antworten als fremde Information (Standard) statt als eigener Text von Lumi.
  public var hermesAnswerForeign: Bool
  /// Hermes fragt Lumi über das Relay: bei wachem Mac weitergereicht, sonst aus der Kopie („Lumi unterwegs“).
  /// Schreiben (Aufgaben anlegen) nur mit `remoteMCPWrite`.
  public var hermesViaRelay: Bool
  /// Agententeam-Dashboard (MCP über HTTP, z. B. "http://100.x.y.z:8788/mcp"). Leer = aus. Schlüssel nur im Schlüsselbund
  /// (`agentteam-key`). Jeder Auftrag wird bestätigt; Antworten der Agenten sind fremder Text.
  public var agentTeamURL: String
  /// Lumi darf auch Freigaben und Rückfragen mit Inhalten Dritter entscheiden (jede Entscheidung mit Karte). Standard aus:
  /// Dann entscheidet Lumi nur Freigaben ohne Dritten-Inhalt, der Rest bleibt im Dashboard (Lumi kann dort nur „nein“).
  public var agentTeamDecideAll: Bool
  /// Mails ans Agententeam weitergeben: aus = nur Absender und Betreff, an = auch der Mailtext. Standard aus.
  public var agentTeamMailFull: Bool
  /// Apple Notizen lesen/anlegen (AppleScript).
  public var appleNotesEnabled: Bool
  /// Lumi darf im Chat Apple-Kurzbefehle starten (jeder Start mit Bestätigung).
  public var shortcutsInChat: Bool
  /// Beginn der Testphase, lokales Datum "yyyy-MM-dd" ("" = noch nicht gestartet). Lizenzschlüssel im Schlüsselbund (`license-key`).
  public var trialStartedOn: String

  public init(webhooks: [WebhookConfig] = [], incomingWebhook: Bool = false, incomingWebhookPort: Int = 8737,
              telegramEnabled: Bool = false, telegramAllowedChats: [String] = [], appleNotesEnabled: Bool = false,
              shortcutsInChat: Bool = true, trialStartedOn: String = "", telegramAccess: TelegramAccess = .confirmOnMac,
              telegramReminders: Bool = false, telegramReminderLead: Int = 15, telegramPinEnabled: Bool = false, telegramVoice: Bool = false,
              relayEnabled: Bool = false, relayURL: String = "", remoteMCPEnabled: Bool = false, remoteMCPPort: Int = 8741,
              remoteMCPWrite: Bool = false, incomingWebhookTailscale: Bool = false, relayAssistant: Bool = false,
              relayAssistantModel: String = "", hermesApiURL: String = "", hermesConfirm: HermesConfirmMode = .manual,
              hermesAnswerForeign: Bool = true, hermesViaRelay: Bool = false, agentTeamURL: String = "",
              agentTeamDecideAll: Bool = false, agentTeamMailFull: Bool = false) {
    self.agentTeamURL = agentTeamURL; self.agentTeamDecideAll = agentTeamDecideAll; self.agentTeamMailFull = agentTeamMailFull
    self.relayAssistant = relayAssistant; self.relayAssistantModel = relayAssistantModel
    self.hermesApiURL = hermesApiURL; self.hermesConfirm = hermesConfirm; self.hermesAnswerForeign = hermesAnswerForeign
    self.hermesViaRelay = hermesViaRelay
    self.relayEnabled = relayEnabled; self.relayURL = relayURL
    self.remoteMCPEnabled = remoteMCPEnabled; self.remoteMCPPort = min(max(remoteMCPPort, 1024), 65535)
    self.remoteMCPWrite = remoteMCPWrite; self.incomingWebhookTailscale = incomingWebhookTailscale
    self.telegramAccess = telegramAccess; self.telegramReminders = telegramReminders
    self.telegramReminderLead = min(max(telegramReminderLead, 5), 120); self.telegramPinEnabled = telegramPinEnabled; self.telegramVoice = telegramVoice
    self.webhooks = webhooks; self.incomingWebhook = incomingWebhook; self.incomingWebhookPort = incomingWebhookPort
    self.telegramEnabled = telegramEnabled; self.telegramAllowedChats = telegramAllowedChats
    self.appleNotesEnabled = appleNotesEnabled; self.shortcutsInChat = shortcutsInChat; self.trialStartedOn = trialStartedOn
  }

  public init(from decoder: Decoder) throws {
    let d = ConnectionSettings()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ k: CodingKeys, _ f: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? f }
    webhooks = v(.webhooks, d.webhooks); incomingWebhook = v(.incomingWebhook, d.incomingWebhook)
    incomingWebhookPort = min(max(v(.incomingWebhookPort, d.incomingWebhookPort), 1024), 65535)
    telegramEnabled = v(.telegramEnabled, d.telegramEnabled); telegramAllowedChats = v(.telegramAllowedChats, d.telegramAllowedChats)
    appleNotesEnabled = v(.appleNotesEnabled, d.appleNotesEnabled); shortcutsInChat = v(.shortcutsInChat, d.shortcutsInChat)
    trialStartedOn = v(.trialStartedOn, d.trialStartedOn)
    telegramAccess = v(.telegramAccess, d.telegramAccess)
    telegramReminders = v(.telegramReminders, d.telegramReminders)
    telegramReminderLead = min(max(v(.telegramReminderLead, d.telegramReminderLead), 5), 120)
    telegramPinEnabled = v(.telegramPinEnabled, d.telegramPinEnabled)
    telegramVoice = v(.telegramVoice, d.telegramVoice)
    relayEnabled = v(.relayEnabled, d.relayEnabled); relayURL = v(.relayURL, d.relayURL)
    remoteMCPEnabled = v(.remoteMCPEnabled, d.remoteMCPEnabled)
    remoteMCPPort = min(max(v(.remoteMCPPort, d.remoteMCPPort), 1024), 65535)
    remoteMCPWrite = v(.remoteMCPWrite, d.remoteMCPWrite)
    incomingWebhookTailscale = v(.incomingWebhookTailscale, d.incomingWebhookTailscale)
    relayAssistant = v(.relayAssistant, d.relayAssistant); relayAssistantModel = v(.relayAssistantModel, d.relayAssistantModel)
    hermesApiURL = v(.hermesApiURL, d.hermesApiURL)
    hermesConfirm = v(.hermesConfirm, d.hermesConfirm)
    hermesAnswerForeign = v(.hermesAnswerForeign, d.hermesAnswerForeign)
    hermesViaRelay = v(.hermesViaRelay, d.hermesViaRelay)
    agentTeamURL = v(.agentTeamURL, d.agentTeamURL)
    agentTeamDecideAll = v(.agentTeamDecideAll, d.agentTeamDecideAll)
    agentTeamMailFull = v(.agentTeamMailFull, d.agentTeamMailFull)
  }
}

/// Bestätigung für Hermes-Aufträge: `manual` fragt jedes Mal, `selfWritten` nur, wenn fremder Inhalt im Spiel ist, `always` nie.
public enum HermesConfirmMode: String, Codable, Sendable, CaseIterable {
  case manual
  case selfWritten
  case always
}
