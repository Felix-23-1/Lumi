// Das Hermes-Zeichen: weiße Figur (Nous-Zeichen, Vektor) auf schwarzer Scheibe, in beiden Designs gleich.
// Quelle: Resources/nous-stamp-dark-figur.svg (App-Paket oder `resourceDirectory`); fehlt sie, bleibt das alte Symbol.
import AppKit
import SwiftUI

public struct HermesMark: View {
  /// Ordner mit der SVG-Datei, wenn die App nicht im Paket läuft (TabyChecks/Snapshots setzen ihn auf mac/Resources).
  nonisolated(unsafe) public static var resourceDirectory: URL? { didSet { cached = nil } }
  static let fileName = "nous-stamp-dark-figur"
  private nonisolated(unsafe) static var cached: CGImage??

  /// Einmal laden und in 256 px rastern (SVG-NSImage zeichnet im ImageRenderer nicht sicher); nil = Reserve.
  static var image: CGImage? {
    if let c = cached { return c }
    let url = Bundle.main.url(forResource: fileName, withExtension: "svg")
      ?? resourceDirectory?.appendingPathComponent(fileName + ".svg")
    var out: CGImage?
    if let url, let img = NSImage(contentsOf: url), img.size.width > 0 {
      let px = 256
      if let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
        let gc = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = gc
        img.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        out = ctx.makeImage()
      }
    }
    cached = .some(out)
    return out
  }

  var size: CGFloat = 22
  public init(size: CGFloat = 22) { self.size = size }

  public var body: some View {
    // Die Figur ist weiß: auf hellen Themen braucht sie eine dunkle Scheibe, sonst verschwindet sie.
    Circle().fill(Theme.palette.dark ? Theme.palette.island : Theme.palette.ink)
      .frame(width: size, height: size)
      .overlay {
        if let img = Self.image {
          // Der Stempel ist auf den inneren Kreis der Datei beschnitten (r 385 von 983): auf die Scheibe aufziehen.
          Image(decorative: img, scale: 1).resizable().scaledToFit().frame(width: size * 1.277, height: size * 1.277)
            .clipShape(Circle())
        } else {
          Image(systemName: "bird").font(.system(size: size * 0.5)).foregroundStyle(Theme.secondary)
        }
      }
      .accessibilityElement().accessibilityLabel("Hermes")
  }
}
