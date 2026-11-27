// Prüfungen für den Reiter „Laufwerke“: Regeln (Schnellzugriffe, Laufwerk eines Pfads, Wegweiser) und Snapshots.
import Foundation
import SwiftUI
import TabyCore

enum DrivesChecks {
  private static let nas = NetworkDrive(name: "Büro-NAS", path: "/Volumes/Büro-NAS")
  private static let backup = NetworkDrive(name: "Backup", path: "/Volumes/Büro-NAS/Backup")

  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Laufwerke: Schnellzugriffe merken, doppelt antippen nimmt sie wieder heraus; kaputtes JSON ist leer") {
        var list = DrivesLogic.toggled("/Volumes/A/x", in: [])
        list = DrivesLogic.toggled("/Volumes/A/y", in: list)
        try expectEqual(DrivesLogic.shortcuts(DrivesLogic.encode(list)), ["/Volumes/A/x", "/Volumes/A/y"])
        try expectEqual(DrivesLogic.toggled("/Volumes/A/x", in: list), ["/Volumes/A/y"])
        try expectEqual(DrivesLogic.shortcuts("kein json"), [])
      },
      CheckCase("Laufwerke: Laufwerk eines Pfads (nur ganze Ordnernamen), Ordner darüber endet an der Wurzel, Wegweiser") {
        try expectEqual(DrivesLogic.drive(of: "/Volumes/Büro-NAS/Projekte", in: [nas])?.name, "Büro-NAS")
        try expectEqual(DrivesLogic.drive(of: "/Volumes/Büro-NAS-alt/x", in: [nas])?.name, nil)
        try expectEqual(DrivesLogic.drive(of: "/Volumes/Büro-NAS/Backup/2026", in: [nas, backup])?.name, "Backup", "das innerste")
        try expectEqual(DrivesLogic.parent(of: "/Volumes/Büro-NAS/Projekte/2026", drive: nas), "/Volumes/Büro-NAS/Projekte")
        try expectEqual(DrivesLogic.parent(of: nas.path, drive: nas), nil)
        try expectEqual(DrivesLogic.crumb("/Volumes/Büro-NAS/Projekte/2026", drive: nas), "Büro-NAS / Projekte / 2026")
        try expectEqual(DrivesLogic.crumb(nas.path, drive: nas), "Büro-NAS")
      },
      CheckCase("Laufwerke: Zusammenfassen nur für lesbare Dateitypen, nie für Ordner") {
        try expect(DrivesLogic.canSummarize(DriveEntry(path: "/V/a.PDF", name: "a.PDF", isFolder: false)))
        try expect(!DrivesLogic.canSummarize(DriveEntry(path: "/V/a.zip", name: "a.zip", isFolder: false)))
        try expect(!DrivesLogic.canSummarize(DriveEntry(path: "/V/ordner.pdf", name: "ordner.pdf", isFolder: true)))
      },
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    [
      SnapshotSpec("view-drives", size: ViewSnapshots.size) {
        let model = AppModel(services: FakeServices(sample: false))
        let entries = [DriveEntry(path: nas.path + "/Projekte", name: "Projekte", isFolder: true, modifiedAt: "2026-10-14T09:00"),
                       DriveEntry(path: nas.path + "/Verträge", name: "Verträge", isFolder: true),
                       DriveEntry(path: nas.path + "/Angebot Kunde A.pdf", name: "Angebot Kunde A.pdf", isFolder: false, size: 1_240_000)]
        return AnyView(DrivesView(state: AppState(), preset: ([nas, NetworkDrive(name: "Fotos", path: "/Volumes/Fotos")], nas.path, entries))
          .environmentObject(model).environment(\.tabySnapshot, true).frame(maxHeight: .infinity, alignment: .top))
      },
      SnapshotSpec("view-drives-empty", size: ViewSnapshots.size) {
        let model = AppModel(services: FakeServices(sample: false))
        return AnyView(DrivesView(state: AppState(), preset: ([], "", []))
          .environmentObject(model).environment(\.tabySnapshot, true).frame(maxHeight: .infinity, alignment: .top))
      },
    ]
  }
}
