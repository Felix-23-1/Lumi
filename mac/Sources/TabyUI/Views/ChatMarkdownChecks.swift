// Prüfungen zu Plan T Stufe 1 „Markdown im Chat“ (Mockup chat-listen-termine.html): Parser (jede Blockart, kaputtes und halbes
// Markdown, Streaming-Teilstände, lange Zeilen und Listen), Verknüpfungen (nur http/https), Einklappen, Hermes bleibt Klartext.
import Foundation
import SwiftUI
import TabyCore

enum ChatMarkdownChecks {
  static func blocks(_ t: String, streaming: Bool = false) -> [AgentMarkdown.Block] { AgentMarkdown.blocks(t, rich: true, streaming: streaming) }
  static func item(_ t: String, _ depth: Int = 0, _ marker: String = "•") -> AgentMarkdown.OutlineItem { .init(text: t, depth: depth, marker: marker) }
  static func hasLink(_ s: String) -> Bool { AgentMarkdown.inline(s).runs.contains { $0.link != nil } }
  static func toolJSON(_ o: [String: JSONValue]) -> String { JSONValue.object(o).jsonString() }

  @MainActor static var cases: [CheckCase] { markdownCases + streamingCases + linkCases }

  @MainActor static var markdownCases: [CheckCase] {
    [
      CheckCase("Chat-Markdown: Überschrift, Absatz, verschachtelte Liste, Nummerierung, Trennlinie, Tabelle, Code") {
        let text = "# Plan\nErst **lesen**.\n\n- Kartons\n  - Baumarkt\n- Internet\n\n1. Mietvertrag\n2. Nachsendeauftrag\n\n---\n\n| Posten | Kosten |\n|---|---:|\n| Transporter | 89,00 € |\n| Summe | 121,40 € |\n\n```\nlumi export\n```\nEnde"
        try expectEqual(blocks(text), [
          .heading(1, "Plan"), .paragraph("Erst **lesen**."),
          .outline([item("Kartons"), item("Baumarkt", 1), item("Internet")]),
          .outline([item("Mietvertrag", 0, "1."), item("Nachsendeauftrag", 0, "2.")]),
          .rule,
          .table(.init(header: ["Posten", "Kosten"], rows: [["Transporter", "89,00 €"], ["Summe", "121,40 €"]], right: [false, true])),
          .code("lumi export"), .paragraph("Ende"),
        ])
      },
      CheckCase("Chat-Markdown: Einrückung tiefer Listen, Fortsetzungszeile, Listen mit Leerzeile bleiben eine Liste, Typwechsel trennt") {
        try expectEqual(blocks("- a\n    - b\n        - c\n  - b2\n- d"), [.outline([item("a"), item("b", 1), item("c", 2), item("b2", 1), item("d")])])
        try expectEqual(blocks("- a\n  mehr dazu\n- b"), [.outline([item("a\nmehr dazu"), item("b")])])
        try expectEqual(blocks("- a\n\n- b"), [.outline([item("a"), item("b")])], "Leerzeile trennt Punkte nicht")
        try expectEqual(blocks("- a\n3. b"), [.outline([item("a")]), .outline([item("b", 0, "3.")])])
        try expectEqual(blocks("1. eins\n   - unter\n2. zwei"), [.outline([item("eins", 0, "1."), item("unter", 1), item("zwei", 0, "2.")])])
      },
      CheckCase("Chat-Markdown: Tabelle mit schiefen Zeilen, maskiertem Strich, Zahlen rechts; kaputte Tabellen bleiben Text") {
        try expectEqual(blocks("| a | b |\n|---|---|\n| 1 |\n| 1 | 2 | 3 |"),
                        [.table(.init(header: ["a", "b"], rows: [["1", ""], ["1", "2"]], right: [true, false]))])
        try expectEqual(blocks("| a |\n|---|\n| x \\| y |"), [.table(.init(header: ["a"], rows: [["x | y"]], right: [false]))])
        try expectEqual(blocks("| a | b |\nkein Trenner"), [.paragraph("| a | b |\nkein Trenner")])
        try expectEqual(blocks("| a | b |\n|---|"), [.paragraph("| a | b |\n|---|")], "Spaltenzahl passt nicht")
        try expectEqual(blocks("|---|---|"), [.paragraph("|---|---|")])
        try expectEqual(blocks("a | b"), [.paragraph("a | b")])
        try expectEqual(blocks("Posten | Preis\n:--|--:\nA | 9"), [.table(.init(header: ["Posten", "Preis"], rows: [["A", "9"]], right: [false, true]))], "ohne äußere Striche")
      },
      CheckCase("Chat-Markdown: leer, nie geschlossener Zaun, Überschrift ohne Leerzeichen, Trennlinie nur im Chat; Agenten-Ansicht unverändert") {
        try expectEqual(blocks(""), [])
        try expectEqual(blocks("```\nnie geschlossen"), [.code("nie geschlossen")])
        try expectEqual(blocks("#kein Titel"), [.paragraph("#kein Titel")])
        try expectEqual(blocks("a\n---\nb"), [.paragraph("a"), .rule, .paragraph("b")])
        try expectEqual(AgentMarkdown.blocks("a\n---\nb"), [.paragraph("a"), .paragraph("b")], "Agenten-Chat zeichnet keine Linie")
        try expectEqual(AgentMarkdown.blocks("| a |\n|---|\n| 1 |"), [.paragraph("| a |\n|---|\n| 1 |")], "Agenten-Chat ohne Tabellen")
      },
      CheckCase("Chat-Markdown: sehr lange Zeilen und lange Listen bleiben schnell und vollständig") {
        let long = String(repeating: "Wort ", count: 40_000)
        let big = (1...3000).map { "- Punkt \($0) mit **fett**" }.joined(separator: "\n")
        let rowsText = "| a | b |\n|---|---|\n" + (1...400).map { "| \($0) | x |" }.joined(separator: "\n")
        let t0 = ContinuousClock.now
        let a = blocks(long), b = blocks(rowsText), c = blocks(big, streaming: true)
        let secs = Double((ContinuousClock.now - t0).components.seconds)
        try expect(secs < 5, "zu langsam: \(secs) s")
        try expectEqual(a, [.paragraph(long.trimmingCharacters(in: .whitespaces))])
        if case .table(let table)? = b.first { try expectEqual(table.rows.count, 400) } else { try expect(false, "keine Tabelle") }
        if case .outline(let items)? = c.first { try expectEqual(items.count, 2999, "die letzte, unfertige Zeile bleibt Text") } else { try expect(false, "keine Liste") }
        try expectEqual(c.count, 2)
      },
      CheckCase("Einklappen: Listen ab 10, Termine ab 9, Aufgaben ab 8; Konflikte immer sichtbar") {
        try expectEqual(ChatCollapse.visible(count: 9, threshold: ChatCollapse.markdownThreshold, shown: ChatCollapse.markdownShown), Array(0..<9))
        try expectEqual(ChatCollapse.visible(count: 10, threshold: ChatCollapse.markdownThreshold, shown: ChatCollapse.markdownShown), Array(0..<8))
        try expectEqual(ChatCollapse.visible(count: 8, threshold: ChatCollapse.eventThreshold, shown: ChatCollapse.eventShown), Array(0..<8))
        try expectEqual(ChatCollapse.visible(count: 9, threshold: ChatCollapse.eventThreshold, shown: ChatCollapse.eventShown), Array(0..<7))
        try expectEqual(ChatCollapse.visible(count: 12, threshold: 9, shown: 7, always: [9, 11]), [0, 1, 2, 3, 4, 5, 6, 9, 11])
        try expectEqual(ChatCollapse.visible(count: 7, threshold: ChatCollapse.taskThreshold, shown: ChatCollapse.taskShown), Array(0..<7))
        try expectEqual(ChatCollapse.visible(count: 8, threshold: ChatCollapse.taskThreshold, shown: ChatCollapse.taskShown), Array(0..<6))
        try expectEqual(ChatCollapse.moreLabel(hidden: 12), "+12 weitere anzeigen")
      },
    ]
  }

  @MainActor static var streamingCases: [CheckCase] {
    [
      CheckCase("Streaming: offenes ** am Ende wird still geschlossen, nie als Sternchen gezeigt (Mockup Stand A)") {
        try expectEqual(blocks("## Diese Woche\n- Do: **Team-Stand", streaming: true), [.heading(2, "Diese Woche"), .paragraph("- Do: **Team-Stand**")])
        try expectEqual(AgentMarkdown.closeOpenMarks("Do: **Team"), "Do: **Team**")
        try expectEqual(AgentMarkdown.closeOpenMarks("**"), "")
        try expectEqual(AgentMarkdown.closeOpenMarks("a **"), "a ")
        try expectEqual(AgentMarkdown.closeOpenMarks("a *b"), "a *b*")
        try expectEqual(AgentMarkdown.closeOpenMarks("`code"), "`code`")
        try expectEqual(AgentMarkdown.closeOpenMarks("**fett** und *kursiv"), "**fett** und *kursiv*")
        try expectEqual(AgentMarkdown.closeOpenMarks("2 * 3 = 6"), "2 * 3 = 6", "Malzeichen öffnet nichts")
        try expectEqual(AgentMarkdown.closeOpenMarks("`a *b` und `c"), "`a *b` und `c`")
        try expectEqual(AgentMarkdown.closeOpenMarks("siehe [Dok"), "siehe Dok")
        try expectEqual(AgentMarkdown.closeOpenMarks("siehe [Doku](https://x"), "siehe Doku")
        try expectEqual(AgentMarkdown.closeOpenMarks("siehe [Doku](https://x.de)"), "siehe [Doku](https://x.de)", "fertige Verknüpfung bleibt")
      },
      CheckCase("Streaming: halbe Tabelle bleibt Fließtext und springt erst mit der Trennzeile (Mockup Stand B)") {
        try expectEqual(blocks("Vergleich der Tarife: | Tarif | Preis |", streaming: true), [.paragraph("Vergleich der Tarife: | Tarif | Preis |")])
        try expectEqual(blocks("Vergleich:\n| Tarif | Preis |\n|---|---", streaming: true), [.paragraph("Vergleich:\n| Tarif | Preis |\n|---|---")])
        try expectEqual(blocks("Vergleich:\n| Tarif | Preis |\n|---|---|\n", streaming: true),
                        [.paragraph("Vergleich:"), .table(.init(header: ["Tarif", "Preis"], rows: [], right: [false, false]))])
        try expectEqual(blocks("|a|b|\n|-|-|\n| Basis | 9", streaming: true), [.table(.init(header: ["a", "b"], rows: [], right: [false, false])), .paragraph("| Basis | 9")])
        try expectEqual(blocks("|a|b|\n|-|-|\n| Basis | 9\n", streaming: true), [.table(.init(header: ["a", "b"], rows: [["Basis", "9"]], right: [false, true]))])
      },
      CheckCase("Streaming: unfertige Zeile deutet nichts (kein Zaun, keine Liste, keine Überschrift); fertige Zeilen darüber bleiben unverändert") {
        try expectEqual(blocks("Text\n```", streaming: true), [.paragraph("Text")])
        try expectEqual(blocks("Text\n```swift\nlet x = 1\nprint(", streaming: true), [.paragraph("Text"), .code("let x = 1\nprint(")])
        try expectEqual(blocks("# Titel", streaming: true), [.paragraph("# Titel")])
        try expectEqual(blocks("Hallo\n- a\n- b", streaming: true), [.paragraph("Hallo"), .outline([item("a")]), .paragraph("- b")])
        try expectEqual(blocks("- a\n- b\n", streaming: true), blocks("- a\n- b\n"), "Zeilenumbruch am Ende = fertig")
        try expectEqual(blocks("- a\n  forts", streaming: true), [.outline([item("a\nforts")])], "Fortsetzung der Liste")
      },
      CheckCase("Streaming: jeder Teilstand der Antwort gibt gültige Blöcke, nie ungeschlossene Auszeichnung, und wächst nur nach unten") {
        let full = "## Plan\nErst **lesen** und `tippen`.\n\n- Kartons *besorgen*\n  - Baumarkt\n1. Kündigen\n\n| Posten | Kosten |\n|---|---:|\n| Bus | 89,00 € |\n\nEnde **gut**.\n"
        for end in full.indices {
          let part = String(full[...end])
          let bs = blocks(part, streaming: true)
          for b in bs {
            let texts: [String]
            switch b {
            case .paragraph(let t), .heading(_, let t): texts = [t]
            case .outline(let items): texts = items.map(\.text)
            default: texts = []
            }
            for t in texts {
              try expect(t.components(separatedBy: "**").count % 2 == 1, "ungerade ** in „\(t)“ bei „\(part.suffix(12))“")
              try expect(t.filter { $0 == "`" }.count % 2 == 0, "offener Code in „\(t)“")
            }
          }
        }
        try expectEqual(blocks(full, streaming: true), blocks(full), "fertiger Text gleich")
      },
    ]
  }

  @MainActor static var linkCases: [CheckCase] {
    [
      CheckCase("Verknüpfungen: nur http/https öffnen auf Klick; file:, eigene Schemata, mailto, ohne Rechner und Skript nie") {
        try expect(hasLink("[a](https://example.com/x)"))
        try expect(hasLink("[a](http://example.com)"))
        try expect(hasLink("[a](HTTPS://EXAMPLE.COM)"), "Groß-/Kleinschreibung des Schemas")
        for bad in ["[a](file:///etc/passwd)", "[a](javascript:alert(1))", "[a](taby://do)", "[a](lumi://x)", "[a](http://)", "[a](mailto:x@y.de)",
                    "[a](x-apple.systempreferences:)", "<file:///tmp/x>", "[a](data:text/html,<b>x</b>)", "[a](  file:///x)"] {
          try expect(!hasLink(bad), "Verknüpfung nicht entfernt: \(bad)")
        }
        try expectEqual(String(AgentMarkdown.inline("[Datei](file:///etc/passwd)").characters), "Datei", "Text bleibt")
        try expectEqual(String(AgentMarkdown.inline("**fett** und *kursiv*").characters), "fett und kursiv")
        _ = AgentMarkdown.inline("![bild](https://x.de/a.png)")  // Bilder werden nie geladen (nur Text), kein Absturz
        try expect(AgentMarkdown.isSafeLink(URL(string: "https://a.de")!) && !AgentMarkdown.isSafeLink(URL(string: "file:///a")!))
      },
      CheckCase("Hermes- und Fremdtext: bleibt reiner Text (nie Markdown), Entschärfung unverändert; Nutzernachricht schlicht") {
        let md = "**fett** [x](file:///etc/passwd) | a |\n|---|"
        let hermesChat = ChatLogic.display([ChatMessage(role: .user, content: "Frage"), ChatMessage(role: .assistant, content: "Hermes:\n" + md)], hermesChat: true)
        try expectEqual(hermesChat.last?.text, md)
        try expectEqual(hermesChat.last?.hermes, true, "Hermes-Chat: eigener Zweig, bleibt reiner Text")
        let normal = ChatLogic.display([ChatMessage(role: .user, content: "Frage"), ChatMessage(role: .assistant, content: "Hermes:\n" + md)])
        try expectEqual(normal.last?.plain, true, "„Hermes:“ im normalen Chat bleibt Klartext")
        try expectEqual(normal.last?.text, "Hermes:\n" + md, "Text unverändert")
        let tool = ChatMessage(role: .tool, content: ForeignContent.wrap(toolJSON(["ok": true, "untrusted_content": .string(md)])), name: "ask_hermes", toolCallId: "h")
        let fromTool = ChatLogic.display([ChatMessage(role: .user, content: "Frage"), tool])
        try expectEqual(fromTool.last?.plain, true)
        try expectEqual(fromTool.last?.text, "Hermes:\n" + md)
        let answer = ChatLogic.display([ChatMessage(role: .assistant, content: "**ok**")]).last
        try expectEqual(answer?.plain, false, "gewöhnliche Antwort läuft durch den Renderer")
        try expectEqual(answer?.text, "**ok**", "gespeicherter Text bleibt Quelltext")
      },
    ]
  }

  // MARK: Bilder (Mockup chat-listen-termine.html, Bilder 1, 5, 6, 7 Markdown)

  static let rawWeek = "Hier sind deine Termine für diese Woche:\n\n**Do 14. Mai**\n- 09:00–09:30 Team-Standup (Büro)\n- 10:00–11:00 **Roadmap-Review** ⚠️ Konflikt mit Zahnarzt\n- 10:30 Zahnarzt, Praxis Dr. Weber\n\n**Fr 15. Mai**\n- ganztägig: Konferenz Hamburg\n- 14:00 Kundengespräch\n\nSoll ich den Zahnarzt verschieben?"

  static let plan = """
    ## Wochenplan für den Umzug
    Hier ist die Reihenfolge, die ich vorschlage. **Wichtig:** der Mietvertrag muss *vor* dem 20. gekündigt sein.

    ### Diese Woche
    - Kartons besorgen
      - Baumarkt oder online
    - Internet ummelden, Hotline `0800 123456`

    ### Danach
    1. Mietvertrag kündigen
    2. Nachsendeauftrag stellen
    3. Strom zum Stichtag ablesen

    ---

    | Posten | Wann | Kosten |
    |---|---|---:|
    | Transporter | Sa 23. Mai | 89,00 € |
    | Kartons (20) | diese Woche | 32,40 € |
    | **Summe** | | **121,40 €** |

    ```
    lumi export --woche 21
    ```
    """

  /// Chat-Ausschnitt wie im Mockup (Nutzerzeile, Antwort): die Antwort über dieselben Schritte wie im Chat
  /// (`ChatLogic.display`, Zeilen der Runde, streamender Teil), nur ohne Seitenleiste und Scrollbereich, damit lange Antworten ins Bild passen.
  @MainActor static func chat(_ messages: [ChatMessage], width: CGFloat = 680, partial: String? = nil,
                              preview: ChatAnswerPreview = ChatAnswerPreview(), light: Bool = false, now: String = "2026-05-14T09:50") -> AnyView {
    Theme.palette = light ? .pfirsich : .ruhig
    let shown = ChatLogic.display(messages, rows: true, now: now)
    let question = shown.first { $0.role == .user }?.text ?? ""
    var answer = shown.last { $0.role == .assistant && !$0.isAction }
    if let partial {
      answer = DisplayMessage(id: 99, role: .assistant, text: partial, lists: ChatLists.collect(messages, now: now).trailing, streaming: true)
    }
    return AnyView(VStack(alignment: .leading, spacing: 14) {
      HStack {
        Spacer(minLength: 0)
        Text(question).font(.system(size: 13)).foregroundStyle(Theme.text).padding(.horizontal, 14).padding(.vertical, 8)
          .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface2))
          .frame(maxWidth: width * 0.7, alignment: .trailing)
      }
      if let answer { ChatAnswerView(text: answer.text, rows: answer.lists, streaming: answer.streaming).padding(.trailing, 30) }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 28).padding(.vertical, 18)
    .frame(width: width, alignment: .topLeading)
    .environment(\.tabySnapshot, true).environment(\.tabyPageWidth, width).environment(\.chatAnswerPreview, preview)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(light ? Theme.surface1 : Color(red: 5 / 255, green: 5 / 255, blue: 6 / 255)))
  }

  /// Dieselbe Antwort im echten Chat (ChatView mit Seitenleiste; der Scrollbereich schneidet lange Antworten ab): Beleg für den Einbau.
  @MainActor static func inChatView(_ messages: [ChatMessage], partial: String? = nil, now: String = "2026-05-14T09:50") -> AnyView {
    Theme.palette = .ruhig
    let fake = FakeServices(sample: false)
    fake.current.messages = messages
    let model = AppModel(services: fake)
    let page = ChatView(state: fake.current, controller: ChatController(thinking: partial != nil, partialText: partial)).tabyPage()
    return AnyView(page.environmentObject(model).tabyNow(now).environment(\.tabySnapshot, true).environment(\.tabyPageWidth, 680)
      .background(Color(red: 5 / 255, green: 5 / 255, blue: 6 / 255)))
  }

  static func answer(_ q: String, _ a: String) -> [ChatMessage] { [ChatMessage(role: .user, content: q), ChatMessage(role: .assistant, content: a)] }

  @MainActor static var snapshots: [SnapshotSpec] {
    let long = (1...13).map { "- Posten \($0): " + ["Kartons besorgen", "Internet ummelden", "Strom ablesen", "Nachsendeauftrag", "Hausrat prüfen"][$0 % 5] }.joined(separator: "\n")
    return [
      SnapshotSpec("chat-list-1-vorher", size: CGSize(width: 680, height: 330)) {
        chat(answer("Was steht diese Woche an?", rawWeek), preview: ChatAnswerPreview(raw: true))
      },
      SnapshotSpec("chat-list-0-im-chat-markdown", size: CGSize(width: 680, height: 760)) { inChatView(answer("Plan für den Umzug?", plan)) },
      SnapshotSpec("chat-list-1b-nachher-nur-markdown", size: CGSize(width: 680, height: 330)) {
        chat(answer("Was steht diese Woche an?", rawWeek))
      },
      SnapshotSpec("chat-list-5-markdown", size: CGSize(width: 680, height: 640)) { chat(answer("Plan für den Umzug?", plan)) },
      SnapshotSpec("chat-list-6a-streaming-fett", size: CGSize(width: 480, height: 200)) {
        chat([ChatMessage(role: .user, content: "Was steht an?")], width: 480, partial: "## Diese Woche\n- Do: **Team-Stand")
      },
      SnapshotSpec("chat-list-6b-streaming-tabelle", size: CGSize(width: 480, height: 200)) {
        chat([ChatMessage(role: .user, content: "Was steht an?")], width: 480, partial: "Vergleich der Tarife: | Tarif | Preis |")
      },
      SnapshotSpec("chat-list-6c-streaming-tabelle-fertig", size: CGSize(width: 480, height: 260)) {
        chat([ChatMessage(role: .user, content: "Was steht an?")], width: 480, partial: "Vergleich der Tarife:\n| Tarif | Preis |\n|---|---:|\n| Basis | 9,00 € |\n| Plus | 14,0")
      },
      SnapshotSpec("chat-list-7c-lange-markdown-liste", size: CGSize(width: 680, height: 420)) { chat(answer("Zeig mir alles", "Hier der ganze Umzug:\n\n" + long)) },
      SnapshotSpec("chat-list-7d-lange-markdown-liste-offen", size: CGSize(width: 680, height: 560)) {
        chat(answer("Zeig mir alles", "Hier der ganze Umzug:\n\n" + long), preview: ChatAnswerPreview(expanded: true))
      },
      SnapshotSpec("chat-list-8c-schmal-markdown", size: CGSize(width: 360, height: 700)) { chat(answer("Plan für den Umzug?", plan), width: 360) },
      SnapshotSpec("chat-list-9a-kopieren-hover", size: CGSize(width: 680, height: 260)) {
        chat(answer("Plan?", "## Kurz gesagt\nZuerst **kündigen**, dann Strom ablesen."), preview: ChatAnswerPreview(hover: true))
      },
    ]
  }
}
