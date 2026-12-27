//
//  TranslationPluralDraft.swift
//  Replcat
//

import Foundation

/// Editable plural forms for one language (persists as canonical JSON).
struct TranslationPluralDraft: Equatable {
  var argument: String = "count"
  var kind: LocalizationPluralKind = .cardinal
  var one: String = ""
  var other: String = ""
  var zero: String = ""
  var two: String = ""
  var few: String = ""
  var many: String = ""

  static func fromStoredValue(_ value: String) -> TranslationPluralDraft? {
    guard case .success(.plural(let message)) = LocalizationPluralMessage.parseStoredValue(value) else {
      return nil
    }
    return TranslationPluralDraft(message: message)
  }

  init() {}

  init(message: LocalizationPluralMessage) {
    argument = message.argument
    kind = message.kind
    one = message.forms[.one] ?? ""
    other = message.forms[.other] ?? ""
    zero = message.forms[.zero] ?? ""
    two = message.forms[.two] ?? ""
    few = message.forms[.few] ?? ""
    many = message.forms[.many] ?? ""
  }

  init(plainText seed: String) {
    other = seed
  }

  func encodeToStoredValue() throws -> String {
    var forms: [LocalizationPluralCategory: String] = [:]
    if !one.isEmpty { forms[.one] = one }
    if !other.isEmpty { forms[.other] = other }
    if !zero.isEmpty { forms[.zero] = zero }
    if !two.isEmpty { forms[.two] = two }
    if !few.isEmpty { forms[.few] = few }
    if !many.isEmpty { forms[.many] = many }
    let message = LocalizationPluralMessage(
      argument: argument.trimmingCharacters(in: .whitespacesAndNewlines),
      kind: kind,
      forms: forms
    )
    switch message.validate() {
    case .success:
      return try message.encodeToStorageJSON()
    case .failure(let error):
      throw error
    }
  }

  var validationError: String? {
    do {
      _ = try encodeToStoredValue()
      return nil
    } catch {
      return (error as? LocalizedError)?.errorDescription ?? "Invalid plural message."
    }
  }
}