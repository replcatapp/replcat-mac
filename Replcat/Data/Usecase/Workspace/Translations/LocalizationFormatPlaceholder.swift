//
//  LocalizationFormatPlaceholder.swift
//  Replcat
//

import Foundation

/// Where a string was authored, used when recognizing legacy platform syntax.
enum LocalizationFormatPlaceholderSourceHint: Equatable, Sendable {
  case unknown
  case replcatCanonical
  case appleStrings
  case androidXML
}

enum LocalizationFormatArgumentKind: Equatable, Sendable {
  case string
  case integer
  case double
}

struct LocalizationFormatSpecifier: Equatable, Sendable {
  let position: Int?
  let kind: LocalizationFormatArgumentKind
}

enum LocalizationFormatSegment: Equatable, Sendable {
  case literal(String)
  case percentLiteral
  case specifier(LocalizationFormatSpecifier)
}

enum LocalizationFormatPlaceholderError: LocalizedError, Equatable, Sendable {
  case incompleteSpecifier
  case unsupportedSpecifier(String)

  var errorDescription: String? {
    switch self {
    case .incompleteSpecifier:
      return "The translation value ends with an incomplete format placeholder."
    case .unsupportedSpecifier(let token):
      return "Unsupported format placeholder \(token)."
    }
  }
}

/// Canonical in-workspace form for `printf`-style placeholders (issue #42).
///
/// **Stored / canonical letters**
/// - String arguments: `s` (positional `%1$s`, or non-positional `%s`)
/// - Integers: `d` (`%1$d`, `%d`; legacy `%i` normalizes to `d`)
/// - Doubles: `f`
/// - Literal percent: `%%`
///
/// Apple object specifiers (`%@`, `%1$@`) canonicalize to the string forms above.
/// Curly templates (`{name}`, `{{x}}`), HTML, and other non-`printf` syntax are
/// left untouched. A lone `%` that does not start a recognized specifier stays a
/// literal percent so strings like marketing copy are not rewritten.
enum LocalizationFormatPlaceholder {

  static func canonicalize(
    _ value: String,
    assuming hint: LocalizationFormatPlaceholderSourceHint = .unknown
  ) -> Result<String, LocalizationFormatPlaceholderError> {
    _ = hint
    switch parse(value) {
    case .success(let segments):
      return .success(serialize(segments, for: .json))
    case .failure(let error):
      return .failure(error)
    }
  }

  /// Normalizes recognized specifiers, then emits the target platform's letters.
  static func render(
    _ value: String,
    for format: TranslationExportFormat
  ) -> Result<String, LocalizationFormatPlaceholderError> {
    switch parse(value) {
    case .success(let segments):
      return .success(serialize(segments, for: format))
    case .failure(let error):
      return .failure(error)
    }
  }

  static func parse(_ value: String) -> Result<[LocalizationFormatSegment], LocalizationFormatPlaceholderError> {
    guard !value.isEmpty else { return .success([]) }

    var segments: [LocalizationFormatSegment] = []
    var literalStart = value.startIndex
    var index = value.startIndex

    while index < value.endIndex {
      guard value[index] == "%" else {
        index = value.index(after: index)
        continue
      }

      if literalStart < index {
        segments.append(.literal(String(value[literalStart..<index])))
      }

      let afterPercent = value.index(after: index)
      guard afterPercent < value.endIndex else {
        return .failure(.incompleteSpecifier)
      }

      if value[afterPercent] == "%" {
        segments.append(.percentLiteral)
        index = value.index(after: afterPercent)
        literalStart = index
        continue
      }

      if let (position, dollarIndex) = readPosition(in: value, from: afterPercent) {
        let typeIndex = value.index(after: dollarIndex)
        guard typeIndex < value.endIndex else {
          return .failure(.incompleteSpecifier)
        }
        let typeChar = value[typeIndex]
        guard let kind = argumentKind(for: typeChar) else {
          return .failure(.unsupportedSpecifier("%\(position)$\(typeChar)"))
        }
        segments.append(.specifier(LocalizationFormatSpecifier(position: position, kind: kind)))
        index = value.index(after: typeIndex)
        literalStart = index
        continue
      }

      let typeChar = value[afterPercent]
      guard let kind = argumentKind(for: typeChar) else {
        segments.append(.literal("%"))
        index = afterPercent
        literalStart = index
        continue
      }
      segments.append(.specifier(LocalizationFormatSpecifier(position: nil, kind: kind)))
      index = value.index(after: afterPercent)
      literalStart = index
    }

    if literalStart < value.endIndex {
      segments.append(.literal(String(value[literalStart..<value.endIndex])))
    }
    return .success(segments)
  }

  // MARK: - Private

  private static func serialize(
    _ segments: [LocalizationFormatSegment],
    for format: TranslationExportFormat
  ) -> String {
    let useAppleObjectSpecifier = format == .strings
    return segments.map { segment in
      switch segment {
      case .literal(let text):
        return text
      case .percentLiteral:
        return "%%"
      case .specifier(let spec):
        let letter: Character
        switch spec.kind {
        case .string:
          letter = useAppleObjectSpecifier ? "@" : "s"
        case .integer:
          letter = "d"
        case .double:
          letter = "f"
        }
        if let position = spec.position {
          return "%\(position)$\(letter)"
        }
        return "%\(letter)"
      }
    }.joined()
  }

  private static func argumentKind(for letter: Character) -> LocalizationFormatArgumentKind? {
    switch letter {
    case "@", "s":
      return .string
    case "d", "i":
      return .integer
    case "f":
      return .double
    default:
      return nil
    }
  }

  private static func readPosition(
    in value: String,
    from start: String.Index
  ) -> (position: Int, dollarIndex: String.Index)? {
    guard start < value.endIndex, value[start].isNumber else { return nil }
    var end = start
    while end < value.endIndex, value[end].isNumber {
      end = value.index(after: end)
    }
    guard end < value.endIndex, value[end] == "$" else { return nil }
    guard let position = Int(value[start..<end]), position > 0 else { return nil }
    return (position, end)
  }
}