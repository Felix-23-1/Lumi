// Prüfungen für Bilder im Chat: Kodierung/Größe, Fähigkeit, Datenschutz (Nur lokal, Einwilligung),
// Payload-Form (URLProtocol-Stub) und OCR-Rückfall. Kein echtes Netz.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
enum VisionChecks {
  /// Schreibt ein Testbild (Rauschen oder Fläche) nach `lumi-vision-*` im Temp-Ordner.
  static func makeImage(width: Int, height: Int, noise: Bool = false, ext: String = "png", gps: Bool = false) throws -> URL {
    var px = [UInt8](repeating: 200, count: width * height * 4)
    if noise { for i in 0..<px.count { px[i] = UInt8.random(in: 0...255) } }
    for i in stride(from: 3, to: px.count, by: 4) { px[i] = 255 }
    let ctx = CGContext(data: &px, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let url = URL(fileURLWithPath: NSTemporaryDirectory() + "lumi-vision-\(UUID().uuidString).\(ext)")
    let type = ext == "png" ? UTType.png : UTType.jpeg
    let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
    var props: [CFString: Any] = [:]
    if gps {
      props[kCGImagePropertyGPSDictionary] = [kCGImagePropertyGPSLatitude: 52.5, kCGImagePropertyGPSLongitude: 13.4]
      props[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifUserComment: "geheim"]
    }
    CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw fail("Testbild nicht geschrieben") }
    return url
  }

  static func properties(_ data: Data) -> [CFString: Any] {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return [:] }
    return (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
  }

  static func settings(model: String, base: String, localOnly: Bool = false) -> TabySettings {
    var s = TabySettings(llmBaseUrl: base, llmModel: model)
    s.localOnly = localOnly
    return s
  }

  /// Dienst mit gestubbtem Cloud-Anbieter; `model` und Einwilligung nach Wunsch.
  static func rig(_ stub: StubServer, model: String, localOnly: Bool = false, consent: Bool = true) async throws -> CoreServices {
    let svc = try await PrivacyChecks.rig(stub, localOnly: localOnly, consent: consent ? "ja" : "")
    _ = await svc.updateSettings(SettingsPatch(llmModel: model), apiKey: nil)
    return svc
  }

  static let cases: [CheckCase] = [
    CheckCase("Vision: Bild wird auf 1568 px verkleinert, JPEG, unter 5 MB, ohne GPS/EXIF") {
      let url = try makeImage(width: 3200, height: 2000, ext: "jpg", gps: true)
      defer { try? FileManager.default.removeItem(at: url) }
      try expect(properties(try Data(contentsOf: url))[kCGImagePropertyGPSDictionary] != nil, "Testbild hat GPS")
      let img = try expectNotNil(ImageEncoder.encode(url))
      try expectEqual(max(img.width, img.height), 1568)
      try expectEqual(Array(img.jpeg.prefix(2)), [0xFF, 0xD8])
      try expect(img.jpeg.count <= ImageEncoder.maxBytes, "über 5 MB")
      let out = properties(img.jpeg)
      try expect(out[kCGImagePropertyGPSDictionary] == nil, "GPS blieb erhalten")
      try expect((out[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifUserComment] == nil, "EXIF blieb")
      try expect(img.dataURL.hasPrefix("data:image/jpeg;base64,"))
      try expectEqual(img.placeholder, "[Bild: \(url.lastPathComponent)]")
    },
    CheckCase("Vision: kleines Bild wird nicht vergrößert; Rauschen bleibt unter dem Größenlimit") {
      let small = try makeImage(width: 120, height: 80)
      let noisy = try makeImage(width: 900, height: 900, noise: true)
      defer { [small, noisy].forEach { try? FileManager.default.removeItem(at: $0) } }
      let s = try expectNotNil(ImageEncoder.encode(small))
      try expectEqual(s.width, 120)
      let n = try expectNotNil(ImageEncoder.encode(noisy, maxBytes: 60_000))
      try expect(n.jpeg.count <= 60_000, "Limit nicht eingehalten: \(n.jpeg.count)")
    },
    CheckCase("Vision: höchstens 4 Bilder; unlesbare Datei fällt weg") {
      let urls = try (0..<6).map { _ in try makeImage(width: 50, height: 50) }
      defer { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
      try expectEqual(ImageEncoder.encodeAll(urls).count, 4)
      try expectEqual(ImageEncoder.encodeAll([URL(fileURLWithPath: "/tmp/gibt-es-nicht.png")]).count, 0)
    },
    CheckCase("Vision: Fähigkeit nach Modellname; Apple Intelligence nie") {
      for m in ["openai/gpt-4o", "anthropic/claude-3.5-sonnet", "google/gemini-2.0-flash", "llava:13b", "llama3.2-vision"] {
        try expect(VisionSupport.supports(model: m, provider: "openrouter.ai"), "\(m) sollte Bilder können")
      }
      for m in ["meta/llama-3-8b", "mistral-small", "", TabySettings.appleIntelligenceModel] {
        try expect(!VisionSupport.supports(model: m, provider: "openrouter.ai"), "\(m) sollte keine Bilder können")
      }
      try expect(!VisionSupport.supports(model: "gpt-4o", provider: "apple"))
    },
    CheckCase("Vision: Nur lokal schickt Bilder nur an ein lokales Vision-Modell, sonst OCR") {
      let cloud = "https://openrouter.ai/api/v1", local = "http://localhost:11434/v1"
      try expectEqual(VisionSupport.plan(settings: settings(model: "openai/gpt-4o", base: cloud)), .vision)
      try expectEqual(VisionSupport.plan(settings: settings(model: "openai/gpt-4o", base: cloud, localOnly: true)), .ocr)
      try expectEqual(VisionSupport.plan(settings: settings(model: "llava:13b", base: local, localOnly: true)), .vision)
      try expectEqual(VisionSupport.plan(settings: settings(model: "llama3", base: local, localOnly: true)), .ocr)
      try expectEqual(VisionSupport.plan(settings: settings(model: TabySettings.appleIntelligenceModel, base: cloud)), .ocr)
    },
    CheckCase("Vision: Payload hat content-Array mit text und image_url; Verlauf nur mit Platzhalter") {
      let img = try makeImage(width: 64, height: 64)
      defer { try? FileManager.default.removeItem(at: img) }
      let stub = StubServer([StubServer.text("Ein graues Quadrat.")])
      let svc = try await rig(stub, model: "openai/gpt-4o")
      _ = try await svc.askAboutFile(path: img.path, request: "Was siehst du?")
      let body = try expectNotNil(stub.requests.first?.body)
      let user = try expectNotNil(body["messages"]?.arrayValue?.last { $0["role"]?.stringValue == "user" })
      let parts = try expectNotNil(user["content"]?.arrayValue)
      try expectEqual(parts.count, 2)
      try expectEqual(parts[0]["type"]?.stringValue, "text")
      try expectEqual(parts[1]["type"]?.stringValue, "image_url")
      try expect(parts[1]["image_url"]?["url"]?.stringValue?.hasPrefix("data:image/jpeg;base64,") == true)
      let stored = await svc.state().messages.compactMap(\.content).joined(separator: "\n")
      try expect(stored.contains("[Bild: \(img.lastPathComponent)]"), "Platzhalter fehlt")
      try expect(!stored.contains("base64"), "Bilddaten im Verlauf")
      // Nächste Anfrage trägt das Bild nicht mehr.
      _ = try await svc.chatSend("Und jetzt?")
      let last = try expectNotNil(stub.requests.last?.body?["messages"]?.arrayValue?.last { $0["role"]?.stringValue == "user" })
      try expect(last["content"]?.stringValue != nil, "Bild hängt noch an der nächsten Anfrage")
    },
    CheckCase("Vision: ohne Einwilligung geht nichts raus (CONSENT)") {
      let img = try makeImage(width: 64, height: 64)
      defer { try? FileManager.default.removeItem(at: img) }
      let stub = StubServer([StubServer.text("x")])
      let svc = try await rig(stub, model: "openai/gpt-4o", consent: false)
      do {
        _ = try await svc.askAboutFile(path: img.path, request: "Was ist das?")
        throw fail("sollte CONSENT werfen")
      } catch let e as LlmError {
        try expectEqual(e.message, PrivacyGate.consentCode)
      }
      try expectEqual(stub.requests.count, 0)
    },
    CheckCase("Vision: Nur lokal mit Cloud-Endpunkt sendet nichts, auch kein Bild") {
      let img = try makeImage(width: 64, height: 64)
      defer { try? FileManager.default.removeItem(at: img) }
      let stub = StubServer([StubServer.text("x")])
      let svc = try await rig(stub, model: "openai/gpt-4o", localOnly: true)
      _ = try await svc.askAboutFile(path: img.path, request: "Was ist das?")
      try expectEqual(stub.requests.count, 0)
    },
    CheckCase("Vision: Modell ohne Bilder → OCR mit Hinweis, kein image_url") {
      let img = try makeImage(width: 64, height: 64)  // ohne Text: OCR findet nichts, es geht trotzdem kein Bild raus
      defer { try? FileManager.default.removeItem(at: img) }
      let stub = StubServer([StubServer.text("x")])
      let svc = try await rig(stub, model: "meta/llama-3-8b")
      _ = try await svc.askAboutFile(path: img.path, request: "Was ist das?")
      let stored = await svc.state().messages.compactMap(\.content).joined(separator: "\n")
      try expect(stored.contains(VisionSupport.ocrHint), "Hinweis fehlt")
      for r in stub.requests { try expect(!r.body!.jsonString().contains("image_url"), "Bild gesendet") }
    },
  ]
}
