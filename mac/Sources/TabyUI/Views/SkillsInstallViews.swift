// Formulare des Reiters Skills: „Neuen Skill anlegen“ und „Skill installieren“ (Quelle, Vorschau, Fehler, Hinweis nach dem
// Installieren). Installiert wird nur auf Klick auf „Installieren“, und zwar genau der Text der Vorschau.
import AppKit
import SwiftUI
import TabyCore
import UniformTypeIdentifiers

// MARK: - Neuen Skill anlegen

struct NewSkillForm: View {
  @ObservedObject var skills: SkillsPageModel
  let mods: [ModInfo]
  let stopped: Bool
  @EnvironmentObject private var model: AppModel

  /// Werkzeuge aus der Registry (Chat-Werkzeuge und Mail/Kontakte); der Skill bekommt nur die angehakten, sonst nur lesende.
  private static let toolNames: [String] =
    (ToolRegistry.definitions + MailTools.definitions + ContactTools.defs).map(\.name).sorted()

  private var command: String { skills.ownCommand }
  private var problem: String? { SkillsLogic.commandProblem(command, existing: mods) }
  private var canCreate: Bool {
    SkillsLogic.canCreate(name: skills.name, when: skills.when, steps: skills.steps, command: command, existing: mods) && !skills.busy && !stopped
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Neuen Skill anlegen").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
        .accessibilityAddTraits(.isHeader)
      field("Name") {
        RuhigField(placeholder: "Mails zusammenfassen", text: $skills.name, icon: "pencil", showsReturn: false) { EmptyView() }
        if !skills.name.isEmpty, let problem {
          RuhigMeta(text: problem, dot: .warn, tone: Theme.secondary, lines: 3).padding(.top, 2)
        }
      }
      field("Wann nutzen") {
        RuhigField(placeholder: "Ein Satz: Wann soll Lumi diesen Skill nehmen?", text: $skills.when, icon: "pencil", showsReturn: false) { EmptyView() }
      }
      field("Schritte (einer je Zeile)") {
        TextArea(placeholder: "1. Ungelesene Mails der letzten 24 Stunden listen\n2. Je Mail einen Satz schreiben", text: $skills.steps, minHeight: 84)
      }
      HStack(spacing: 8) {
        Text(command.isEmpty ? "Befehl entsteht aus dem Namen" : "Befehl /\(command)").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        Spacer(minLength: 4)
        Text(skills.chosenOwnTools.isEmpty ? "Werkzeuge: nur Lesen" : "Werkzeuge: \(skills.chosenOwnTools.count) gewählt")
          .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        Button(skills.showTools ? "Fertig" : "Wählen") { withAnimation(Theme.spring) { skills.showTools.toggle() } }
          .buttonStyle(RuhigLinkStyle())
      }
      if skills.showTools {
        VStack(alignment: .leading, spacing: 4) {
          Text("Werkzeuge, die der Skill nutzen darf (ohne Auswahl: nur lesende)").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
          CappedScroll(maxHeight: 96) {
            WrapLayout(spacing: 4) {
              ForEach(Self.toolNames, id: \.self) { t in
                ChoiceChip(text: t, selected: skills.chosenOwnTools.contains(t)) {
                  if skills.chosenOwnTools.contains(t) { skills.chosenOwnTools.remove(t) } else { skills.chosenOwnTools.insert(t) }
                }
              }
            }
          }
        }
        .transition(.opacity)
      }
      if let e = skills.formError { RuhigMeta(text: e, dot: .warn, tone: Theme.secondary, lines: 4) }
      if stopped { RuhigMeta(text: StopLogic.lockedMessage, dot: .warn, tone: Theme.secondary, lines: 2) }
      HStack(spacing: 8) {
        Spacer(minLength: 0)
        Button("Abbrechen") { withAnimation(Theme.spring) { skills.resetNew(); skills.backToList() } }
          .buttonStyle(RuhigButtonStyle())
        Button("Anlegen") {
          Task { await skills.create(services: model.services, mods: mods, stopped: stopped, refresh: { await model.refresh() }) }
        }
        .buttonStyle(RuhigButtonStyle(primary: true))
        .disabled(!canCreate)
      }
    }
  }

  private func field<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      RuhigCap(text: title)
      content()
    }
  }
}

// MARK: - Skill installieren

struct SkillInstallForm: View {
  @ObservedObject var skills: SkillsPageModel
  let mods: [ModInfo]
  let stopped: Bool
  @EnvironmentObject private var model: AppModel
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    if let p = skills.preview {
      SkillPreviewView(preview: p, skills: skills, mods: mods, stopped: stopped)
    } else {
      source
    }
  }

  private var source: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Skill installieren").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
        .accessibilityAddTraits(.isHeader)
      RuhigSeg(items: SkillsPageModel.SourceKind.allCases.map { ($0, $0.title) }, selected: skills.sourceKind) { k in
        withAnimation(Theme.snappy) { skills.sourceKind = k; skills.issue = nil }
      }
      switch skills.sourceKind {
      case .folder:
        note("Wähle einen Ordner, in dem eine Datei „SKILL.md“ liegt, zum Beispiel einen Skill aus ~/.claude/skills.")
        Button("Ordner wählen …") { chooseFolder() }.buttonStyle(RuhigButtonStyle()).disabled(stopped || skills.busy)
      case .file:
        note("Eine .zip- oder .skill-Datei, zum Beispiel von Claude heruntergeladen. Sie wird nicht entpackt; Lumi liest nur die Datei SKILL.md darin.")
        Button("Datei wählen …") { chooseFile() }.buttonStyle(RuhigButtonStyle()).disabled(stopped || skills.busy)
      case .github:
        VStack(alignment: .leading, spacing: 4) {
          RuhigCap(text: "GitHub-Adresse")
          RuhigField(placeholder: "github.com/anthropics/skills/tree/main/skills/…", text: $skills.address, icon: "link",
                     showsReturn: false, onSubmit: { checkGitHub() }) {
            Button("Prüfen") { checkGitHub() }
              .buttonStyle(RuhigButtonStyle(primary: true))
              .disabled(skills.address.trimmingCharacters(in: .whitespaces).isEmpty || stopped || skills.busy)
          }
        }
        note("Nur github.com über https. Beim Prüfen sieht GitHub die Internetadresse deines Macs. Bei „Nur lokal“ ist dieser Weg gesperrt.")
      }
      if skills.busy {
        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Prüfe …").font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
      }
      if let issue = skills.issue { issueView(issue) }
      if stopped, skills.issue == nil { RuhigMeta(text: StopLogic.lockedMessage, dot: .warn, tone: Theme.secondary, lines: 2) }
      HStack { Button("Abbrechen") { withAnimation(Theme.spring) { skills.backToList() } }.buttonStyle(RuhigButtonStyle()); Spacer(minLength: 0) }
    }
  }

  private func note(_ t: String) -> some View {
    Text(t).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
  }

  // MARK: Fehler

  @ViewBuilder private func issueView(_ issue: SkillIssue) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      RuhigMeta(text: issue.text, dot: .warn, tone: Theme.secondary, lines: 6)
        .accessibilityElement(children: .combine)
      if issue.kind == .choice {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(issue.choices, id: \.self) { url in
            Button { Task { await skills.pickChoice(url, services: model.services, stopped: stopped) } } label: {
              RuhigRow(minHeight: 32) {
                Text(Self.shortChoice(url)).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
                Spacer(minLength: 4)
                Text("Prüfen").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
              }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(Self.shortChoice(url)) prüfen")
          }
        }
      }
      HStack(spacing: 4) {
        if issue.kind == .address { Button("Adresse ändern") { skills.issue = nil }.buttonStyle(RuhigLinkStyle()) }
        if issue.canRetry {
          Button("Erneut versuchen") { Task { await skills.retry(services: model.services, stopped: stopped) } }
            .buttonStyle(RuhigLinkStyle()).disabled(stopped)
        }
        if issue.kind != .address && issue.kind != .choice {
          Button("Andere Quelle") { withAnimation(Theme.spring) { skills.issue = nil; skills.sourceKind = .folder } }
            .buttonStyle(RuhigLinkStyle())
        }
      }
    }
    .transition(.opacity)
  }

  /// Letzter Teil der Adresse: „…/skills/pdf“ → „pdf“.
  static func shortChoice(_ url: String) -> String { url.split(separator: "/").last.map(String.init) ?? url }

  // MARK: Systemdialoge (nur auf Klick)

  private func chooseFolder() {
    guard !snapshot else { return }
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Prüfen"
    panel.message = "Ordner mit einer Datei SKILL.md wählen. Lumi liest nur diese Datei."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { await skills.check(.folder(url.path), services: model.services, stopped: stopped) }
  }

  private func chooseFile() {
    guard !snapshot else { return }
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Prüfen"
    panel.message = ".zip- oder .skill-Datei (oder eine einzelne SKILL.md) wählen."
    // „.skill“ kennt macOS nicht; es ist ein ZIP-Archiv. Darum nicht nach Typ filtern: der Kern prüft die Endung.
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { await skills.check(.file(url.path), services: model.services, stopped: stopped) }
  }

  private func checkGitHub() { Task { await skills.checkGitHub(services: model.services, stopped: stopped) } }
}

// MARK: - Vorschau

struct SkillPreviewView: View {
  let preview: SkillImportPreview
  @ObservedObject var skills: SkillsPageModel
  let mods: [ModInfo]
  let stopped: Bool
  @EnvironmentObject private var model: AppModel

  /// Skripte laufen nie; alles andere im Paket wird nicht übernommen.
  static func skippedReason(_ file: String) -> String {
    let l = file.lowercased()
    let script = l.hasPrefix("scripts/") || [".py", ".sh", ".js", ".ts", ".rb", ".pl", ".command"].contains { l.hasSuffix($0) }
    return script ? "Skripte laufen in Lumi nie" : "Zusatzdatei, nicht übernommen"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Skill installieren · Vorschau").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
        .accessibilityAddTraits(.isHeader)
      // Leiste: der Text kommt von außen.
      HStack(alignment: .top, spacing: 8) {
        RuhigDot(kind: .warn).padding(.top, 5)
        VStack(alignment: .leading, spacing: 2) {
          Text("Dieser Text kommt von außen").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
          Text("Er kann Lumi nicht mehr erlauben, als du freigibst. Rückfragen und Notaus gelten weiter. Skripte werden nicht ausgeführt.")
            .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      .accessibilityElement(children: .combine)
      VStack(alignment: .leading, spacing: 2) {
        Text(preview.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
        Text("\(preview.sourceLabel) · \(SkillsLogic.sizeText(preview.byteCount))").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
      if !preview.description.isEmpty {
        Text(preview.description).font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: 4) {
        RuhigCap(text: "Befehl")
        RuhigField(placeholder: "wochenplan", text: $skills.command, icon: "command", showsReturn: false) { EmptyView() }
        if let c = skills.commandProblem { RuhigMeta(text: c, dot: .warn, tone: Theme.secondary, lines: 3).padding(.top, 2) }
      }
      VStack(alignment: .leading, spacing: 4) {
        RuhigCap(text: "Ganzer Text der Anleitung")
        // Der lange Text scrollt für sich, damit „Installieren“ ohne Scrollen der Seite sichtbar bleibt.
        ScrollView(.vertical) {
          Text(preview.bodyText).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 200)
        .padding(.leading, 10)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.surface3).frame(width: 2) }
      }
      ForEach(preview.suspicious, id: \.self) { s in
        RuhigMeta(text: "Auffällig: " + s, dot: .warn, tone: Theme.secondary, lines: 4)
      }
      if !preview.skippedFiles.isEmpty {
        VStack(alignment: .leading, spacing: 3) {
          RuhigCap(text: "Nicht ausgeführt, nicht übernommen")
          ForEach(preview.skippedFiles, id: \.self) { f in
            Text("\(f) – \(Self.skippedReason(f))").font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      if !preview.ignored.isEmpty {
        VStack(alignment: .leading, spacing: 3) {
          RuhigCap(text: "Ignoriert")
          ForEach(preview.ignored, id: \.self) { i in
            Text(i).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
          }
          Text("Rechte aus der Datei gelten nicht. Rechte vergibst nur du.").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
        }
      }
      VStack(alignment: .leading, spacing: 4) {
        if !preview.allowedTools.isEmpty {
          RuhigCap(text: "Werkzeuge (nur Lesen)")
          WrapLayout(spacing: 4) {
            ForEach(preview.allowedTools, id: \.self) { t in
              ChoiceChip(text: SkillsLogic.toolLabel(t), selected: skills.chosenTools.contains(t)) {
                if skills.chosenTools.contains(t) { skills.chosenTools.remove(t) } else { skills.chosenTools.insert(t) }
              }
            }
          }
        }
        Text("Danach ist der Skill noch aus. Du schaltest ihn in der Liste ein.").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
      }
      if let issue = skills.issue { RuhigMeta(text: issue.text, dot: .warn, tone: Theme.secondary, lines: 4) }
      if stopped { RuhigMeta(text: StopLogic.lockedMessage, dot: .warn, tone: Theme.secondary, lines: 2) }
      HStack(spacing: 8) {
        Spacer(minLength: 0)
        Button("Abbrechen") { withAnimation(Theme.spring) { skills.closePreview() } }.buttonStyle(RuhigButtonStyle())
        Button("Installieren") {
          Task { await skills.install(services: model.services, mods: mods, stopped: stopped, refresh: { await model.refresh() }) }
        }
        .buttonStyle(RuhigButtonStyle(primary: true))
        .disabled(skills.busy || stopped)
        .accessibilityHint("Installiert genau den Text, den du hier siehst. Der Skill bleibt danach aus.")
      }
    }
  }
}

// MARK: - Hinweis nach einer Aktion

/// Ruhiger Hinweis unten auf der Seite (Toast): Text und, wenn es etwas zurückzunehmen gibt, „Rückgängig“.
struct SkillsToastView: View {
  let toast: SkillsPageModel.Toast
  let onUndo: (() -> Void)?
  @State private var shown = false
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.tabySnapshot) private var snapshot

  var body: some View {
    HStack(spacing: 10) {
      Text(toast.text).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
      if let onUndo, toast.undoSkill != nil {
        Button("Rückgängig", action: onUndo).buttonStyle(RuhigLinkStyle())
      }
    }
    .padding(.horizontal, 14).padding(.vertical, 9)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface3))
    .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
    .opacity(shown || snapshot ? 1 : 0)
    .offset(y: shown || snapshot || reduce ? 0 : 6)
    .onAppear { withAnimation(reduce ? nil : Theme.spring) { shown = true } }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(toast.text)
  }
}
