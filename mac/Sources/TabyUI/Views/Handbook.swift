// Handbuch: Kapitel zum Nachlesen, erreichbar über das Menü des Lumi-Symbols in der Menüleiste („Handbuch…“).
// Hier stehen Modell, Suche und Text; die Inhalte liegen je Themengruppe in HandbookContent+<Gruppe>.swift.
// docs/HANDBUCH.txt (liegt in der DMG als „Handbuch.txt“) wird daraus erzeugt
// (`TabyChecks --write-handbook docs/HANDBUCH.txt`), ein Check hält beides gleich. HandbookCoverage prüft,
// dass jeder Reiter, jede Einstellungsseite, jedes Einstellungsfeld und jedes Chat-Werkzeug beschrieben ist.
import SwiftUI

public struct HandbookSection: Equatable, Sendable {
  /// Kennung für Anker und „Siehe auch“; ohne Angabe aus der Überschrift gebildet. Eindeutig im ganzen Handbuch.
  public let id: String
  public let heading: String
  public let body: String
  /// Suchbegriffe: Synonyme, englische Namen, exakte Einstellungs- und Werkzeugnamen (z. B. `voiceEnabled`, `add_task`).
  public let keywords: [String]
  /// Kennungen anderer Abschnitte („Siehe auch“).
  public let related: [String]

  public init(id: String? = nil, heading: String, body: String, keywords: [String] = [], related: [String] = []) {
    self.id = id ?? HandbookContent.slug(heading)
    self.heading = heading
    self.body = body
    self.keywords = keywords
    self.related = related
  }
}

public struct HandbookChapter: Equatable, Identifiable, Sendable {
  public let id: String
  public let title: String
  public let symbol: String
  public let sections: [HandbookSection]
}

/// Ein Suchtreffer: Abschnitt mit Kapitel, Punktzahl und kurzem Ausschnitt.
public struct HandbookHit: Equatable, Sendable {
  public let chapterId: String
  public let chapterTitle: String
  public let section: HandbookSection
  public let score: Int
  public let snippet: String
}

public enum HandbookContent {
  public static let chapters: [HandbookChapter] =
    start + reiter + alltag + chat + mail + mehr + sicherheit + einstellungen + seiten + werkzeuge + drauflosreden + hilfe

  /// Kleinschreibung ohne Akzente („Büro“ → „buro“), für Suche und Kennungen.
  public static func fold(_ s: String) -> String {
    s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "de_DE"))
  }

  static func slug(_ s: String) -> String {
    let parts = fold(s).split { !($0.isLetter || $0.isNumber) }
    return parts.joined(separator: "-")
  }

  static func words(_ query: String) -> [String] {
    fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
  }

  /// Treffer, bei denen ALLE Wörter der Anfrage vorkommen (Groß-/Kleinschreibung und Akzente egal).
  /// Überschrift und Stichwörter zählen 3, der Kapiteltitel 2, der Text 1; bester Treffer zuerst.
  public static func search(_ query: String, in all: [HandbookChapter] = chapters) -> [HandbookHit] {
    let terms = words(query)
    guard !terms.isEmpty else { return [] }
    var hits: [HandbookHit] = []
    for chapter in all {
      let title = fold(chapter.title)
      for s in chapter.sections {
        let strong = fold(s.heading + " " + s.keywords.joined(separator: " "))
        let body = fold(s.body)
        var score = 0
        for t in terms {
          let w = (strong.contains(t) ? 3 : 0) + (title.contains(t) ? 2 : 0) + (body.contains(t) ? 1 : 0)
          if w == 0 { score = 0; break }
          score += w
        }
        if score > 0 {
          hits.append(HandbookHit(chapterId: chapter.id, chapterTitle: chapter.title, section: s, score: score,
                                  snippet: snippet(s.body, terms: terms)))
        }
      }
    }
    // Stabil: bei gleicher Punktzahl bleibt die Reihenfolge des Handbuchs.
    return hits.enumerated().sorted { ($0.element.score, -$0.offset) > ($1.element.score, -$1.offset) }.map(\.element)
  }

  /// Kapitel mit mindestens einem Treffer, nur mit den passenden Abschnitten; leere Anfrage = alle.
  public static func chapters(matching query: String, in all: [HandbookChapter] = chapters) -> [HandbookChapter] {
    guard !words(query).isEmpty else { return all }
    let ids = Set(search(query, in: all).map(\.section.id))
    return all.compactMap { c in
      let s = c.sections.filter { ids.contains($0.id) }
      return s.isEmpty ? nil : HandbookChapter(id: c.id, title: c.title, symbol: c.symbol, sections: s)
    }
  }

  /// Kurzer Ausschnitt um das erste gefundene Wort im Text (sonst der Anfang), mit „…“ an den Schnitten.
  static func snippet(_ body: String, terms: [String], before: Int = 40, length: Int = 140) -> String {
    let chars = Array(body)
    let folded = Array(fold(body))
    var at = 0
    // Faltung ändert die Länge nur in Ausnahmen; dann gilt der Anfang.
    if folded.count == chars.count {
      let text = String(folded)
      if let r = terms.compactMap({ text.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) {
        at = text.distance(from: text.startIndex, to: r.lowerBound)
      }
    }
    var start = max(0, at - before)
    if start > 0, let space = chars[start..<at].firstIndex(of: " ") { start = space + 1 }
    let end = min(chars.count, start + length)
    var out = String(chars[start..<end]).trimmingCharacters(in: .whitespaces)
    if start > 0 { out = "…" + out }
    if end < chars.count { out += "…" }
    return out
  }

  /// Vorschläge, wenn nichts gefunden wurde: Überschriften, die mit einem Wortanfang der Anfrage beginnen; sonst Einstiege.
  public static func suggestions(for query: String, in all: [HandbookChapter] = chapters, limit: Int = 4) -> [String] {
    let stems = words(query).map { String($0.prefix(4)) }.filter { $0.count >= 3 }
    let headings = all.flatMap(\.sections).map(\.heading)
    let near = headings.filter { h in
      let f = fold(h)
      return stems.contains { f.contains($0) }
    }
    return Array((near.isEmpty ? all.compactMap(\.sections.first?.heading) : near).prefix(limit))
  }

  /// Kapitel und Abschnitt zu einer Abschnitts-Kennung.
  public static func locate(_ sectionId: String, in all: [HandbookChapter] = chapters) -> (chapter: HandbookChapter, section: HandbookSection)? {
    for c in all { if let s = c.sections.first(where: { $0.id == sectionId }) { return (c, s) } }
    return nil
  }

  /// Das ganze Handbuch als Text (für docs/HANDBUCH.txt und die DMG).
  public static var text: String {
    var out = "Lumi – Handbuch\n===============\n"
    for chapter in chapters {
      out += "\n\n\(chapter.title)\n" + String(repeating: "-", count: chapter.title.count) + "\n"
      for s in chapter.sections {
        out += "\n\(s.heading)\n\(s.body)\n"
        let see = s.related.compactMap { locate($0)?.section.heading }
        if !see.isEmpty { out += "Siehe auch: " + see.joined(separator: ", ") + "\n" }
      }
    }
    return out
  }
}

public struct HandbookView: View {
  @State private var query: String
  @State private var selected = HandbookContent.chapters[0].id
  @State private var target: String?
  @Environment(\.tabySnapshot) private var snapshot

  public init(initialQuery: String = "") { _query = State(initialValue: initialQuery) }

  private var searching: Bool { !HandbookContent.words(query).isEmpty }
  private var hits: [HandbookHit] { HandbookContent.search(query) }
  private var toc: [HandbookChapter] { HandbookContent.chapters(matching: query) }
  private var current: HandbookChapter? {
    HandbookContent.chapters.first { $0.id == selected } ?? HandbookContent.chapters.first
  }

  private func open(_ sectionId: String) {
    guard let found = HandbookContent.locate(sectionId) else { return }
    query = ""
    selected = found.chapter.id
    target = sectionId
  }

  /// Snapshots: ImageRenderer zeichnet ScrollView nicht, also dort der Inhalt direkt.
  @ViewBuilder private func scrolling<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    if snapshot { content() } else { ScrollView { content() } }
  }

  public var body: some View {
    HStack(alignment: .top, spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        RuhigField(placeholder: "Im Handbuch suchen…", text: $query, icon: "magnifyingglass", showsReturn: false) { EmptyView() }
        scrolling { contents }
      }
      .frame(width: 210)
      .padding(14)
      Rectangle().fill(Theme.hairline).frame(width: 1)
      ScrollViewReader { proxy in
        scrolling {
          VStack(alignment: .leading, spacing: 14) {
            if searching { results } else if let c = current { chapter(c) }
          }
          .frame(maxWidth: .infinity, alignment: .topLeading)
          .padding(22)
        }
        .onChange(of: target) { _, id in
          guard let id else { return }
          withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .top) }
          target = nil
        }
      }
    }
  }

  /// Inhaltsverzeichnis: Kapitel; beim gewählten (oder bei Suche: bei allen mit Treffern) die Abschnitte als Anker.
  private var contents: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(toc) { c in
        SidebarRow(title: c.title, symbol: c.symbol, selected: !searching && current?.id == c.id) {
          query = ""; selected = c.id
        }
        if searching || current?.id == c.id {
          ForEach(c.sections, id: \.id) { s in
            Button { open(s.id) } label: {
              Text(s.heading).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 30).padding(.vertical, 2)
            }
            .buttonStyle(.plain)
          }
        }
      }
      if toc.isEmpty {
        Text("Nichts gefunden.").font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(8)
      }
    }
  }

  private func chapter(_ c: HandbookChapter) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(c.title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)
      ForEach(c.sections, id: \.id) { s in
        VStack(alignment: .leading, spacing: 4) {
          Text(s.heading).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
          Text(s.body).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          let see = s.related.compactMap { HandbookContent.locate($0)?.section }
          if !see.isEmpty {
            HStack(spacing: 2) {
              Text("Siehe auch").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
              ForEach(see, id: \.id) { r in
                Button(r.heading) { open(r.id) }.buttonStyle(RuhigLinkStyle())
              }
            }
          }
        }
        .id(s.id)
      }
    }
  }

  private var results: some View {
    VStack(alignment: .leading, spacing: 14) {
      RuhigCap(text: "Treffer", count: hits.count)
      if hits.isEmpty {
        Text("Zu „\(query.trimmingCharacters(in: .whitespaces))“ steht nichts im Handbuch. Versuch ein anderes Wort oder schau hier:")
          .font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 2) {
          ForEach(HandbookContent.suggestions(for: query), id: \.self) { h in
            Button(h) { query = h }.buttonStyle(RuhigLinkStyle())
          }
        }
      }
      ForEach(hits, id: \.section.id) { hit in
        Button { open(hit.section.id) } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text(highlighted(hit.section.heading, size: 13, weight: .semibold, base: Theme.text))
            Text(hit.chapterTitle).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
            Text(highlighted(hit.snippet, size: 12, weight: .regular, base: Theme.secondary))
              .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
  }

  /// Hebt die Suchwörter hervor (Textfarbe, fett) – nur Theme-Farben.
  private func highlighted(_ text: String, size: CGFloat, weight: Font.Weight, base: Color) -> AttributedString {
    var out = AttributedString(text)
    out.foregroundColor = base
    out.font = .system(size: size, weight: weight)
    let chars = Array(text)
    let folded = HandbookContent.fold(text)
    guard Array(folded).count == chars.count else { return out }
    for term in HandbookContent.words(query) {
      var from = folded.startIndex
      while let r = folded.range(of: term, range: from..<folded.endIndex) {
        let lo = folded.distance(from: folded.startIndex, to: r.lowerBound)
        let hi = folded.distance(from: folded.startIndex, to: r.upperBound)
        let a = out.index(out.startIndex, offsetByCharacters: lo)
        let b = out.index(out.startIndex, offsetByCharacters: hi)
        out[a..<b].foregroundColor = Theme.text
        out[a..<b].font = .system(size: size, weight: .bold)
        from = r.upperBound
      }
    }
    return out
  }
}
