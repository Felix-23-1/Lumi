// Konferenzlinks aus Ort, Notizen oder URL eines Termins. Reine Funktion; nur https,
// Host muss genau der Dienst (oder eine echte Subdomain davon) sein, mit passendem Pfad.
import Foundation

public enum MeetingLinks {
  /// Erster erkannte Link: Zoom (`/j/`, `/my/`), Google Meet (`abc-defg-hij`), Teams (`/l/meetup-join/`,
  /// `teams.live.com/meet/`) oder Webex (`/meet/`, `/join/`, `/j.php`, `/wbxmjs/`).
  public static func find(in text: String) -> URL? {
    guard !text.isEmpty else { return nil }
    let ns = text as NSString
    for m in linkExpression.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      var raw = ns.substring(with: m.range)
      while let last = raw.last, ".,;:!?".contains(last) { raw.removeLast() }
      if let url = URL(string: raw), isMeeting(url) { return url }
    }
    return nil
  }

  static func isMeeting(_ url: URL) -> Bool {
    guard url.scheme == "https", url.user == nil, let host = url.host?.lowercased() else { return false }
    let path = url.path.lowercased()
    func on(_ h: String) -> Bool { host == h || host.hasSuffix("." + h) }
    if on("zoom.us") || on("zoomgov.com") { return path.hasPrefix("/j/") || path.hasPrefix("/my/") || path.hasPrefix("/wc/join/") }
    if host == "meet.google.com" {
      return path.range(of: #"^/[a-z]{3}-[a-z]{4}-[a-z]{3}$"#, options: .regularExpression) != nil
    }
    if host == "teams.microsoft.com" { return path.hasPrefix("/l/meetup-join/") || path.hasPrefix("/meet/") }
    if host == "teams.live.com" { return path.hasPrefix("/meet/") }
    if on("webex.com") {
      return ["/meet/", "/join/", "/j.php", "/wbxmjs/", "/webappng/"].contains { path.hasPrefix($0) }
    }
    return false
  }

  private static let linkExpression = try! NSRegularExpression(pattern: #"https://[^\s<>"'\]\)]+"#)
}
