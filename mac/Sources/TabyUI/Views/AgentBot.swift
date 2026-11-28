// Die Agenten als Familie von Klumpen im Material der Glasperle (Verlauf, Randlicht, Glanzpunkt):
// eigene Silhouette und Farbe je Agent, zwei dunkle Augen mit Lichtpunkten, kein Mund. Der Zustand steckt nur in den Augen und in einer leichten Bewegung.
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

  /// Farbton (OKLCH) in der gemeinsamen Familie mit gleicher Helligkeit und Sättigung.
  var rgb: MascotSkin.RGB {
    switch self {
    case .research: MascotSkin.oklch(MascotSkin.lightness, MascotSkin.chroma, 300)
    case .code: MascotSkin.oklch(MascotSkin.lightness, MascotSkin.chroma, 75)
    case .mail: MascotSkin.oklch(MascotSkin.lightness, MascotSkin.chroma, 190)
    case .tasks: MascotSkin.oklch(MascotSkin.lightness, MascotSkin.chroma, 150)
    case .generic: MascotSkin.oklch(MascotSkin.lightness, MascotSkin.chroma, 255)
    }
  }

  public var color: Color { MascotSkin.color(rgb) }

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
      AgentBotPainter(kind: kind, state: state, t: t, size: size).paint(&c)
    }
  }
}

struct AgentBotPainter {
  let kind: AgentKind
  let state: AgentBotState
  let t: Double
  /// Kantenlänge in Punkt (klein: ohne Randlicht und zweiten Lichtpunkt).
  var size: CGFloat = 100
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
    let box = body.boundingRect
    MascotSkin.fillSurface(&c, body, rgb: kind.rgb, light: CGPoint(x: box.minX + box.width * 0.35, y: box.minY + box.height * 0.3),
                           radius: max(box.width, box.height) * 0.85)
    if size >= MascotSkin.compactBelow {
      // Randlicht: der Umriss, nur oben links sichtbar.
      let a = CGPoint(x: box.minX, y: box.minY), z = CGPoint(x: box.midX, y: box.midY)
      c.stroke(body, with: .linearGradient(Gradient(colors: [.white.opacity(0.5), .white.opacity(0)]), startPoint: a, endPoint: z),
               style: StrokeStyle(lineWidth: 100 / size))
    }
    let r = max(2.5, 90 / size)
    c.fill(Path(ellipseIn: CGRect(x: box.minX + box.width * 0.3 - r, y: box.minY + box.height * 0.22 - r, width: 2 * r, height: 2 * r)),
           with: .color(.white.opacity(0.9)))
    eyes(&c, y: eyeY, t: t)
  }

  private func eyes(_ c: inout GraphicsContext, y: CGFloat, t: Double) {
    let tau = 2 * Double.pi
    let look = state == .working ? 5 * sin(tau * t / 1.6) : 0
    let ink = GraphicsContext.Shading.color(MascotSkin.ink(kind.rgb))
    switch state {
    case .idle, .working:
      for x in [39 + look, 61 + look] { eye(&c, x: x, y: y, rx: 3.9, ry: 8.8, degrees: 0) }
    case .waiting:
      for x: CGFloat in [39, 61] { eye(&c, x: x, y: y, rx: 4.4, ry: 11.6, degrees: 0) }
    case .done:
      for x: CGFloat in [39, 61] {
        var p = Path()
        p.move(to: CGPoint(x: x - 7, y: y + 3)); p.addQuadCurve(to: CGPoint(x: x + 7, y: y + 3), control: CGPoint(x: x, y: y - 9))
        c.stroke(p, with: ink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
      }
    case .error:
      for (x, deg) in [(CGFloat(39), 24.0), (CGFloat(61), -24.0)] { eye(&c, x: x, y: y, rx: 3.9, ry: 8.8, degrees: deg) }
    }
  }

  /// Dunkles Oval mit Lichtpunkten (der zweite nur ab 30 pt).
  private func eye(_ c: inout GraphicsContext, x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat, degrees: Double) {
    var e = c
    e.translateBy(x: x, y: y)
    e.rotate(by: .degrees(degrees))
    e.fill(Path(ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry)), with: .color(MascotSkin.ink(kind.rgb)))
    let compact = size < MascotSkin.compactBelow
    let big = rx * (compact ? 0.5 : 0.4)
    e.fill(Path(ellipseIn: CGRect(x: -rx * 0.3 - big, y: -ry * 0.42 - big, width: 2 * big, height: 2 * big)), with: .color(.white.opacity(0.95)))
    if !compact {
      let small = rx * 0.18
      e.fill(Path(ellipseIn: CGRect(x: rx * 0.3 - small, y: ry * 0.38 - small, width: 2 * small, height: 2 * small)), with: .color(.white.opacity(0.7)))
    }
  }
}
