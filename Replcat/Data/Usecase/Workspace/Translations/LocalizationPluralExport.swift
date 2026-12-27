//
//  LocalizationPluralExport.swift
//  Replcat
//
//  Platform renderers for canonical plural messages (#43 task 4).
//

import Foundation

enum LocalizationPluralExport {

  /// ICU plural/selectordinal string for Flutter ARB (no surrounding quotes).
  static func icuMessage(_ message: LocalizationPluralMessage) -> String {
    let selector = message.kind == .ordinal ? "selectordinal" : "plural"
    let arg = message.argument
    let parts = orderedCategories(in: message)
      .compactMap { category -> String? in
        guard let form = message.forms[category] else { return nil }
        let body = icuLiteral(form, argumentName: arg)
        return "\(category.rawValue){\(body)}"
      }
    return "{\(arg), \(selector), \(parts.joined(separator: " "))}"
  }

  static func arbMetadata(_ message: LocalizationPluralMessage) -> [String: Any] {
    [
      "placeholders": [
        message.argument: [
          "type": placeholderType(for: message)
        ]
      ]
    ]
  }

  static func androidQuantityItems(
    _ message: LocalizationPluralMessage,
    format: TranslationExportFormat,
    keyPath: [String]
  ) throws -> [(quantity: String, value: String)] {
    try orderedCategories(in: message).compactMap { category in
      guard let form = message.forms[category] else { return nil }
      let rendered = try renderForm(form, format: format, keyPath: keyPath)
      return (category.rawValue, rendered)
    }
  }

  static func appleStringsDictEntry(
    key: String,
    message: LocalizationPluralMessage,
    keyPath: [String]
  ) throws -> [String: Any] {
    let valueType = placeholderType(for: message)
    let varRule = valueType == "String" ? "@%#@\(message.argument)@" : "%#@\(message.argument)@"
    var pluralDict: [String: Any] = [
      "NSStringFormatSpecTypeKey": "NSStringFormatSpecTypePlural",
      "NSStringFormatValueTypeKey": valueType == "String" ? "@" : "d"
    ]
    for category in orderedCategories(in: message) {
      guard let form = message.forms[category] else { continue }
      let rendered = try renderForm(form, format: .strings, keyPath: keyPath)
      pluralDict[category.rawValue] = rendered
    }
    return [
      "NSStringLocalizedFormatKey": varRule,
      message.argument: pluralDict
    ]
  }

  // MARK: - Private

  private static func orderedCategories(in message: LocalizationPluralMessage) -> [LocalizationPluralCategory] {
    LocalizationPluralCategory.allCases.filter { message.forms[$0] != nil }
  }

  private static func placeholderType(for message: LocalizationPluralMessage) -> String {
    for category in LocalizationPluralCategory.allCases {
      guard let form = message.forms[category] else { continue }
      if form.contains("%1$s") || form.contains("%s") { return "String" }
    }
    return "int"
  }

  private static func renderForm(
    _ form: String,
    format: TranslationExportFormat,
    keyPath: [String]
  ) throws -> String {
    switch LocalizationFormatPlaceholder.render(form, for: format) {
    case .success(let rendered):
      return rendered
    case .failure(let error):
      throw AppTranslationExportError.invalidPlaceholder(
        keyPath: AppTranslationPathing.displayPath(keyPath),
        reason: error
      )
    }
  }

  /// Maps canonical printf fragments to ICU `{arg}` for plural bodies.
  private static func icuLiteral(_ form: String, argumentName: String) -> String {
    switch LocalizationFormatPlaceholder.parse(form) {
    case .failure:
      return form
    case .success(let segments):
      return segments.map { segment -> String in
        switch segment {
        case .literal(let text):
          return quoteICULiteral(text)
        case .percentLiteral:
          return "%"
        case .specifier:
          return "{\(argumentName)}"
        }
      }.joined()
    }
  }

  /// Escape `{` and `}` and single quotes per ICU quoting rules (simplified).
  private static func quoteICULiteral(_ text: String) -> String {
    guard text.contains(where: { "{}'".contains($0) }) else { return text }
    return "'" + text.replacingOccurrences(of: "'", with: "''") + "'"
  }
}