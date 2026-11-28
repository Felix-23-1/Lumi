// Bilder für Vision-Modelle: Fähigkeit erkennen, verkleinern, als JPEG kodieren.
// Kein Netz. Das Neu-Kodieren entfernt EXIF/GPS (es werden keine Metadaten kopiert).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Ein Bild, bereit zum Senden (JPEG).
public struct EncodedImage: Equatable, Sendable {
  public var name: String
  public var jpeg: Data
  public var width: Int
  public var height: Int

  public init(name: String, jpeg: Data, width: Int, height: Int) {
    self.name = name; self.jpeg = jpeg; self.width = width; self.height = height
  }

  /// `data:`-URL für `image_url` (OpenAI-kompatibel).
  public var dataURL: String { "data:image/jpeg;base64," + jpeg.base64EncodedString() }
  /// Platzhalter, der statt des Bildes im Verlauf steht.
  public var placeholder: String { "[Bild: \(name)]" }
}

public enum VisionSupport {
  /// Teile von Modellnamen, die Bilder können (Kleinschreibung). Bewusst klein; unbekannte Modelle gelten als „nein“.
  static let visionMarkers = [
    "gpt-4o", "gpt-4.1", "gpt-5", "claude-", "gemini", "llava", "vision", "pixtral", "-vl", "minicpm-v", "gemma3",
  ]

  /// Kann dieses Modell bei diesem Anbieter (Host oder Name) Bilder lesen? Apple Intelligence nie.
  public static func supports(model: String, provider: String) -> Bool {
    let m = model.lowercased()
    if m == TabySettings.appleIntelligenceModel.lowercased() || provider.lowercased().contains("apple") { return false }
    return visionMarkers.contains { m.contains($0) }
  }

  public enum Plan: Equatable, Sendable { case vision, ocr }

  /// Bilder direkt senden oder per OCR lesen? Im Nur-lokal-Modus nur an ein lokales Vision-Modell.
  /// Die Einwilligung für Cloud-Hosts prüft danach `PrivacyGate` (ohne sie gibt es keinen Client).
  public static func plan(settings s: TabySettings) -> Plan {
    let model = s.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
    let host = LlmConnection.host(of: s.llmBaseUrl) ?? ""
    if s.localOnly && !LlmConnection.isLocalEndpoint(s.llmBaseUrl) { return .ocr }
    return supports(model: model, provider: host) ? .vision : .ocr
  }

  public static let ocrHint = "Dieses Modell sieht keine Bilder, ich lese den Text daraus."
}

public enum ImageEncoder {
  public static let maxEdge = 1568
  public static let maxImages = 4
  public static let maxBytes = 5 * 1024 * 1024
  public static let quality = 0.8
  public static let extensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "gif"]

  public static func isImage(_ path: String) -> Bool {
    extensions.contains((path as NSString).pathExtension.lowercased())
  }

  /// Verkleinert auf `maxEdge` (nie vergrößern), flacht Transparenz auf Weiß ab und kodiert als JPEG.
  /// Ist das Ergebnis über `maxBytes`, sinkt erst die Qualität, dann die Kantenlänge. nil, wenn nichts passt.
  public static func encode(_ url: URL, maxEdge: Int = ImageEncoder.maxEdge, maxBytes: Int = ImageEncoder.maxBytes) -> EncodedImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
          let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
    else { return nil }
    var edge = min(maxEdge, max(w, h))
    var q = quality
    for _ in 0..<8 {
      let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: edge,
      ]
      guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
            let flat = flatten(cg), let data = jpeg(flat, quality: q) else { return nil }
      if data.count <= maxBytes {
        return EncodedImage(name: url.lastPathComponent, jpeg: data, width: flat.width, height: flat.height)
      }
      if q > 0.5 { q -= 0.2 } else { edge = max(64, Int(Double(edge) * 0.75)) }
    }
    return nil
  }

  /// Die ersten `maxImages` lesbaren Bilder.
  public static func encodeAll(_ urls: [URL]) -> [EncodedImage] {
    Array(urls.compactMap { encode($0) }.prefix(maxImages))
  }

  private static func flatten(_ image: CGImage) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(rect)
    ctx.draw(image, in: rect)
    return ctx.makeImage()
  }

  private static func jpeg(_ image: CGImage, quality: Double) -> Data? {
    let out = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    return CGImageDestinationFinalize(dest) ? out as Data : nil
  }
}
