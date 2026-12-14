// Zentrale Prüfung der Modell-Argumente gegen das `ToolDef`-Schema (Pflichtfelder, Typen,
// Aufzählungen, unbekannte Schlüssel). Die Meldung geht an das Modell und nennt Feld und erwartete Form,
// damit der nächste Versuch gelingt. Kennt nur, was unsere eigenen Schemata benutzen.
import Foundation

enum SchemaCheck {
  /// nil = Argumente passen; sonst ein deutscher Satz mit allen Funden und der erwarteten Form.
  static func validate(_ value: JSONValue, schema: JSONValue) -> String? {
    var problems: [String] = []
    check(value, schema, path: "", into: &problems)
    guard !problems.isEmpty else { return nil }
    let expected = shape(schema)
    return problems.joined(separator: "; ") + (expected.isEmpty ? "" : ". Erwartet: \(expected)")
  }

  /// Kurzform der erwarteten Argumente, z. B. `{title: Text (Pflicht), due: Text}`.
  static func shape(_ schema: JSONValue) -> String {
    guard let props = schema["properties"]?.objectValue, !props.isEmpty else { return "" }
    let required = Set((schema["required"]?.arrayValue ?? []).compactMap(\.stringValue))
    let fields = props.keys.sorted().map { key in
      "\(key): \(describe(props[key]))" + (required.contains(key) ? " (Pflicht)" : "")
    }
    return "{" + fields.joined(separator: ", ") + "}"
  }

  private static func describe(_ schema: JSONValue?) -> String {
    if let options = schema?["enum"]?.arrayValue?.compactMap(\.stringValue), !options.isEmpty {
      return "einer von " + options.joined(separator: "/")
    }
    switch schema?["type"]?.stringValue {
    case "string": return "Text"
    case "integer": return "ganze Zahl"
    case "number": return "Zahl"
    case "boolean": return "true/false"
    case "array": return "Liste"
    case "object": return "Objekt"
    default: return "beliebig"
    }
  }

  private static func kind(_ v: JSONValue) -> String {
    switch v {
    case .string: return "Text"
    case .number: return "Zahl"
    case .bool: return "true/false"
    case .array: return "Liste"
    case .object: return "Objekt"
    case .null: return "leer"
    }
  }

  private static func name(_ path: String) -> String { path.isEmpty ? "Argumente" : "\"\(path)\"" }

  private static func check(_ value: JSONValue, _ schema: JSONValue, path: String, into problems: inout [String]) {
    if let options = schema["enum"]?.arrayValue, !options.isEmpty, !options.contains(value) {
      let list = options.compactMap(\.stringValue).joined(separator: ", ")
      problems.append("\(name(path)) muss einer von diesen Werten sein: \(list)")
      return
    }
    switch schema["type"]?.stringValue {
    case "object":
      guard case .object(let o) = value else {
        problems.append("\(name(path)) muss ein Objekt sein (war: \(kind(value)))")
        return
      }
      let props = schema["properties"]?.objectValue ?? [:]
      for key in (schema["required"]?.arrayValue ?? []).compactMap(\.stringValue) where o[key] == nil || o[key] == .null {
        problems.append("Pflichtfeld \"\(path.isEmpty ? key : path + "." + key)\" fehlt (erwartet: \(describe(props[key])))")
      }
      // Ohne Felder im Schema (z. B. Werkzeug ohne Argumente) zählt Zusätzliches nicht als Fehler.
      if schema["additionalProperties"] == .bool(false), !props.isEmpty {
        for key in o.keys.sorted() where props[key] == nil {
          let guess = props.keys.sorted().first { $0.hasPrefix(key) || key.hasPrefix($0) }
          let hint = guess.map { " – meintest du \"\($0)\"?" } ?? ""
          problems.append("Unbekanntes Feld \"\(path.isEmpty ? key : path + "." + key)\"\(hint) Erlaubt: "
                          + props.keys.sorted().joined(separator: ", "))
        }
      }
      for (key, sub) in props {
        if let v = o[key], v != .null { check(v, sub, path: path.isEmpty ? key : path + "." + key, into: &problems) }
      }
    case "string":
      if case .string = value { return }
      problems.append("\(name(path)) muss Text sein (war: \(kind(value)))")
    case "integer":
      if case .number(let n) = value, n.isFinite, n.rounded() == n { return }
      problems.append("\(name(path)) muss eine ganze Zahl sein (war: \(kind(value)))")
    case "number":
      if case .number = value { return }
      problems.append("\(name(path)) muss eine Zahl sein (war: \(kind(value)))")
    case "boolean":
      if case .bool = value { return }
      problems.append("\(name(path)) muss true oder false sein (war: \(kind(value)))")
    case "array":
      guard case .array(let items) = value else {
        problems.append("\(name(path)) muss eine Liste sein (war: \(kind(value)))")
        return
      }
      if let itemSchema = schema["items"] {
        for (i, item) in items.enumerated() { check(item, itemSchema, path: "\(path)[\(i)]", into: &problems) }
      }
    default:
      return
    }
  }
}
