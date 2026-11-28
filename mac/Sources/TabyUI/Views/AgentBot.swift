// Die Agenten als Familie flacher Klumpen im Stil von Lumi: eigene Silhouette und Farbe je Agent,
// zwei längliche Augen, kein Mund. Der Zustand steckt nur in den Augen und in einer leichten Bewegung.
import SwiftUI

public enum AgentKind: String, CaseIterable, Sendable {
  case research, code, mail, tasks, generic

  /// Deutscher Name (Barrierefreiheit, Handbuch).
  public var title: String {
    switch self {
    case .research: "Recherche"
    case .code: "Code"
    case .mail: "Mail"
    case .tasks: "Aufgaben"
    case .generic: "Agent"
    }
  }

  public var color: Color {
    switch self {
    case .research: Color(shellHex: 0xA78BFA)
    case .code: Color(shellHex: 0xF5A524)
    case .mail: Color(shellHex: 0x2DD4BF)
    case .tasks: Color(shellHex: 0x4ADE80)
    case .generic: Color(shellHex: 0x7AA7FF)
    }
  }

  /// Körper im 100er-Raum; `eyeY` ist die Höhe der Augenmitte.
  var shape: (path: Path, eyeY: CGFloat) {
    switch self {
    case .research:
      return (Path(roundedRect: CGRect(x: 10, y: 36, width: 80, height: 44), cornerRadius: 22, style: .continuous), 58)
    case .code:
      let body = Path(roundedRect: CGRect(x: 20, y: 24, width: 60, height: 60), cornerRadius: 13, style: .continuous)
      // Abgeschnittene Ecke oben links.
      return (body.subtracting(Path(CGRect(x: 18, y: 22, width: 18, height: 18))), 56)
    case .mail:
      let body = Path(roundedRect: CGRect(x: 22, y: 44, width: 56, height: 42), cornerRadius: 13, style: .continuous)
      var roof = Path()
      roof.move(to: CGPoint(x: 50, y: 18)); roof.addLine(to: CGPoint(x: 20, y: 50)); roof.addLine(to: CGPoint(x: 80, y: 50))
      roof.closeSubpath()
      let rounded = roof.union(roof.strokedPath(StrokeStyle(lineWidth: 8, lineJoin: .round)))
      return (body.union(rounded), 64)
    case .tasks:
      return (Path(ellipseIn: CGRect(x: 18, y: 24, width: 62, height: 62)), 56)
    case .generic:
      return (Path(roundedRect: CGRect(x: 18, y: 28, width: 64, height: 58), cornerRadius: 24, style: .continuous), 58)
    }
  }
}

public enum AgentBotState: Equatable, Sendable {
  case idle, working, waiting, done, error
}

/// Zustand der Agenten aus dem, was Lumi weiß (rein, prüfbar).
public enum AgentBotLogic {
  /// Mail: Fehler beim Abruf, sonst wartend, solange Mails ungelesen sind.
  public static func mail(unread: Int, error: String?) -> AgentBotState {
    error != nil ? .error : (unread > 0 ? .waiting : .idle)
  }

  /// Aufgaben: wartend, solange etwas überfällig ist.
  public static func tasks(overdue: Int) -> AgentBotState { overdue > 0 ? .waiting : .idle }
}

public struct AgentBot: View {
  let kind: AgentKind
  var state: AgentBotState
  var size: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(kind: AgentKind, state: AgentBotState = .idle, size: CGFloat = 32) {
    self.kind = kind; self.state = state; self.size = size
  }

  /// Nur Arbeit und Warten bewegen sich (sonst keine Bilder pro Sekunde).
  private var animates: Bool { !reduceMotion && (state == .working || state == .waiting) }

  public var body: some View {
    Group {
      if animates {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { ctx in
          canvas(t: ctx.date.timeIntervalSinceReferenceDate)
        }
      } else {
        canvas(t: 0)
      }
    }
    .frame(width: size, height: size)
    .accessibilityElement()
    .accessibilityLabel("\(kind.title)-Agent")
  }

  private func canvas(t: Double) -> some View {
    Canvas { ctx, canvasSize in
      let k = canvasSize.width / 100
      var c = ctx
      c.scaleBy(x: k, y: k)
      AgentBotPainter(kind: kind, state: state, t: t).paint(&c)
    }
  }
}

struct AgentBotPainter {
  let kind: AgentKind
  let state: AgentBotState
  let t: Double
  static let face = Color(shellHex: 0x16161A)

  func paint(_ ctx: inout GraphicsContext) {
    let tau = 2 * Double.pi
    let (body, eyeY) = kind.shape
    var c = ctx
    // Leichtes Atmen beim Arbeiten, Hüpfen beim Warten (um die Grundlinie y = 90).
    let wobble = state == .working ? 0.025 * sin(tau * t / 1.2) : 0
    let bounce = state == .waiting ? -4 * abs(sin(tau * t / 0.9)) : 0
    c.translateBy(x: 50, y: 90 + bounce)
    c.scaleBy(x: 1 + wobble, y: 1 - wobble)
    c.translateBy(x: -50, y: -90)
    c.fill(body, with: .color(kind.color))
    c.fill(Path(ellipseIn: CGRect(x: 30, y: eyeY - 22, width: 14, height: 6)), with: .color(.white.opacity(0.28)))
    eyes(&c, y: eyeY, t: t)
  }

  private func eyes(_ c: inout GraphicsContext, y: CGFloat, t: Double) {
    let tau = 2 * Double.pi
    let look = state == .working ? 5 * sin(tau * t / 1.6) : 0
    let ink = GraphicsContext.Shading.color(Self.face)
    switch state {
    case .idle, .working:
      for x in [39 + look, 61 + look] {
        c.fill(Path(roundedRect: CGRect(x: x - 3.5, y: y - 8, width: 7, height: 16), cornerRadius: 3.5), with: ink)
      }
    case .waiting:
      for x: CGFloat in [39, 61] {
        c.fill(Path(roundedRect: CGRect(x: x - 4, y: y - 11, width: 8, height: 22), cornerRadius: 4), with: ink)
      }
    case .done:
      for x: CGFloat in [39, 61] {
        var p = Path()
        p.move(to: CGPoint(x: x - 7, y: y + 3)); p.addQuadCurve(to: CGPoint(x: x + 7, y: y + 3), control: CGPoint(x: x, y: y - 9))
        c.stroke(p, with: ink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
      }
    case .error:
      for (x, deg) in [(CGFloat(39), 24.0), (CGFloat(61), -24.0)] {
        var e = c
        e.translateBy(x: x, y: y)
        e.rotate(by: .degrees(deg))
        e.fill(Path(roundedRect: CGRect(x: -3.5, y: -8, width: 7, height: 16), cornerRadius: 3.5), with: ink)
      }
    }
  }
}
