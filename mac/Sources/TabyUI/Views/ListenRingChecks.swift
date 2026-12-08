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
      CheckCase("Atem: leise ist klein und blass, laut groß und hell, stetig im Pegel") {
        try expect(abs(ListenGlow.opacity(level: 0, reduceMotion: false) - 0.35) < 1e-6, "leise 35 %")
        try expect(abs(ListenGlow.opacity(level: 1, reduceMotion: false) - 1) < 1e-6, "laut 100 %")
        try expect(abs(ListenGlow.opacity(level: nil, reduceMotion: false) - 0.35) < 1e-6, "ohne Pegel wie leise")
        try expect(abs(ListenGlow.scale(level: 0, reduceMotion: false, t: 2.6) - 0.78 * 1.04) < 1e-6, "leise, Atem oben")
        try expect(abs(ListenGlow.scale(level: 1, reduceMotion: false, t: 0) - 1.10 * 0.96) < 1e-6, "laut, Atem unten")
        try expect(ListenGlow.scale(level: 1, reduceMotion: false, t: 0) > ListenGlow.scale(level: 0, reduceMotion: false, t: 0), "laut größer")
        let d = abs(ListenGlow.scale(level: 0.51, reduceMotion: false) - ListenGlow.scale(level: 0.5, reduceMotion: false))
        try expect(d < 0.01, "kleiner Pegelschritt, kleiner Sprung \(d)")
        try expect(abs(ListenGlow.breath(at: 5.2) - ListenGlow.breath(at: 0)) < 1e-9, "Periode 5,2 s")
      },
      CheckCase("Atem: Glättung ~120 ms über den Pegel, Ausblenden in 0,5 s") {
        var v: Float = 0
        v = ListenLevel.smooth(previous: v, new: 1)
        let a = ListenGlow.opacity(level: v, reduceMotion: false)
        try expect(a > 0.35 && a < 1, "ein Schritt springt nicht: \(a)")
        try expectEqual(ListenGlow.fadeOut, 0.5)
        try expectEqual(ListenGlow.presence(listening: true, sinceEnd: 0), 1)
        try expectEqual(ListenGlow.presence(listening: false, sinceEnd: 0), 1, "gleich nach dem Ende noch da")
        try expect(abs(ListenGlow.presence(listening: false, sinceEnd: 0.25) - 0.5) < 1e-9, "halb weg")
        try expectEqual(ListenGlow.presence(listening: false, sinceEnd: 0.5), 0)
        try expectEqual(ListenGlow.presence(listening: false, sinceEnd: 3), 0, "bleibt aus")
      },
      CheckCase("Atem: bei reduzierter Bewegung fest, ohne Atmen und Skalieren") {
        for l: Float? in [nil, 0, 0.5, 1] {
          try expectEqual(ListenGlow.scale(level: l, reduceMotion: true, t: 1.3), 0.94)
          try expectEqual(ListenGlow.opacity(level: l, reduceMotion: true), 0.6)
        }
      },
      CheckCase("Chat-Figur bleibt beim Zuhören lebendig") {
        try expect(!ChatView.mascotStill(snapshot: false, idleStill: true, thinking: false, listening: true), "hört zu")
      },
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    let size = CGSize(width: TabLayout.contentWidth, height: 420)
    func page(listening: Bool, focus: Bool, slash: Bool = false) -> AnyView {
      let fake = FakeServices(sample: false)
      let model = AppModel(services: fake)
      let chat = ChatController()
      var state = fake.current
      if slash {
        chat.input = "/m"
        state.mods = [ModInfo(manifest: ModManifest(id: "meeting", name: "Meeting-Vorbereitung", description: "x", kind: .skill,
                                                    prompt: "x", command: "meeting"), enabled: true, approved: true)]
      }
      if listening {
        chat.input = "Erinner mich"
        model.listening = true
        model.transcript = "morgen an die Milch"
        model.listenLevel = 0.6
      }
      let v = ChatView(state: state, controller: chat, previewFocus: focus).tabyPage()
      return AnyView(v.environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
    }
    return [
      SnapshotSpec("view-chat-pill-listening", size: size) { page(listening: true, focus: false) },
      SnapshotSpec("view-chat-pill-focused", size: size) { page(listening: false, focus: true) },
      SnapshotSpec("view-chat-slash-commands", size: size) { page(listening: false, focus: true, slash: true) },
    ]
  }
}
