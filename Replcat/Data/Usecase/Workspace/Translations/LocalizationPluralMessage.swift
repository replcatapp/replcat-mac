//
//  LocalizationPluralMessage.swift
//  Replcat
//
//  Canonical plural representation for workspace values (#43 task 2).
//

import Foundation

enum LocalizationPluralKind: String, Codable, Equatable, Sendable {
  case cardinal
  case ordinal
}

/// CLDR plural categories Replcat can store in workspace JSON.
enum LocalizationPluralCategory: String, Codable, CaseIterable, Sendable {
  case zero
  case one
  case two
  case few
  case many
  case other
}

enum LocalizationPluralMessageError: LocalizedError, Equatable, Sendable {
  case invalidEnvelope
  case missingOtherCategory
  case emptyArgumentName
  case emptyForm(LocalizationPluralCategory)
  case invalidFormPlaceholder(LocalizationPluralCategory, LocalizationFormatPlaceholderError)

  var errorDescription: String? {
    switch self {
    case .invalidEnvelope:
      return "Plural value must be a JSON object with a \"plural\" field."
    case .missingOtherCategory:
      return "Plural messages must include an \"other\" form."
    case .emptyArgumentName:
      return "Plural argument name cannot be empty."
    case .emptyForm(let category):
      return "Plural form \"\(category.rawValue)\" cannot be empty."
    case .invalidFormPlaceholder(let category, let reason):
      let detail = reason.errorDescription ?? "Invalid placeholder."
      return "Plural form \"\(category.rawValue)\": \(detail)"
    }
  }
}

struct LocalizationPluralMessage: Equatable, Sendable {
  let argument: String
  let kind: LocalizationPluralKind
  let forms: [LocalizationPluralCategory: String]

  static let envelopeKey = "plural"

  /// Validates printf placeholders in each form using canonical rules.
  func validate() -> Result<Void, LocalizationPluralMessageError> {
    if argument.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return .failure(.emptyArgumentName)
    }
    guard forms[.other] != nil else {
      return .failure(.missingOtherCategory)
    }
    for category in LocalizationPluralCategory.allCases {
      guard let text = forms[category] else { continue }
      if text.isEmpty {
        return .failure(.emptyForm(category))
      }
      switch LocalizationFormatPlaceholder.canonicalize(text) {
      case .success:
        continue
      case .failure(let error):
        return .failure(.invalidFormPlaceholder(category, error))
      }
    }
    return .success(())
  }

  func encodeToStorageJSON() throws -> String {
    let payload = StoragePayload(
      plural: StoragePlural(
        argument: argument,
        kind: kind,
        forms: Dictionary(uniqueKeysWithValues: forms.map { ($0.key.rawValue, $0.value) })
      )
    )
    let data = try JSONEncoder().encode(payload)
    guard let string = String(data: data, encoding: .utf8) else {
      throw LocalizationPluralMessageError.invalidEnvelope
    }
    return string
  }
}

extension LocalizationPluralMessage {
  enum StoredValue: Equatable, Sendable {
    case plain(String)
    case plural(LocalizationPluralMessage)

    var plainTextIfSingle: String? {
      switch self {
      case .plain(let text): return text
      case .plural: return nil
      }
    }
  }

  static func parseStoredValue(_ value: String) -> Result<StoredValue, LocalizationPluralMessageError> {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8) else {
      return .success(.plain(value))
    }

    let decoded: StoragePayload
    do {
      decoded = try JSONDecoder().decode(StoragePayload.self, from: data)
    } catch {
      return .failure(.invalidEnvelope)
    }

    guard let plural = decoded.plural else {
      return .success(.plain(value))
    }

    var forms: [LocalizationPluralCategory: String] = [:]
    for (raw, text) in plural.forms {
      guard let category = LocalizationPluralCategory(rawValue: raw) else { continue }
      forms[category] = text
    }

    let message = LocalizationPluralMessage(
      argument: plural.argument,
      kind: plural.kind,
      forms: forms
    )
    switch message.validate() {
    case .success:
      return .success(.plural(message))
    case .failure(let error):
      return .failure(error)
    }
  }
}

// MARK: - Codable storage shape

private struct StoragePayload: Codable {
  let plural: StoragePlural?
}

private struct StoragePlural: Codable {
  let argument: String
  let kind: LocalizationPluralKind
  let forms: [String: String]
}