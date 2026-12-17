// Ansicht des Handbuchs: Startseite, sechs Gruppen als Akkordeon, ein Thema mit Pfad und aufklappbaren Abschnitten,
// „Häufige Fragen“, „Tastenkürzel“ und die Suche (Treffer nach Kapitel, ↑ ↓ ⏎). Modell, Wertung und Texte: Handbook.swift;
// Gliederung: HandbookStructure.swift. Design „Ruhig (Flow)“: nur RuhigKit-Bausteine und Theme-Farben.
import SwiftUI

public enum HandbookPage: Equatable, Sendable {
  case overview, faq, shortcuts
  case chapter(String)
}

public struct HandbookView: View {
  static let lastReadKey = "lumi.handbook.lastChapter"
  static let sidebarWidth: CGFloat = 224
  /// Unter dieser Breite wird die Leiste zur Pille „Themen“.
  static let compactBelow: CGFloat = 640

  @State private var query: String
  @State private var page: HandbookPage
  @State private var expanded: Set<String> = []
  @State private var openGroup: String?
  @State private var target: String?
  @State private var hitIndex: Int
  @State private var focusTick = 0
  @State private var themesOpen: Bool
  @State private var lastChapter: String?
  private let compactOverride: Bool?
  private let expandAll: Bool
  private let onOpenChat: (() -> Void)?
  @Environment(\.tabySnapshot) private var snapshot

  /// `onOpenChat`: öffnet den Chat (für „Im Chat einfügen“ und „Lumi fragen“); der Text steht dann im Eingabefeld, gesendet wird nichts.
  public init(initialQuery: String = "", initialPage: HandbookPage = .overview, expandAll: Bool = false, lastRead: String? = nil,
              compact: Bool? = nil, themesOpen: Bool = false, selectedHit: Int = 0, onOpenChat: (() -> Void)? = nil) {
    _query = State(initialValue: initialQuery)
    _page = State(initialValue: initialPage)
    _lastChapter = State(initialValue: lastRead)
    _themesOpen = State(initialValue: themesOpen)
    _hitIndex = State(initialValue: selectedHit)
    self.compactOverride = compact
    self.expandAll = expandAll
    self.onOpenChat = onOpenChat
    if case .chapter(let id) = initialPage, let c = HandbookContent.chapters.first(where: { $0.id == id }) {
      _openGroup = State(initialValue: HandbookContent.group(ofChapter: id)?.id)
      _expanded = State(initialValue: Set(c.sections.first.map { [$0.id] } ?? []))
    }
  }

  private var searching: Bool { !HandbookContent.words(query).isEmpty }
  private var hits: [HandbookHit] { HandbookContent.search(query) }
  private var hitGroups: [(chapterId: String, title: String, hits: [HandbookHit])] { HandbookContent.grouped(hits) }
  private var flatHits: [HandbookHit] { hitGroups.flatMap(\.hits) }
  private var chapters: [HandbookChapter] { HandbookContent.chapters }
  private var currentChapter: HandbookChapter? {
    if case .chapter(let id) = page { return chapters.first { $0.id == id } }
    return nil
  }

  // MARK: Aktionen

  private func show(_ newPage: HandbookPage, target section: String? = nil) {
    withAnimation(Theme.snappy) {
      query = ""; hitIndex = 0; themesOpen = false
      page = newPage
      if case .chapter(let id) = newPage, let c = chapters.first(where: { $0.id == id }) {
        openGroup = HandbookContent.group(ofChapter: id)?.id
        expanded = Set([c.sections.first?.id, section].compactMap { $0 })
        lastChapter = id
        if !snapshot { UserDefaults.standard.set(id, forKey: Self.lastReadKey) }
      }
    }
    if let section { target = section }
  }

  private func open(_ sectionId: String) {
    guard let found = HandbookContent.locate(sectionId) else { return }
    show(.chapter(found.chapter.id), target: sectionId)
  }

  private func askLumi(_ text: String) {
    ChatController.shared.input = text
    onOpenChat?()
  }

  private func openSelectedHit() {
    let all = flatHits
    guard all.indices.contains(hitIndex) else { return }
    open(all[hitIndex].section.id)
  }

  private func moveHit(_ d: Int) {
    let n = flatHits.count
    guard n > 0 else { return }
    hitIndex = min(n - 1, max(0, hitIndex + d))
  }

  /// Snapshots: ImageRenderer zeichnet ScrollView nicht, also dort der Inhalt direkt.
  @ViewBuilder private func scrolling<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    if snapshot { content() } else { ScrollView { content() } }
  }

  // MARK: Gerüst

  public var body: some View {
    GeometryReader { geo in
      let compact = compactOverride ?? (geo.size.width < Self.compactBelow)
      Group {
        if compact {
          VStack(spacing: 0) {
            HStack(spacing: 8) {
              searchField
              Button("Themen") { withAnimation(Theme.snappy) { themesOpen.toggle() } }.buttonStyle(RuhigButtonStyle())
            }
            .padding(12)
            ZStack(alignment: .top) {
              mainColumn
              if themesOpen {
                scrolling { navigation }
                  .padding(10)
                  .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface2))
                  .padding(.horizontal, 12)
                  .frame(maxHeight: snapshot ? nil : max(180, geo.size.height - 120))
                  .fixedSize(horizontal: false, vertical: snapshot)
              }
            }
          }
        } else {
          HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
              searchField
              scrolling { navigation }
            }
            .frame(width: Self.sidebarWidth)
            .padding(.horizontal, 12).padding(.vertical, 14)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            mainColumn
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .onAppear { if lastChapter == nil && !snapshot { lastChapter = UserDefaults.standard.string(forKey: Self.lastReadKey) } }
    .onChange(of: query) { _, _ in hitIndex = 0 }
    .onKeyPress(.downArrow) { guard searching else { return .ignored }; moveHit(1); return .handled }
    .onKeyPress(.upArrow) { guard searching else { return .ignored }; moveHit(-1); return .handled }
    .onKeyPress(.escape) { guard searching else { return .ignored }; query = ""; return .handled }
    // ⌘F: Fokus ins Suchfeld.
    .background(Button("") { focusTick += 1 }.keyboardShortcut("f", modifiers: .command).opacity(0).accessibilityHidden(true))
  }

  private var searchField: some View {
    RuhigField(placeholder: "Suchen…", text: $query, icon: "magnifyingglass", focusTick: focusTick, showsReturn: false,
               onSubmit: openSelectedHit) { RuhigKbd(key: searching ? "Esc" : "⌘F") }
  }

  private var mainColumn: some View {
    ScrollViewReader { proxy in
      scrolling {
        VStack(alignment: .leading, spacing: 14) {
          if searching { results } else {
            switch page {
            case .overview: overview
            case .faq: faqPage
            case .shortcuts: shortcutsPage
            case .chapter: if let c = currentChapter { chapterPage(c) }
            }
          }
        }
        .frame(maxWidth: 540, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(22)
      }
      .id("\(searching ? "s" : "p")-\(String(describing: page))")
      .onChange(of: target) { _, id in
        guard let id else { return }
        DispatchQueue.main.async {
          withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .top) }
          target = nil
        }
      }
      .onChange(of: hitIndex) { _, i in
        guard searching, flatHits.indices.contains(i) else { return }
        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("hit-\(flatHits[i].section.id)") }
      }
    }
  }

  // MARK: Seitenleiste

  private func sectionCount(_ g: HandbookGroup) -> Int {
    g.chapterIds.compactMap { id in chapters.first { $0.id == id } }.reduce(0) { $0 + $1.sections.count }
  }

  private var navigation: some View {
    VStack(alignment: .leading, spacing: 2) {
      if searching { searchNavigation } else { browseNavigation }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var browseNavigation: some View {
    VStack(alignment: .leading, spacing: 2) {
      SidebarRow(title: "Übersicht", symbol: "square.grid.2x2", selected: page == .overview) { show(.overview) }
      SidebarRow(title: "Häufige Fragen", symbol: "questionmark.circle", selected: page == .faq) { show(.faq) }
      SidebarRow(title: "Tastenkürzel", symbol: "command", selected: page == .shortcuts) { show(.shortcuts) }
      Spacer().frame(height: 8)
      ForEach(HandbookContent.groups) { g in
        groupHeader(g, count: sectionCount(g), open: openGroup == g.id) {
          withAnimation(Theme.snappy) { openGroup = openGroup == g.id ? nil : g.id }
        }
        if openGroup == g.id {
          ForEach(g.chapterIds.compactMap { id in chapters.first { $0.id == id } }) { c in
            chapterRow(c, count: c.sections.count, selected: page == .chapter(c.id)) { show(.chapter(c.id)) }
          }
        }
      }
    }
  }

  @ViewBuilder private var searchNavigation: some View {
    let groups = hitGroups
    if groups.isEmpty {
      Text("Kein Kapitel passt.").font(.system(size: 12)).foregroundStyle(Theme.tertiary).padding(.horizontal, 10).padding(.vertical, 6)
      Button("Suche leeren") { query = "" }.buttonStyle(RuhigLinkStyle())
    }
    ForEach(HandbookContent.groups) { g in
      let inGroup = groups.filter { g.chapterIds.contains($0.chapterId) }
      if !inGroup.isEmpty {
        groupHeader(g, count: inGroup.reduce(0) { $0 + $1.hits.count }, open: true) {}
        ForEach(inGroup, id: \.chapterId) { cg in
          if let c = chapters.first(where: { $0.id == cg.chapterId }) {
            chapterRow(c, count: cg.hits.count, selected: flatHits.indices.contains(hitIndex) && flatHits[hitIndex].chapterId == c.id) {
              if let i = flatHits.firstIndex(where: { $0.chapterId == c.id }) { hitIndex = i }
            }
          }
        }
      }
    }
  }

  private func groupHeader(_ g: HandbookGroup, count: Int, open: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 10)
        Text(g.title).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.5).lineLimit(1)
        Spacer(minLength: 0)
        Text("\(count)").font(.system(size: 11)).monospacedDigit().opacity(0.7)
      }
      .foregroundStyle(Theme.tertiary)
      .padding(.horizontal, 10).padding(.top, 8).frame(minHeight: 28)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(g.title), \(count)")
    .accessibilityAddTraits(.isHeader)
  }

  private func chapterRow(_ c: HandbookChapter, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Text(c.label).font(.system(size: 13, weight: selected ? .semibold : .regular))
          .foregroundStyle(selected ? Theme.text : Theme.secondary).lineLimit(1)
        Spacer(minLength: 0)
        Text("\(count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.tertiary)
      }
      .padding(.leading, 26).padding(.trailing, 10).frame(height: 28)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Theme.surface2 : .clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  // MARK: Startseite

  private var overview: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Handbuch").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)
      Text("\(chapters.count) Kapitel, \(chapters.reduce(0) { $0 + $1.sections.count }) Abschnitte. Such links oder fang mit den vier Schritten an.")
        .font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      RuhigCap(text: "Erste Schritte").padding(.top, 6)
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(HandbookContent.steps.enumerated()), id: \.offset) { i, step in
          Button { open(step.sectionId) } label: {
            RuhigRow(minHeight: 36) {
              Text("\(i + 1)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent).frame(width: 14)
              Text(step.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
              Spacer(minLength: 8)
              Text(HandbookContent.locate(step.sectionId).map { $0.chapter.label } ?? "")
                .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
          }
          .buttonStyle(.plain)
        }
      }
      RuhigCap(text: "Alle Themen").padding(.top, 6)
      VStack(alignment: .leading, spacing: 0) {
        ForEach(HandbookContent.groups) { g in
          Button { if let first = g.chapterIds.first { show(.chapter(first)) } } label: {
            RuhigRow(minHeight: 38) {
              Image(systemName: g.symbol).font(.system(size: 13)).foregroundStyle(Theme.secondary).frame(width: 18)
              Text(g.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
              Text(g.tagline).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
              Spacer(minLength: 8)
              Text("\(g.chapterIds.count) Kapitel").font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
          }
          .buttonStyle(.plain)
        }
      }
      RuhigCap(text: "Gleich nachschlagen").padding(.top, 6)
      HStack(spacing: 2) {
        Button("Häufige Fragen") { show(.faq) }.buttonStyle(RuhigLinkStyle())
        Button("Tastenkürzel") { show(.shortcuts) }.buttonStyle(RuhigLinkStyle())
        Button("Wenn etwas hakt") { show(.chapter(HandbookContent.troubleshootingChapterId)) }.buttonStyle(RuhigLinkStyle())
      }
      if let id = lastChapter, let c = chapters.first(where: { $0.id == id }) {
        HStack(spacing: 6) {
          Text("Zuletzt gelesen").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          Text(c.label).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
          Spacer(minLength: 8)
          Button("Weiterlesen") { show(.chapter(id)) }.buttonStyle(RuhigLinkStyle())
        }
        .padding(.top, 6)
      }
    }
  }

  // MARK: Thema

  private func crumb(_ text: String) -> some View {
    Text(text + " ›").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
  }

  private func chapterPage(_ c: HandbookChapter) -> some View {
    let all = expandAll || c.sections.allSatisfy { expanded.contains($0.id) }
    let index = chapters.firstIndex { $0.id == c.id }
    return VStack(alignment: .leading, spacing: 8) {
      crumb(HandbookContent.group(ofChapter: c.id)?.title ?? "Handbuch")
      Text(c.title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)
      if let sub = c.subtitle {
        Text(sub).font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Text("\(c.sections.count) \(c.sections.count == 1 ? "Abschnitt" : "Abschnitte")").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        Spacer()
        if c.sections.count > 1 {
          Button(all ? "Alle zuklappen" : "Alle aufklappen") {
            withAnimation(Theme.snappy) { expanded = all ? Set(c.sections.prefix(1).map(\.id)) : Set(c.sections.map(\.id)) }
          }
          .buttonStyle(RuhigLinkStyle())
        }
      }
      .padding(.top, 6)
      VStack(alignment: .leading, spacing: 0) {
        ForEach(c.sections, id: \.id) { s in sectionView(s) }
      }
      HStack {
        if let i = index, i > 0 {
          Button("‹ \(chapters[i - 1].label)") { show(.chapter(chapters[i - 1].id)) }.buttonStyle(RuhigLinkStyle())
        }
        Spacer()
        if let i = index, i + 1 < chapters.count {
          Button("\(chapters[i + 1].label) ›") { show(.chapter(chapters[i + 1].id)) }.buttonStyle(RuhigLinkStyle())
        }
      }
      .padding(.top, 12)
    }
  }

  private func sectionView(_ s: HandbookSection) -> some View {
    let isOpen = expandAll || expanded.contains(s.id)
    return VStack(alignment: .leading, spacing: 6) {
      Button {
        withAnimation(Theme.snappy) { if isOpen { expanded.remove(s.id) } else { expanded.insert(s.id) } }
      } label: {
        RuhigRow(minHeight: 34, spacing: 8) {
          Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.tertiary)
            .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 10)
          Text(s.heading).font(.system(size: 13, weight: .semibold)).foregroundStyle(isOpen ? Theme.text : Theme.secondary)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
        }
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(.isButton)
      .accessibilityValue(isOpen ? "aufgeklappt" : "zugeklappt")
      if isOpen {
        VStack(alignment: .leading, spacing: 10) {
          Text(s.body).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          if let sentence = HandbookContent.tryIt(for: s.id) { tryIt(sentence) }
          let see = s.related.compactMap { HandbookContent.locate($0)?.section }
          if !see.isEmpty {
            HStack(spacing: 2) {
              Text("Siehe auch").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
              ForEach(see, id: \.id) { r in Button(r.heading) { open(r.id) }.buttonStyle(RuhigLinkStyle()) }
            }
          }
        }
        .padding(.leading, 18).padding(.bottom, 10)
        .transition(.opacity)
      }
    }
    .id(s.id)
  }

  private func tryIt(_ sentence: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        Circle().fill(Theme.accent).frame(width: 5, height: 5)
        Text("Probier es aus").font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.5).foregroundStyle(Theme.tertiary)
      }
      HStack(spacing: 8) {
        Text("„\(sentence)“").font(.system(size: 13)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 8)
        Button("Im Chat einfügen") { askLumi(sentence) }.buttonStyle(RuhigLinkStyle())
      }
    }
  }

  // MARK: Häufige Fragen und Tastenkürzel

  private var faqPage: some View {
    VStack(alignment: .leading, spacing: 8) {
      crumb("Handbuch")
      Text("Häufige Fragen").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)
      Text("Jede Frage springt zum passenden Abschnitt – kein zweiter Text zum Pflegen.")
        .font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 0) {
        ForEach(HandbookContent.faq, id: \.question) { q in faqRow(q) }
      }
      .padding(.top, 8)
    }
  }

  private func location(of sectionId: String) -> String {
    guard let f = HandbookContent.locate(sectionId) else { return "" }
    let g = HandbookContent.group(ofChapter: f.chapter.id)
    return g?.id == "einstellungen" && f.chapter.id != "einstellungen" ? "Einstellungen › \(f.chapter.label)" : f.chapter.label
  }

  private func faqRow(_ q: HandbookFAQ) -> some View {
    Button { open(q.sectionId) } label: {
      RuhigRow(minHeight: 50) {
        VStack(alignment: .leading, spacing: 2) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(q.question).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            Text(location(of: q.sectionId)).font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
          }
          Text(HandbookContent.locate(q.sectionId).map { HandbookContent.firstSentence($0.section.body) } ?? "")
            .font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(2).multilineTextAlignment(.leading)
        }
        .padding(.vertical, 6)
      }
    }
    .buttonStyle(.plain)
  }

  private var shortcutsPage: some View {
    let global = HandbookContent.shortcuts.filter { $0.evidence.hasPrefix("Control+Option") }
    let inApp = HandbookContent.shortcuts.filter { !$0.evidence.hasPrefix("Control+Option") }
    return VStack(alignment: .leading, spacing: 8) {
      crumb("Handbuch")
      Text("Tastenkürzel").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)
      Text("Alle Kürzel auf einer Seite. Die globalen änderst du unter Einstellungen › Tastenkürzel.")
        .font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      shortcutBlock("Von überall", global).padding(.top, 8)
      shortcutBlock("In Lumi", inApp).padding(.top, 6)
    }
  }

  private func shortcutBlock(_ title: String, _ rows: [HandbookShortcut]) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        RuhigCap(text: title)
        Text("Taste").font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.5).foregroundStyle(Theme.tertiary)
          .frame(width: 150, alignment: .leading)
        Spacer().frame(width: 52)
      }
      ForEach(rows, id: \.action) { r in
        Button { open(r.sectionId) } label: {
          RuhigRow(minHeight: 34, spacing: 8) {
            Text(r.action).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            HStack(spacing: 3) { ForEach(Array(r.keys.enumerated()), id: \.offset) { _, k in RuhigKbd(key: k) } }
              .frame(width: 150, alignment: .leading)
            Text(r.field == nil ? "fest" : "änderbar").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
              .frame(width: 52, alignment: .leading)
          }
        }
        .buttonStyle(.plain)
      }
    }
  }

  // MARK: Suche

  private var results: some View {
    let q = query.trimmingCharacters(in: .whitespaces)
    return VStack(alignment: .leading, spacing: 12) {
      Text("Suche: „\(q)“").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)
      if hits.isEmpty {
        Text("Dazu steht nichts im Handbuch. Versuch ein anderes Wort oder schau hier:")
          .font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        RuhigCap(text: "Häufige Fragen").padding(.top, 4)
        VStack(alignment: .leading, spacing: 0) {
          ForEach(HandbookContent.faq.filter(\.suggested), id: \.question) { q in
            Button { open(q.sectionId) } label: {
              RuhigRow(minHeight: 36) {
                Text(q.question).font(.system(size: 13)).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                Text(location(of: q.sectionId)).font(.system(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
              }
            }
            .buttonStyle(.plain)
          }
        }
        RuhigCap(text: "Oder").padding(.top, 4)
        HStack(spacing: 10) {
          Text("Lumi fragen: „\(q)“").font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(2)
          Spacer(minLength: 8)
          Button("Im Chat fragen") { askLumi(q) }.buttonStyle(RuhigButtonStyle(primary: true))
        }
        HStack(spacing: 6) {
          Text("Alle Themen ansehen").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          Button("Übersicht") { show(.overview) }.buttonStyle(RuhigLinkStyle())
        }
      } else {
        Text("\(hits.count) Treffer in \(hitGroups.count) \(hitGroups.count == 1 ? "Kapitel" : "Kapiteln"), beste zuerst.")
          .font(.system(size: 13)).foregroundStyle(Theme.secondary)
        let flat = flatHits
        ForEach(hitGroups, id: \.chapterId) { g in
          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
              RuhigCap(text: breadcrumb(forChapter: g.chapterId), count: g.hits.count)
            }
            .padding(.top, 8)
            ForEach(g.hits, id: \.section.id) { hit in
              let selected = flat.indices.contains(hitIndex) && flat[hitIndex].section.id == hit.section.id
              Button { open(hit.section.id) } label: {
                VStack(alignment: .leading, spacing: 3) {
                  Text(highlighted(hit.section.heading, size: 13, weight: .semibold, base: Theme.text))
                  Text(highlighted(hit.snippet, size: 12, weight: .regular, base: Theme.secondary))
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Theme.surface2 : .clear))
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .padding(.horizontal, -10)
              .id("hit-\(hit.section.id)")
            }
          }
        }
        HStack(spacing: 6) {
          RuhigKbd(key: "↑"); RuhigKbd(key: "↓"); Text("wählen ·").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
          RuhigKbd(key: "⏎"); Text("öffnen ·").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
          RuhigKbd(key: "Esc"); Text("zurück").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        }
        .padding(.top, 10)
      }
    }
  }

  private func breadcrumb(forChapter id: String) -> String {
    guard let c = chapters.first(where: { $0.id == id }) else { return "" }
    let g = HandbookContent.group(ofChapter: id)
    // Einstellungs-Seiten mit Gruppe, Gruppen mit nur einem Kapitel ohne Doppelung.
    return g?.id == "einstellungen" && id != "einstellungen" ? "Einstellungen › \(c.label)" : (g.map { "\($0.title) › \(c.label)" } ?? c.label)
  }

  /// Hebt die Suchwörter hervor (Akzent, fett) – nur Theme-Farben.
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
        out[a..<b].foregroundColor = Theme.accent
        out[a..<b].font = .system(size: size, weight: .semibold)
        from = r.upperBound
      }
    }
    return out
  }
}
