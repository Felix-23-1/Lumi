// Prüfungen: Pegel (Normalisieren, Glätten), Live-Text zusammenfügen, Deckkraft/Ausdehnung des „hört zu“-Rings.
// Dazu Snapshots der Eingabepille beim Zuhören (mit Zwischentext) und mit Fokus.
import SwiftUI
import TabyCore

enum ListenRingChecks {
  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Pegel: RMS wird auf 0…1 abgebildet (-50 dB bis -20 dB)") {
        try expectEqual(ListenLevel.normalize(rms: 0), 0, "Stille")
        try expectEqual(ListenLevel.normalize(rms: 0.001), 0, "unter -50 dB")
        try expectEqual(ListenLevel.normalize(rms: 0.5), 1, "laut")
        let mid = ListenLevel.normalize(rms: 0.0178)   // ca. -35 dB
        try expect(abs(mid - 0.5) < 0.02, "Mitte \(mid)")
      },
      CheckCase("Pegel: Glättung nähert sich in ~120 ms, springt nicht") {
        var v: Float = 0
        v = ListenLevel.smooth(previous: v, new: 1)
        try expect(v > 0.3 && v < 0.5, "ein Schritt: \(v)")
        for _ in 0..<20 { v = ListenLevel.smooth(previous: v, new: 1) }
        try expect(v > 0.99, "bleibt man laut, kommt man an")
        try expectEqual(ListenLevel.smooth(previous: 0.4, new: 0.4), 0.4, "gleich bleibt gleich")
      },
      CheckCase("Live-Text: getippter Text, Leerzeichen, gehörte Wörter") {
        let a = LiveText.parts(typed: "", heard: "Hallo Welt")
        try expectEqual(a.head, "", "nichts getippt"); try expectEqual(a.live, "Hallo Welt")
        let b = LiveText.parts(typed: "Erinner mich", heard: " an Milch ")
        try expectEqual(b.head, "Erinner mich "); try expectEqual(b.live, "an Milch")
        let c = LiveText.parts(typed: "Erinner mich ", heard: "an Milch")
        try expectEqual(c.head, "Erinner mich ", "kein doppeltes Leerzeichen")
        let d = LiveText.parts(typed: "Hallo", heard: "  ")
        try expectEqual(d.head, "Hallo", "nichts gehört: nichts anhängen"); try expectEqual(d.live, "")
      },
      CheckCase("Ring: Deckkraft folgt dem Pegel, atmet ohne Pegel, steht bei reduzierter Bewegung") {
        try expect(abs(ListenRing.opacity(level: 0, reduceMotion: false) - 0.25) < 1e-6, "leise 25 %")
        try expect(abs(ListenRing.opacity(level: 1, reduceMotion: false) - 0.85) < 1e-6, "laut 85 %")
        try expect(abs(ListenRing.opacity(level: 5, reduceMotion: false) - 0.85) < 1e-6, "geklammert")
        try expectEqual(ListenRing.opacity(level: 1, reduceMotion: true), 0.6, "reduziert fest 60 %")
        try expectEqual(ListenRing.opacity(level: nil, reduceMotion: true, t: 1.4), 0.6, "reduziert ohne Pegel")
        try expect(abs(ListenRing.opacity(level: nil, reduceMotion: false, t: 0) - 0.25) < 1e-6, "Atmen unten")
        try expect(abs(ListenRing.opacity(level: nil, reduceMotion: false, t: 1.4) - 0.65) < 1e-6, "Atmen oben nach halber Periode")
        try expect(abs(ListenRing.opacity(level: nil, reduceMotion: false, t: 2.8) - 0.25) < 1e-6, "Periode 2,8 s")
      },
      CheckCase("Ring: Ausdehnung 0…3 pt mit dem Pegel, keine bei reduzierter Bewegung oder ohne Pegel") {
        try expectEqual(ListenRing.spread(level: 0, reduceMotion: false), 0)
        try expectEqual(ListenRing.spread(level: 1, reduceMotion: false), 3)
        try expectEqual(ListenRing.spread(level: 1, reduceMotion: true), 0)
        try expectEqual(ListenRing.spread(level: nil, reduceMotion: false), 0)
      },
      CheckCase("Chat-Figur bleibt beim Zuhören lebendig") {
        try expect(!ChatView.mascotStill(snapshot: false, idleStill: true, thinking: false, listening: true), "hört zu")
      },
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: TabLayout.contentWidth, height: 420)
    func page(listening: Bool, focus: Bool) -> AnyView {
      let fake = FakeServices(sample: false)
      let model = AppModel(services: fake)
      let chat = ChatController()
      if listening {
        chat.input = "Erinner mich"
        model.listening = true
        model.transcript = "morgen an die Milch"
        model.listenLevel = 0.6
      }
      let v = ChatView(state: fake.current, controller: chat, previewFocus: focus).tabyPage()
      return AnyView(v.environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
    }
    return [
      SnapshotSpec("view-chat-pill-listening", size: size) { page(listening: true, focus: false) },
      SnapshotSpec("view-chat-pill-focused", size: size) { page(listening: false, focus: true) },
    ]
  }
}
