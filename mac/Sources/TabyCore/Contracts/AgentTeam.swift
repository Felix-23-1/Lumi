// Agententeam-Dashboard (Plan Z2, Stufe 1): Aufträge an das Team, Rückmeldungen zurück. Verträge ändert nur der Orchestrator.
import Foundation

public enum TeamJobStatus: String, Codable, Sendable, CaseIterable {
  /// An das Dashboard übergeben, noch keine Rückmeldung.
  case sent
  /// Das Team braucht eine Auskunft (Rückfrage steht im Dashboard).
  case waiting
  case done
  case rejected
  /// Das Dashboard hat einen Mail-Entwurf freigegeben („freigegeben“): Lumi zeigt ihn zur Prüfung, gesendet wird erst nach der Karte.
  case approved
  /// Das Dashboard meldet „fehler“ (Senden dort fehlgeschlagen); der Grund steht in `answer`.
  case failed
}

/// Mail-Entwurf des Agententeams (Fremdtext). Lumi sendet ihn nur nach einer Bestätigungskarte mit vollem Text.
public struct TeamMailDraft: Codable, Equatable, Sendable {
  public var to: [String]
  public var subject: String
  public var body: String
  /// Bezug der Antwort (`antwort_auf`), nil = neue Mail.
  public var inReplyTo: String?
  /// Schon über den Mailzugang gesendet (Lumi meldet nichts ans Dashboard).
  public var sent: Bool
  public init(to: [String], subject: String, body: String, inReplyTo: String? = nil, sent: Bool = false) {
    self.to = to; self.subject = subject; self.body = body; self.inReplyTo = inReplyTo; self.sent = sent
  }
}

/// Ein Auftrag an das Agententeam. `text` ist, was Lumi gesendet hat; `answer` und `question` sind Text der Agenten (fremd).
public struct TeamJob: Codable, Equatable, Identifiable, Sendable {
  /// Kennung im Dashboard.
  public var id: String
  /// Lumi-Aufgabe, aus der der Auftrag entstand (nil = aus dem Chat).
  public var taskId: String?
  public var text: String
  /// Agent, falls gewählt; sonst das Team.
  public var agent: String?
  public var status: TeamJobStatus
  /// Antwort der Agenten (Fremdtext), leer solange offen.
  public var answer: String
  /// Offene Rückfrage der Agenten (Fremdtext), leer wenn keine.
  public var question: String
  /// Lokale zonenlose ISO-Zeit der letzten Änderung.
  public var updatedAt: String
  /// Freigegebener Mail-Entwurf (Status `approved`), nil wenn keiner da ist.
  public var draft: TeamMailDraft?
  public init(id: String, taskId: String? = nil, text: String, agent: String? = nil, status: TeamJobStatus = .sent,
              answer: String = "", question: String = "", updatedAt: String = "", draft: TeamMailDraft? = nil) {
    self.draft = draft
    self.id = id; self.taskId = taskId; self.text = text; self.agent = agent; self.status = status
    self.answer = answer; self.question = question; self.updatedAt = updatedAt
  }
}

/// Eine Auswahl-Option einer Freigabe oder Rückfrage des Dashboards.
public struct TeamApprovalOption: Codable, Equatable, Identifiable, Sendable {
  public var id: String
  public var label: String
  public init(id: String, label: String) { self.id = id; self.label = label }
}

/// Offene Freigabe oder Rückfrage im Dashboard (Plan Z2, Stufe 2). Text und Agent sind Fremdtext.
public struct TeamApproval: Codable, Equatable, Identifiable, Sendable {
  public var id: String
  /// Prüfsumme des Dashboards; Entscheidungen gelten nur für genau diese Fassung.
  public var checksum: String
  public var text: String
  public var agent: String
  /// Rückfrage der Agenten (Lumi kann sie nur ablehnen) statt einer Freigabe zum Versenden.
  public var isQuestion: Bool
  /// Enthält Inhalte Dritter: Lumi zeigt sie nur an, entschieden wird im Dashboard.
  public var thirdParty: Bool
  public var options: [TeamApprovalOption]
  /// Das Dashboard sagt ausdrücklich „nur im Dashboard“ (`nur_im_dashboard`): Lumi zeigt dann keine Entscheiden-Knöpfe außer „Ablehnen“.
  public var dashboardOnly: Bool
  /// Nummer des zugehörigen Auftrags im Dashboard (`aufgabe`), falls genannt.
  public var job: String?
  public init(id: String, checksum: String, text: String, agent: String = "", isQuestion: Bool = false, thirdParty: Bool = false,
              options: [TeamApprovalOption] = [], dashboardOnly: Bool = false, job: String? = nil) {
    self.job = job
    self.id = id; self.checksum = checksum; self.text = text; self.agent = agent
    self.isQuestion = isQuestion; self.thirdParty = thirdParty; self.options = options; self.dashboardOnly = dashboardOnly
  }
}

/// Grenzen für Team-Chat und Call (Stufe 4 und 5); die Oberfläche zeigt sie, der Kern setzt sie durch.
public enum TeamChatLimits {
  public static let maxChat = 2000
  public static let maxCall = 500
}

/// Eine Zeile im Team-Chat oder im Call. Alles außer `id` ist Fremdtext (nur anzeigen, nie ausführen, nie dem Modell geben).
public struct TeamChatMessage: Codable, Equatable, Identifiable, Sendable {
  public var id: String
  /// Absender (Agent oder Mensch), leer wenn unbekannt.
  public var from: String
  public var text: String
  /// Zeit wie vom Dashboard geliefert (meist ISO), leer wenn unbekannt.
  public var time: String
  public init(id: String, from: String = "", text: String, time: String = "") {
    self.id = id; self.from = from; self.text = text; self.time = time
  }
}

/// Stand des Calls im Dashboard (Stufe 5). `title` und `lines` sind Fremdtext.
public struct TeamCallState: Codable, Equatable, Sendable {
  public var running: Bool
  public var title: String
  /// Letzte Zeilen, älteste zuerst (leer, solange kein Call läuft).
  public var lines: [TeamChatMessage]
  public init(running: Bool, title: String = "", lines: [TeamChatMessage] = []) {
    self.running = running; self.title = title; self.lines = lines
  }
}
