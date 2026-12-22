// Quellen für Skill-Importe auf der Platte (Plan V, Abschnitt 7): Ordner, `.zip`/`.skill`, einzelne SKILL.md.
// Gelesen wird nur die SKILL.md. Alles andere wird gezählt und benannt, nie geöffnet oder ausgeführt.
// Ordner: kein Symlink (lstat), Datei mit O_NOFOLLOW geöffnet. Archiv: wird nicht entpackt; das Verzeichnis wird
// vor allem anderen geprüft und genau ein Eintrag im Speicher gelesen (Zip-Slip und Zip-Bomben haben keinen Weg).
import Compression
import Foundation

enum SkillSourceReader {
  struct Raw {
    var skillMd: Data
    var folderName: String
    var skipped: [String]
    var label: String
  }

  static let maxArchiveBytes = 4_000_000
  static let maxSkippedListed = 30

  // MARK: Ordner

  static func readFolder(_ path: String) throws -> Raw {
    let dir = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    guard let st = lstatInfo(dir) else { throw SkillImportError("NOT_FOUND", "Der Ordner wurde nicht gefunden.") }
    if st.isLink { throw SkillImportError("SYMLINK", "Der Ordner ist ein Verweis (Symlink) und wird nicht geöffnet.") }
    guard st.isDir else { throw SkillImportError("NOT_FOLDER", "Das ist kein Ordner.") }
    let direct = dir + "/SKILL.md"
    var skillDir = dir
    if let s = lstatInfo(direct) {
      if s.isLink { throw SkillImportError("SYMLINK", "Die SKILL.md ist ein Verweis (Symlink) und wird nicht gelesen.") }
    } else {
      // Genau ein Unterordner mit SKILL.md.
      let subs = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted().filter { name in
        guard let d = lstatInfo(dir + "/" + name), d.isDir, !d.isLink, let f = lstatInfo(dir + "/" + name + "/SKILL.md") else { return false }
        return f.isFile || f.isLink
      }
      guard let only = subs.first else {
        throw SkillImportError("NO_SKILL", "Im Ordner liegt keine SKILL.md (direkt oder in genau einem Unterordner).")
      }
      guard subs.count == 1 else {
        throw SkillImportError("MANY_SKILLS", "Im Ordner liegen mehrere Skills (\(subs.prefix(5).joined(separator: ", "))). Wähle den Ordner eines einzelnen Skills.")
      }
      skillDir = dir + "/" + only
      if lstatInfo(skillDir + "/SKILL.md")?.isLink == true {
        throw SkillImportError("SYMLINK", "Die SKILL.md ist ein Verweis (Symlink) und wird nicht gelesen.")
      }
    }
    let data = try readRegular(skillDir + "/SKILL.md", max: SkillLimits.maxSkillFileBytes, what: "Die SKILL.md")
    let name = (skillDir as NSString).lastPathComponent
    return Raw(skillMd: data, folderName: name, skipped: listOthers(in: skillDir), label: "Ordner · \(name)")
  }

  /// Namen aller übrigen Dateien (relativ, sortiert); folgt keinem Verweis, höchstens 500 Einträge werden angesehen.
  private static func listOthers(in dir: String) -> [String] {
    var out: [String] = [], seen = 0
    func walk(_ rel: String) {
      let abs = rel.isEmpty ? dir : dir + "/" + rel
      for name in ((try? FileManager.default.contentsOfDirectory(atPath: abs)) ?? []).sorted() {
        seen += 1
        if seen > 500 { return }
        let r = rel.isEmpty ? name : rel + "/" + name
        guard let s = lstatInfo(dir + "/" + r) else { continue }
        if rel.isEmpty && name == "SKILL.md" { continue }
        if name == ".DS_Store" { continue }
        if s.isLink { out.append(r + " (Verweis)") } else if s.isDir { out.append(r + "/"); walk(r) } else { out.append(r) }
      }
    }
    walk("")
    return out
  }

  // MARK: Datei

  static func readFile(_ path: String) throws -> Raw {
    let p = path
    let ext = (p as NSString).pathExtension.lowercased()
    let base = (p as NSString).lastPathComponent
    guard let st = lstatInfo(p) else { throw SkillImportError("NOT_FOUND", "Die Datei wurde nicht gefunden.") }
    if st.isLink { throw SkillImportError("SYMLINK", "Die Datei ist ein Verweis (Symlink) und wird nicht gelesen.") }
    guard st.isFile else { throw SkillImportError("NOT_FILE", "Das ist keine Datei.") }
    if ext == "zip" || ext == "skill" {
      let data = try readRegular(p, max: maxArchiveBytes, what: "Das Archiv")
      return try readArchive(data, archiveName: (base as NSString).deletingPathExtension)
    }
    if base.lowercased() == "skill.md" || ext == "md" {
      let data = try readRegular(p, max: SkillLimits.maxSkillFileBytes, what: "Die SKILL.md")
      let folder = ((p as NSString).deletingLastPathComponent as NSString).lastPathComponent
      let name = base.lowercased() == "skill.md" ? folder : (base as NSString).deletingPathExtension
      return Raw(skillMd: data, folderName: name, skipped: [], label: "Datei · \(base)")
    }
    throw SkillImportError("UNSUPPORTED", "Diesen Dateityp lese ich nicht. Erlaubt sind .zip, .skill (ein ZIP-Archiv) und SKILL.md.")
  }

  // MARK: Archiv

  static func readArchive(_ data: Data, archiveName: String) throws -> Raw {
    let entries = try Zip.entries(data)
    let files = entries.filter { !$0.isDirectory && !isJunk($0.name) }
    let candidates = files.filter { e in
      let parts = e.name.split(separator: "/", omittingEmptySubsequences: false)
      return e.name == "SKILL.md" || (parts.count == 2 && parts[1] == "SKILL.md")
    }
    guard let skill = candidates.first else {
      throw SkillImportError("NO_SKILL", "Im Archiv fehlt die SKILL.md (direkt oder in genau einem Ordner).")
    }
    guard candidates.count == 1 else {
      throw SkillImportError("MANY_SKILLS", "Im Archiv liegen mehrere Skills. Lege nur einen Skill in ein Archiv.")
    }
    guard skill.uncompressedSize <= SkillLimits.maxSkillFileBytes else {
      throw SkillImportError("TOO_LARGE", "Die SKILL.md im Archiv ist größer als 200 KB und wird abgelehnt.")
    }
    let md = try Zip.read(skill, from: data)
    let parts = skill.name.split(separator: "/")
    let folder = parts.count == 2 ? String(parts[0]) : archiveName
    let prefix = parts.count == 2 ? String(parts[0]) + "/" : ""
    let others = files.filter { $0.name != skill.name }.map { String($0.name.dropFirst(prefix.count)) }.sorted()
    return Raw(skillMd: md, folderName: folder, skipped: others, label: "Archiv · \(archiveName)")
  }

  private static func isJunk(_ name: String) -> Bool {
    let last = name.split(separator: "/").last.map(String.init) ?? name
    return name.hasPrefix("__MACOSX/") || last == ".DS_Store" || last.hasPrefix("._")
  }

  // MARK: Dateizugriff

  struct StatInfo { let isLink: Bool; let isDir: Bool; let isFile: Bool; let size: Int }

  static func lstatInfo(_ path: String) -> StatInfo? {
    var st = stat()
    guard lstat(path, &st) == 0 else { return nil }
    let kind = st.st_mode & S_IFMT
    return StatInfo(isLink: kind == S_IFLNK, isDir: kind == S_IFDIR, isFile: kind == S_IFREG, size: Int(st.st_size))
  }

  /// Öffnet ohne Verweise zu folgen, prüft „normale Datei“ und liest höchstens `max` Bytes (eines mehr zeigt Überlänge).
  static func readRegular(_ path: String, max: Int, what: String) throws -> Data {
    let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else {
      throw SkillImportError(errno == ELOOP ? "SYMLINK" : "NOT_FOUND",
                             errno == ELOOP ? "\(what) ist ein Verweis (Symlink) und wird nicht gelesen." : "\(what) konnte nicht geöffnet werden.")
    }
    defer { close(fd) }
    var st = stat()
    guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG else {
      throw SkillImportError("NOT_FILE", "\(what) ist keine normale Datei.")
    }
    guard Int(st.st_size) <= max else {
      throw SkillImportError("TOO_LARGE", "\(what) ist zu groß (mehr als \(max / 1000) KB) und wird abgelehnt.")
    }
    var out = Data()
    var buf = [UInt8](repeating: 0, count: 65_536)
    while out.count <= max {
      let n = read(fd, &buf, buf.count)
      if n < 0 { throw SkillImportError("READ", "\(what) konnte nicht gelesen werden.") }
      if n == 0 { break }
      out.append(buf, count: n)
    }
    guard out.count <= max else { throw SkillImportError("TOO_LARGE", "\(what) ist zu groß und wird abgelehnt.") }
    return out
  }
}

// MARK: - ZIP (nur lesen, nur im Speicher)

enum Zip {
  struct Entry {
    var name: String
    var method: UInt16
    var crc: UInt32
    var compressedSize: Int
    var uncompressedSize: Int
    var localOffset: Int
    var isDirectory: Bool { name.hasSuffix("/") }
  }

  static let maxEntries = 200
  static let maxTotalBytes = 2_000_000
  static let maxEntryBytes = 1_000_000
  static let maxRatio = 100

  private static func bad(_ text: String) -> SkillImportError { SkillImportError("BAD_ARCHIVE", text) }

  private static func u16(_ d: Data, _ o: Int) -> Int { Int(d[d.startIndex + o]) | Int(d[d.startIndex + o + 1]) << 8 }
  private static func u32(_ d: Data, _ o: Int) -> Int { u16(d, o) | u16(d, o + 2) << 16 }

  /// Liest das Inhaltsverzeichnis und prüft jeden Eintrag, bevor irgendein Inhalt gelesen wird.
  static func entries(_ data: Data) throws -> [Entry] {
    guard data.count >= 22 else { throw bad("Die Datei ist kein ZIP-Archiv.") }
    var eocd = -1
    var i = data.count - 22
    while i >= 0 && i >= data.count - 22 - 65_535 {
      if u32(data, i) == 0x06054b50 { eocd = i; break }
      i -= 1
    }
    guard eocd >= 0 else { throw bad("Die Datei ist kein ZIP-Archiv.") }
    let total = u16(data, eocd + 10), cdSize = u32(data, eocd + 12), cdOffset = u32(data, eocd + 16)
    guard u16(data, eocd + 4) == 0, u16(data, eocd + 6) == 0 else { throw bad("Mehrteilige Archive werden nicht gelesen.") }
    guard total != 0xFFFF, cdSize != 0xFFFF_FFFF, cdOffset != 0xFFFF_FFFF else { throw bad("ZIP64-Archive werden nicht gelesen.") }
    guard total <= maxEntries else { throw bad("Das Archiv hat mehr als \(maxEntries) Einträge und wird abgelehnt.") }
    guard cdOffset + cdSize <= data.count else { throw bad("Das Archiv ist beschädigt.") }
    var out: [Entry] = []
    var names = Set<String>()
    var p = cdOffset
    var sumUncompressed = 0, sumCompressed = 0
    for _ in 0..<total {
      guard p + 46 <= cdOffset + cdSize, u32(data, p) == 0x02014b50 else { throw bad("Das Archiv ist beschädigt.") }
      let madeBy = u16(data, p + 4), flags = u16(data, p + 8), method = u16(data, p + 10)
      let crc = u32(data, p + 16), comp = u32(data, p + 20), uncomp = u32(data, p + 24)
      let nameLen = u16(data, p + 28), extraLen = u16(data, p + 30), commentLen = u16(data, p + 32)
      let ext = u32(data, p + 38), local = u32(data, p + 42)
      guard p + 46 + nameLen + extraLen + commentLen <= cdOffset + cdSize else { throw bad("Das Archiv ist beschädigt.") }
      let nameBytes = data.subdata(in: (data.startIndex + p + 46)..<(data.startIndex + p + 46 + nameLen))
      p += 46 + nameLen + extraLen + commentLen
      guard comp != 0xFFFF_FFFF, uncomp != 0xFFFF_FFFF, local != 0xFFFF_FFFF else { throw bad("ZIP64-Archive werden nicht gelesen.") }
      guard nameBytes.allSatisfy({ $0 >= 0x20 && $0 != 0x7F }) else { throw bad("Das Archiv enthält einen unzulässigen Namen (Steuerzeichen) und wird abgelehnt.") }
      guard let name = String(data: nameBytes, encoding: .utf8) else { throw bad("Das Archiv enthält einen unlesbaren Namen und wird abgelehnt.") }
      try checkName(name)
      guard names.insert(name).inserted else { throw bad("Das Archiv enthält denselben Namen mehrfach und wird abgelehnt.") }
      // Verweise (Unix-Modus 0120000 im oberen Teil der externen Attribute) nie.
      if madeBy >> 8 == 3, (ext >> 16) & 0o170000 == 0o120000 {
        throw bad("Das Archiv enthält einen Verweis (Symlink) und wird abgelehnt.")
      }
      guard flags & 1 == 0 else { throw bad("Verschlüsselte Archive werden nicht gelesen.") }
      guard uncomp <= maxEntryBytes else { throw bad("Eine Datei im Archiv ist größer als 1 MB und wird abgelehnt.") }
      let isDir = name.hasSuffix("/")
      if !isDir {
        if uncomp > 0 && (comp == 0 ? method != 0 : uncomp / comp > maxRatio) {
          throw bad("Das Archiv enthält einen verdächtig stark gepackten Eintrag (Zip-Bombe) und wird abgelehnt.")
        }
        sumUncompressed += uncomp; sumCompressed += comp
      }
      out.append(Entry(name: name, method: UInt16(method), crc: UInt32(crc), compressedSize: comp, uncompressedSize: uncomp, localOffset: local))
    }
    guard sumUncompressed <= maxTotalBytes else { throw bad("Das Archiv ist entpackt größer als 2 MB und wird abgelehnt.") }
    if sumCompressed > 0, sumUncompressed / sumCompressed > maxRatio {
      throw bad("Das Archiv ist verdächtig stark gepackt (Zip-Bombe) und wird abgelehnt.")
    }
    return out
  }

  /// Keine absoluten Pfade, kein „..“, kein Rückwärtsschrägstrich, keine leeren Teile.
  static func checkName(_ name: String) throws {
    if name.hasPrefix("/") || name.contains("\\") || name.contains("\0")
        || name.range(of: "^[A-Za-z]:", options: .regularExpression) != nil {
      throw bad("Das Archiv enthält einen unzulässigen Pfad und wird abgelehnt.")
    }
    let parts = name.split(separator: "/", omittingEmptySubsequences: false)
    let core = name.hasSuffix("/") ? Array(parts.dropLast()) : parts
    if core.isEmpty || core.contains("..") || core.contains(".") || core.contains("") {
      throw bad("Das Archiv enthält einen unzulässigen Pfad („..“) und wird abgelehnt.")
    }
  }

  /// Liest genau diesen Eintrag in den Speicher (höchstens die angegebene Größe, CRC geprüft).
  static func read(_ e: Entry, from data: Data) throws -> Data {
    let o = e.localOffset
    guard o + 30 <= data.count, u32(data, o) == 0x04034b50 else { throw bad("Das Archiv ist beschädigt.") }
    let start = o + 30 + u16(data, o + 26) + u16(data, o + 28)
    guard start + e.compressedSize <= data.count else { throw bad("Das Archiv ist beschädigt.") }
    let raw = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + e.compressedSize))
    var out: Data
    switch e.method {
    case 0:
      guard e.compressedSize == e.uncompressedSize else { throw bad("Das Archiv ist beschädigt.") }
      out = raw
    case 8:
      // Der Puffer hat genau die gemeldete Größe plus eins: ein Eintrag, der mehr liefert, ist gelogen.
      let cap = e.uncompressedSize + 1
      var buf = [UInt8](repeating: 0, count: cap)
      let n = raw.withUnsafeBytes { src -> Int in
        guard let sp = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return compression_decode_buffer(&buf, cap, sp, raw.count, nil, COMPRESSION_ZLIB)
      }
      guard n == e.uncompressedSize else { throw bad("Die SKILL.md im Archiv ist beschädigt.") }
      out = Data(buf.prefix(n))
    default:
      throw bad("Das Archiv nutzt ein nicht unterstütztes Packverfahren.")
    }
    guard crc32(out) == e.crc else { throw bad("Die SKILL.md im Archiv ist beschädigt (Prüfsumme).") }
    return out
  }

  private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
    var c = UInt32(i)
    for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
    return c
  }

  static func crc32(_ d: Data) -> UInt32 {
    var c: UInt32 = 0xFFFF_FFFF
    for b in d { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
    return c ^ 0xFFFF_FFFF
  }
}
