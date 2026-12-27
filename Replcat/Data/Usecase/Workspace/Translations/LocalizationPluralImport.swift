//
//  LocalizationPluralImport.swift
//  Replcat
//
//  Converts platform plural resources to canonical workspace JSON (#43 import).
//

import Foundation

enum LocalizationPluralImportError: LocalizedError, Equatable {
  case invalidICU(String)
  case unsupportedExactSelector(String)
  case missingPluralForms

  var errorDescription: String? {
    switch self {
    case .invalidICU(let detail):
      return "Couldn't read ICU plural: \(detail)"
    case .unsupportedExactSelector(let token):
      return "Unsupported ICU exact selector \(token); use CLDR categories (zero, one, other, …)."
    case .missingPluralForms:
      return "No plural forms found."
    }
  }
}

enum LocalizationPluralImport {

  static func storageJSON(
    fromICU text: String,
    placeholderType: String? = nil
  ) throws -> String {
    let message = try parseICUPlural(text, placeholderType: placeholderType).get()
    return try message.encodeToStorageJSON()
  }

  static func storageJSON(
    fromAndroidPlurals name: String,
    items: [(quantity: String, value: String)]
  ) throws -> String {
    _ = name
    var forms: [LocalizationPluralCategory: String] = [:]
    for item in items {
      guard let category = LocalizationPluralCategory(rawValue: item.quantity) else { continue }
      forms[category] = item.value
    }
    guard forms[.other] != nil else {
      throw LocalizationPluralImportError.missingPluralForms
    }
    let message = LocalizationPluralMessage(
      argument: "count",
      kind: .cardinal,
      forms: forms
    )
    switch message.validate() {
    case .success:
      return try message.encodeToStorageJSON()
    case .failure(let error):
      throw error
    }
  }

  static func storageJSON(fromStringsDictEntry value: [String: Any]) throws -> String {
    guard let argument = pluralArgument(in: value) else {
      throw LocalizationPluralImportError.invalidICU("Not a plural stringsdict entry.")
    }
    let pluralDict = value[argument] as? [String: Any]
    let valueType = pluralDict?["NSStringFormatValueTypeKey"] as? String
    let isString = valueType == "@"
    var forms: [LocalizationPluralCategory: String] = [:]
    for category in LocalizationPluralCategory.allCases {
      guard let raw = pluralDict?[category.rawValue] as? String else { continue }
      forms[category] = canonicalizePlatformForm(
        raw,
        argument: argument,
        isString: isString,
        hint: .appleStrings
      )
    }
    guard forms[.other] != nil else {
      throw LocalizationPluralImportError.missingPluralForms
    }
    let message = LocalizationPluralMessage(
      argument: argument,
      kind: .cardinal,
      forms: forms
    )
    switch message.validate() {
    case .success:
      return try message.encodeToStorageJSON()
    case .failure(let error):
      throw error
    }
  }

  static func isICUPluralMessage(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("{"), trimmed.contains(", plural,") || trimmed.contains(", selectordinal,") else {
      return false
    }
    return true
  }

  // MARK: - ICU

  static func parseICUPlural(
    _ text: String,
    placeholderType: String? = nil
  ) -> Result<LocalizationPluralMessage, LocalizationPluralImportError> {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("{"), trimmed.hasSuffix("}") else {
      return .failure(.invalidICU("Expected braces."))
    }
    let inner = String(trimmed.dropFirst().dropLast())
    guard let comma1 = inner.firstIndex(of: ",") else {
      return .failure(.invalidICU("Missing argument."))
    }
    let argument = String(inner[..<comma1]).trimmingCharacters(in: .whitespaces)
    let tail = String(inner[inner.index(after: comma1)...]).trimmingCharacters(in: .whitespaces)
    let kind: LocalizationPluralKind
    let body: String
    if let selectorRange = tail.range(of: "selectordinal,") {
      kind = .ordinal
      body = String(tail[selectorRange.upperBound...]).trimmingCharacters(in: .whitespaces)
    } else if let selectorRange = tail.range(of: "plural,") {
      kind = .cardinal
      body = String(tail[selectorRange.upperBound...]).trimmingCharacters(in: .whitespaces)
    } else {
      return .failure(.invalidICU("Missing plural selector."))
    }
    let isString = placeholderType?.lowercased() == "string"

    var forms: [LocalizationPluralCategory: String] = [:]
    var index = body.startIndex
    while index < body.endIndex {
      while index < body.endIndex, body[index].isWhitespace {
        index = body.index(after: index)
      }
      guard index < body.endIndex else { break }

      let catStart = index
      while index < body.endIndex, body[index] != "{" {
        index = body.index(after: index)
      }
      guard index < body.endIndex else { break }
      let categoryToken = String(body[catStart..<index]).trimmingCharacters(in: .whitespaces)
      guard let category = mapICUCategoryToken(categoryToken) else {
        return .failure(.unsupportedExactSelector(categoryToken))
      }
      index = body.index(after: index)
      guard let (segment, next) = readBraceSegment(from: index, in: body) else {
        return .failure(.invalidICU("Unclosed category \(categoryToken)."))
      }
      index = next
      forms[category] = icuFormToCanonical(segment, argument: argument, isString: isString)
    }

    guard forms[.other] != nil else {
      return .failure(.missingPluralForms)
    }
    let message = LocalizationPluralMessage(argument: argument, kind: kind, forms: forms)
    switch message.validate() {
    case .success:
      return .success(message)
    case .failure:
      return .failure(.invalidICU("Invalid placeholders in plural forms."))
    }
  }

  // MARK: - Private

  private static func mapICUCategoryToken(_ token: String) -> LocalizationPluralCategory? {
    if token.hasPrefix("=") {
      switch token {
      case "=0": return .zero
      case "=1": return .one
      default: return nil
      }
    }
    return LocalizationPluralCategory(rawValue: token)
  }

  private static func readBraceSegment(
    from start: String.Index,
    in text: String
  ) -> (content: String, nextIndex: String.Index)? {
    var depth = 1
    var index = start
    let contentStart = start
    while index < text.endIndex {
      let char = text[index]
      if char == "{" {
        depth += 1
      } else if char == "}" {
        depth -= 1
        if depth == 0 {
          let content = String(text[contentStart..<index])
          return (content, text.index(after: index))
        }
      }
      index = text.index(after: index)
    }
    return nil
  }

  private static func icuFormToCanonical(
    _ body: String,
    argument: String,
    isString: Bool
  ) -> String {
    var result = ""
    var index = body.startIndex
    while index < body.endIndex {
      if body[index] == "'" {
        index = body.index(after: index)
        while index < body.endIndex {
          if body[index] == "'" {
            let next = body.index(after: index)
            if next < body.endIndex, body[next] == "'" {
              result.append("'")
              index = body.index(after: next)
              continue
            }
            index = next
            break
          }
          result.append(body[index])
          index = body.index(after: index)
        }
        continue
      }
      if body[index] == "{", body.index(after: index) < body.endIndex, body[body.index(after: index)] == "}" {
        result.append(isString ? "%1$s" : "%1$d")
        index = body.index(after: body.index(after: index))
        continue
      }
      if body[index] == "{" {
        let argStart = body.index(after: index)
        if let close = body[argStart...].firstIndex(of: "}") {
          let name = String(body[argStart..<close])
          if name == argument {
            result.append(isString ? "%1$s" : "%1$d")
          } else {
            result.append("{\(name)}")
          }
          index = body.index(after: close)
          continue
        }
      }
      result.append(body[index])
      index = body.index(after: index)
    }
    return result
  }

  private static func pluralArgument(in entry: [String: Any]) -> String? {
    for (key, value) in entry {
      guard let dict = value as? [String: Any] else { continue }
      if dict["NSStringFormatSpecTypeKey"] as? String == "NSStringFormatSpecTypePlural" {
        return key
      }
    }
    return nil
  }

  private static func canonicalizePlatformForm(
    _ raw: String,
    argument: String,
    isString: Bool,
    hint: LocalizationFormatPlaceholderSourceHint
  ) -> String {
    var normalized = raw
    if normalized.contains("%#@\(argument)@") {
      normalized = normalized.replacingOccurrences(of: "%#@\(argument)@", with: isString ? "%1$s" : "%1$d")
    } else if normalized.contains("%d") && !isString {
      normalized = normalized.replacingOccurrences(of: "%d", with: "%1$d")
    } else if normalized.contains("%@") && isString {
      normalized = normalized.replacingOccurrences(of: "%@", with: "%1$s")
    }
    switch LocalizationFormatPlaceholder.canonicalize(normalized, assuming: hint) {
    case .success(let value):
      return value
    case .failure:
      return normalized
    }
  }
}