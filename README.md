# Lumi

Your assistant in the MacBook notch: tasks, notes, habits and appointments,
day planning, day start and wrap-up, focus timer, messages and mods –
operated through a chat with a freely selectable model (OpenRouter) or
Apple Intelligence. Native macOS app in Swift/SwiftUI.

The app itself is in German. This README is in English; the in-app handbook and the
[tour](docs/ANLEITUNG.md) are in German.

## What Lumi can do

- **Notch:** closed, Lumi sits on the left, weather, mod texts and unread messages
  roll through the middle, and the number of open tasks is on the right. One click
  opens the island with all tabs. Mail and messages show open replies as a number
  on the sidebar. Use the button at the top of the island to show two tabs side by side.
- **Tasks and focus:** duration, "Start now" with automatic moving up of the remaining
  tasks, breaks, status (Open / In progress / Info missing), flags, and a view menu for
  grouping and filtering. Create your own groups under Settings → Notch, name them and
  drag tabs into them.
- **Notes:** a small Markdown editor, notes attached to tasks and appointments. For an
  appointment you tick which notes to take along; the note list can be collapsed.
- **Meetings:** agenda in advance, local note-taking (text only, with everyone's consent),
  task suggestions with a quote, summary afterwards.
- **Explain:** select text, press Ctrl+Option+E, and Lumi explains and reads it aloud –
  or drafts a reply with "Draft answer".
- **Circle and ask:** Ctrl+Option+K, circle an area, ask by voice ("What is this?");
  text recognition runs on the Mac only (needs the screen recording permission).
- **Moving:** Settings → Backups → "Export everything" / "Import from file" moves notes,
  tasks and appointments to another Mac.
- **Day plan, habits:** schedule tasks at a fixed time or automatically.
- **Calendar and reminders:** Apple Calendar/Reminders, ICS and Notion calendars;
  Lumi checks conflicts itself, not the model. The month view shows, as you choose,
  appointments, tasks of the day, free time and individual calendars.
- **Obsidian:** Lumi searches your vault and, on request, saves notes there. With
  "Obsidian as memory", Lumi stores short conversation summaries in the Conversations folder.
- **Notion:** several sources (tickets, to-dos, weekly) with checking off back to Notion.
- **Connections:** iMessage, Slack (your own Slack app), Element/Matrix (encrypted,
  confirmation by emoji comparison) and Apple Mail.
- **Mods:** your own scripts and shortcuts plus a library of ready-made mods,
  e.g. "Weather in the notch" for your home town (Settings → Notch → Home town).
- **Updates:** Settings → Updates → "Update now" (see below).
- The briefing also works without a model and without a network.

A tour with pictures (German): **[docs/ANLEITUNG.md](docs/ANLEITUNG.md)**

Telegram while the Mac sleeps: a small server of your own, see **[relay/README.md](relay/README.md)**.

## Download

**[⬇ Lumi.dmg (current version: Build 1500, 20.12.2026)](https://github.com/Felix-23-1/Lumi/raw/main/download/Lumi.dmg)**

Also: [Lumi einrichten.command](https://github.com/Felix-23-1/Lumi/raw/main/download/Lumi%20einrichten.command)
(also inside the DMG) and the [guide](download/Anleitung.txt) (German).

In short:
1. Open the DMG and drag Lumi.app to "Programme" (Applications).
2. Open Terminal, type `sh ` , drag "Lumi einrichten.command" into the window, press Enter.
   This creates a certificate of your own on your Mac and signs Lumi with it
   (no Apple account, no Xcode needed). The DMG contains no third-party signature.
3. The setup assistant walks you through model, calendar, reminders,
   speech and shortcuts.
4. Later versions arrive through the update button in the settings.

Requirements: macOS 14 (Sonoma) or newer, Apple Silicon or Intel.

## Download / update

Updates come automatically from GitHub; in Lumi under Settings → Updates.

For the owner: before publishing, enter the news in `mac/RELEASE-NOTES.txt`
(at most 600 characters, empty = no notes) and commit it. Then run
`mac/scripts/publish-dmg.sh` and commit `download/` as well. The notes appear
in the update notice; the signature does not cover them.

Element is not included in the download DMG (the Matrix library makes the app
about 100 MB larger). If you need Element, build Lumi yourself (see below).

## Building (for the rights holder only)

Under the [LICENSE](LICENSE), your own builds are not permitted without written permission.
The steps below are for developing Lumi itself.

Only the Command Line Tools are needed (`xcode-select --install`).

```bash
cd mac
./scripts/verify.sh        # build + all checks
./scripts/bundle.sh        # build/Lumi.app
./scripts/personal-dmg.sh  # own DMG, signed with a local certificate
./scripts/publish-dmg.sh   # friends DMG + version.json into download/ (then commit)
```

With Element: run `./scripts/build-matrix-sdk.sh` once (needs Rust); after that
`bundle.sh` builds Element in automatically.

## Structure

- `mac/Sources/TabyCore` – core without UI: storage (SQLite), tools,
  model connection, planner, calendar, reminders, Notion, messages, MCP,
  mods, updates.
- `mac/Sources/TabyUI` – SwiftUI: notch island, mascot, views.
- `mac/Sources/TabyApp` – startup and wiring.
- `mac/Sources/TabyChecks` – check program (`swift run TabyChecks`).
- `docs/` – decisions, roadmap, hand tests, blockers (mostly German).

Data stays on the Mac (`~/Library/Application Support/de.felix.taby`),
keys and tokens in the macOS keychain.

## License

Lumi is **source-available, not open source**: the code may be viewed, but copying,
modifying, your own builds, redistribution and selling are not permitted without written
permission. Name, mascot, logo and sounds are protected. The official app may be used
privately. Details: [LICENSE](LICENSE).
