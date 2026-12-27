//
//  ExportAppTranslationsUsecase.swift
//  Replcat
//
//  Created by Fayaz Mohammad on 20/10/26.
//

import Foundation

/// The file format an app's translations can be exported to. Which ones
/// make sense depends on the app's platform - see `available(for:)`.
enum TranslationExportFormat: String, CaseIterable, Identifiable {
  /// Android `strings.xml`.
  case xml
  /// A generic nested object - also the native shape React/i18next-style
  /// projects expect.
  case json
  /// Apple's classic `.strings` table (`"key" = "value";`).
  case strings
  /// Apple plural rules (`Localizable.stringsdict`).
  case stringsdict
  /// Flutter ARB (`app_en.arb`) for `gen-l10n`.
  case arb

  var id: String { rawValue }

  var label: String {
    switch self {
      case .xml: return "XML"
      case .json: return "JSON"
      case .strings: return ".strings"
      case .stringsdict: return ".stringsdict"
      case .arb: return "ARB"
    }
  }

  var exportPreviewKeyLabel: String {
    switch self {
    case .xml: return "XML name"
    case .strings: return ".strings key"
    case .stringsdict: return ".stringsdict key"
    case .json: return "JSON path"
    case .arb: return "ARB key"
    }
  }

  /// Flattened `group_key` resource names (Android XML, Flutter ARB).
  var usesFlatResourceNames: Bool {
    switch self {
    case .xml, .arb: return true
    case .json, .strings, .stringsdict: return false
    }
  }

  /// The formats worth offering for a given platform, most natural first
  /// (that first one is also what the export screen pre-selects).
  static func available(for platformId: String) -> [TranslationExportFormat] {
    switch platformId {
      case SupportedPlatforms.ANDROID.id:
        return [.xml, .json]
      case SupportedPlatforms.IOS.id:
        return [.strings, .stringsdict, .json]
      case SupportedPlatforms.REACT.id:
        return [.json]
      case SupportedPlatforms.FLUTTER.id:
        return [.arb]
      default:
        return [.json]
    }
  }

  /// The default language's file carries no language suffix; every other
  /// language gets one, so exporting several languages for the same app
  /// doesn't overwrite a single shared filename. React/i18next projects
  /// key their locale files by the language code itself (`en.json`,
  /// `ar.json`) rather than this app's own `strings`/`translations` base
  /// name, so JSON exports for a React app follow that convention instead.
  func suggestedFileName(platformId: String, lang: String, isDefaultLang: Bool) -> String {
    if self == .json && platformId == SupportedPlatforms.REACT.id {
      return "\(lang).json"
    }
    if self == .arb && platformId == SupportedPlatforms.FLUTTER.id {
      return "app_\(lang).arb"
    }
    let base: String
    switch self {
      case .xml: base = "strings"
      case .strings, .stringsdict: base = "Localizable"
      case .json: base = "translations"
      case .arb: base = "app"
    }
    let suffix = isDefaultLang ? "" : "-\(lang)"
    if self == .stringsdict {
      return "\(base)\(suffix).stringsdict"
    }
    return "\(base)\(suffix).\(rawValue)"
  }
}

/// One row in the per-app export preview (same keys/values as the file would contain).
struct AppTranslationExportPreviewRow: Identifiable, Equatable {
  let workspacePath: String
  let exportedKey: String
  let exportedValue: String

  var id: String { exportedKey }
}

enum AppTranslationExportError: LocalizedError, Equatable {
  case conflictingPath(String)
  case invalidJSON
  case invalidPlaceholder(keyPath: String, reason: LocalizationFormatPlaceholderError)
  case unsupportedPluralMessage(keyPath: String)
  case invalidPluralMessage(keyPath: String, reason: LocalizationPluralMessageError)
  case plainKeyNotInStringsDict(keyPath: String)
  case noPluralEntriesForStringsDict

  var errorDescription: String? {
    switch self {
    case .conflictingPath(let path):
      return "Translation export contains conflicting keys at \(path). Rename one key or group before exporting."
    case .invalidJSON:
      return "Couldn't build JSON for this export."
    case .invalidPlaceholder(let keyPath, let reason):
      return "Translation at \(keyPath): \(reason.errorDescription ?? "Invalid format placeholder.")"
    case .unsupportedPluralMessage(let keyPath):
      return "Translation at \(keyPath) is a plural message and can't be exported in this format. Use ARB (Flutter), XML (Android), or .stringsdict (iOS)."
    case .invalidPluralMessage(let keyPath, let reason):
      return "Translation at \(keyPath): \(reason.errorDescription ?? "Invalid plural message.")"
    case .plainKeyNotInStringsDict(let keyPath):
      return "Translation at \(keyPath) is a plain string and isn't included in .stringsdict. Use .strings for this key."
    case .noPluralEntriesForStringsDict:
      return "No plural translations to export. Add plural messages or export .strings for plain keys."
    }
  }
}

/// Renders every key an app isn't excluded from - across every group in its
/// workspace, not just one - as a single-language export file. A key's
/// place in the group tree becomes part of its exported identity: a key
/// sitting directly at the workspace root exports under its own name, one
/// nested a group or more deep carries its ancestor group names with it
/// (flattened with underscores for XML, as real nested objects for JSON).
///
/// Escaping and placeholder rules are documented in `docs/EXPORT_FORMATS.md`.
class ExportAppTranslationsUsecase {
  private let repo: WSTranslationRepo

  init(repo: WSTranslationRepo) {
    self.repo = repo
  }

  func export(
    workspaceId: UUID,
    appId: UUID,
    lang: String,
    format: TranslationExportFormat
  ) async throws -> String {
    let entries = try await loadEntries(
      workspaceId: workspaceId,
      appId: appId,
      lang: lang,
      format: format
    )

    switch format {
      case .xml:
        return try Self.renderXML(entries: entries)
      case .json:
        return try Self.renderJSON(entries: entries)
      case .strings:
        return try Self.renderAppleStrings(entries: entries)
      case .stringsdict:
        return try Self.renderAppleStringsDict(entries: entries)
      case .arb:
        return try Self.renderARB(entries: entries, locale: lang)
    }
  }

  private enum ResolvedExportValue {
    case plain(String)
    case plural(LocalizationPluralMessage)
  }

  /// Live preview for one key while editing (unsaved text in `storedValue`).
  static func previewEntry(
    path: [String],
    storedValue: String,
    format: TranslationExportFormat
  ) throws -> AppTranslationExportPreviewRow {
    let exportedKey = exportedKey(for: path, format: format)
    let exportedValue = try exportedValue(storedValue, format: format, keyPath: path)
    return AppTranslationExportPreviewRow(
      workspacePath: AppTranslationPathing.displayPath(path),
      exportedKey: exportedKey,
      exportedValue: exportedValue
    )
  }

  func preview(
    workspaceId: UUID,
    appId: UUID,
    lang: String,
    format: TranslationExportFormat
  ) async throws -> [AppTranslationExportPreviewRow] {
    let entries = try await loadEntries(
      workspaceId: workspaceId,
      appId: appId,
      lang: lang,
      format: format
    )
    return try entries.map { entry in
      let exportedKey = Self.exportedKey(for: entry.path, format: format)
      let exportedValue = try Self.exportedValue(
        entry.value,
        format: format,
        keyPath: entry.path
      )
      return AppTranslationExportPreviewRow(
        workspacePath: AppTranslationPathing.displayPath(entry.path),
        exportedKey: exportedKey,
        exportedValue: exportedValue
      )
    }
  }

  private func loadEntries(
    workspaceId: UUID,
    appId: UUID,
    lang: String,
    format: TranslationExportFormat
  ) async throws -> [(path: [String], value: String)] {
    async let keysTask = repo.fetchKeysByWorkspaceId(workspaceId: workspaceId)
    async let groupsTask = repo.fetchAllGroups(workspaceId: workspaceId)
    let (allKeys, allGroups) = try await (keysTask, groupsTask)

    let groupsById = Dictionary(uniqueKeysWithValues: allGroups.map { ($0.id, $0) })
    let includedKeys = allKeys.filter { !$0.excludedApps.contains(appId) }

    let values = try await repo.fetchValues(forKeyIds: includedKeys.map { $0.id })
      .filter { $0.lang == lang }

    // Resolve the effective value per key for this app: its own override
    // if it has one, otherwise the shared default (appId == nil). Starting
    // from the defaults and then overlaying overrides on top guarantees
    // the override wins regardless of array order.
    var valueByKeyId = Dictionary(
      values.filter { $0.appId == nil }.map { ($0.keyId, $0.value) },
      uniquingKeysWith: { _, latest in latest }
    )
    for override in values where override.appId == appId {
      valueByKeyId[override.keyId] = override.value
    }

    // Keys with no translation for this language are left out rather than
    // shipped as empty strings.
    let entries: [(path: [String], value: String)] = includedKeys
      .compactMap { key -> (path: [String], value: String)? in
        guard let value = valueByKeyId[key.id], !value.isEmpty else { return nil }
        let path = AppTranslationPathing.fullPath(for: key, groupsById: groupsById)
        return (path, value)
      }
      .sorted { $0.path.joined(separator: "_") < $1.path.joined(separator: "_") }

    try Self.validate(entries: entries, format: format)
    return entries
  }

  static func exportedKey(for path: [String], format: TranslationExportFormat) -> String {
    switch format {
    case .xml, .arb:
      return AppTranslationPathing.androidResourceName(from: path)
    case .strings, .stringsdict:
      return path.map(escapeAppleStrings).joined(separator: ".")
    case .json:
      return AppTranslationPathing.dotPath(path)
    }
  }

  private static func exportedValue(
    _ value: String,
    format: TranslationExportFormat,
    keyPath: [String]
  ) throws -> String {
    switch try resolveStoredValue(value, keyPath: keyPath) {
    case .plain(let text):
      let rendered = try renderPlain(text, format: format, keyPath: keyPath)
      switch format {
      case .xml:
        return escapeAndroidXML(rendered)
      case .strings:
        return escapeAppleStrings(rendered)
      case .json, .arb:
        return rendered
      case .stringsdict:
        throw AppTranslationExportError.plainKeyNotInStringsDict(
          keyPath: AppTranslationPathing.displayPath(keyPath)
        )
      }
    case .plural(let message):
      switch format {
      case .arb:
        return LocalizationPluralExport.icuMessage(message)
      case .xml:
        let name = AppTranslationPathing.androidResourceName(from: keyPath)
        return try androidPluralsPreview(name: name, message: message, keyPath: keyPath)
      case .stringsdict:
        let key = keyPath.map(escapeAppleStrings).joined(separator: ".")
        return try stringsDictPreview(key: key, message: message, keyPath: keyPath)
      case .json, .strings:
        throw AppTranslationExportError.unsupportedPluralMessage(
          keyPath: AppTranslationPathing.displayPath(keyPath)
        )
      }
    }
  }

  private static func resolveStoredValue(
    _ value: String,
    keyPath: [String]
  ) throws -> ResolvedExportValue {
    let displayPath = AppTranslationPathing.displayPath(keyPath)
    switch LocalizationPluralMessage.parseStoredValue(value) {
    case .success(.plain(let text)):
      return .plain(text)
    case .success(.plural(let message)):
      return .plural(message)
    case .failure(let reason):
      throw AppTranslationExportError.invalidPluralMessage(keyPath: displayPath, reason: reason)
    }
  }

  private static func renderPlain(
    _ value: String,
    format: TranslationExportFormat,
    keyPath: [String]
  ) throws -> String {
    switch LocalizationFormatPlaceholder.render(value, for: format) {
    case .success(let rendered):
      return rendered
    case .failure(let error):
      throw AppTranslationExportError.invalidPlaceholder(
        keyPath: AppTranslationPathing.displayPath(keyPath),
        reason: error
      )
    }
  }

  private static func renderXML(entries: [(path: [String], value: String)]) throws -> String {
    var lines = ["<?xml version=\"1.0\" encoding=\"utf-8\"?>", "<resources>"]
    for entry in entries {
      let name = AppTranslationPathing.androidResourceName(from: entry.path)
      switch try resolveStoredValue(entry.value, keyPath: entry.path) {
      case .plain(let text):
        let value = try escapeAndroidXML(renderPlain(text, format: .xml, keyPath: entry.path))
        lines.append("    <string name=\"\(name)\">\(value)</string>")
      case .plural(let message):
        lines.append(try androidPluralsXML(name: name, message: message, keyPath: entry.path))
      }
    }
    lines.append("</resources>")
    return lines.joined(separator: "\n")
  }

  static func validate(entries: [(path: [String], value: String)], format: TranslationExportFormat) throws {
    var seen = Set<String>()
    for entry in entries {
      let renderedPath: String
      switch format {
      case .xml, .arb:
        renderedPath = AppTranslationPathing.androidResourceName(from: entry.path)
      case .strings, .stringsdict:
        renderedPath = entry.path.map(escapeAppleStrings).joined(separator: ".")
      case .json:
        renderedPath = entry.path.joined(separator: "\u{1F}")
      }
      guard seen.insert(renderedPath).inserted else {
        throw AppTranslationExportError.conflictingPath(entry.path.joined(separator: " › "))
      }
    }

  }

  private static func renderJSON(entries: [(path: [String], value: String)]) throws -> String {
    var root: [String: Any] = [:]
    for entry in entries {
      guard case .plain(let text) = try resolveStoredValue(entry.value, keyPath: entry.path) else {
        throw AppTranslationExportError.unsupportedPluralMessage(
          keyPath: AppTranslationPathing.displayPath(entry.path)
        )
      }
      let value = try renderPlain(text, format: .json, keyPath: entry.path)
      insert(value, at: entry.path, into: &root)
    }
    let data: Data
    do {
      data = try JSONSerialization.data(
        withJSONObject: root,
        options: [.prettyPrinted, .sortedKeys]
      )
    } catch {
      throw AppTranslationExportError.invalidJSON
    }
    guard let json = String(data: data, encoding: .utf8) else {
      throw AppTranslationExportError.invalidJSON
    }
    return json
  }

  /// Recursively places `value` at the nested path `["settings", "profile",
  /// "title"]` as `{"settings": {"profile": {"title": value}}}`.
  ///
  /// A string and nested keys can share a path (`delete` = "Delete" and
  /// `delete.account` = "Delete account"). JSON can't store both as the same
  /// key, so the string is kept on an empty key inside the object. Import
  /// reads that empty key back as the parent path.
  private static func insert(_ value: String, at path: [String], into root: inout [String: Any]) {
    guard let head = path.first else { return }
    if path.count == 1 {
      if var child = root[head] as? [String: Any] {
        child[AppTranslationPathing.jsonNodeValueKey] = value
        root[head] = child
      } else {
        root[head] = value
      }
      return
    }
    var child: [String: Any]
    if let existing = root[head] as? [String: Any] {
      child = existing
    } else if let existing = root[head] as? String {
      child = [AppTranslationPathing.jsonNodeValueKey: existing]
    } else {
      child = [:]
    }
    insert(value, at: Array(path.dropFirst()), into: &child)
    root[head] = child
  }

  /// Apple's `.strings` tables have no nesting either, but unlike Android
  /// resource names their keys are just quoted strings - any character is
  /// fine, so the group path is joined with "." (the common flattened-key
  /// convention on iOS) rather than sanitized and underscored.
  private static func renderARB(
    entries: [(path: [String], value: String)],
    locale: String
  ) throws -> String {
    var root: [String: Any] = ["@@locale": locale]
    for entry in entries {
      let name = AppTranslationPathing.androidResourceName(from: entry.path)
      switch try resolveStoredValue(entry.value, keyPath: entry.path) {
      case .plain(let text):
        root[name] = try renderPlain(text, format: .arb, keyPath: entry.path)
      case .plural(let message):
        root[name] = LocalizationPluralExport.icuMessage(message)
        root["@\(name)"] = LocalizationPluralExport.arbMetadata(message)
      }
    }
    let data: Data
    do {
      data = try JSONSerialization.data(
        withJSONObject: root,
        options: [.prettyPrinted, .sortedKeys]
      )
    } catch {
      throw AppTranslationExportError.invalidJSON
    }
    guard let json = String(data: data, encoding: .utf8) else {
      throw AppTranslationExportError.invalidJSON
    }
    return json
  }

  private static func renderAppleStrings(entries: [(path: [String], value: String)]) throws -> String {
    var lines: [String] = []
    for entry in entries {
      guard case .plain(let text) = try resolveStoredValue(entry.value, keyPath: entry.path) else {
        throw AppTranslationExportError.unsupportedPluralMessage(
          keyPath: AppTranslationPathing.displayPath(entry.path)
        )
      }
      let key = entry.path.map(escapeAppleStrings).joined(separator: ".")
      let value = try escapeAppleStrings(renderPlain(text, format: .strings, keyPath: entry.path))
      lines.append("\"\(key)\" = \"\(value)\";")
    }
    return lines.joined(separator: "\n")
  }

  private static func renderAppleStringsDict(entries: [(path: [String], value: String)]) throws -> String {
    var root: [String: Any] = [:]
    for entry in entries {
      guard case .plural(let message) = try resolveStoredValue(entry.value, keyPath: entry.path) else {
        continue
      }
      let key = entry.path.map(escapeAppleStrings).joined(separator: ".")
      root[key] = try LocalizationPluralExport.appleStringsDictEntry(
        key: key,
        message: message,
        keyPath: entry.path
      )
    }
    guard !root.isEmpty else {
      throw AppTranslationExportError.noPluralEntriesForStringsDict
    }
    let data = try PropertyListSerialization.data(
      fromPropertyList: root,
      format: .xml,
      options: 0
    )
    guard let xml = String(data: data, encoding: .utf8) else {
      throw AppTranslationExportError.invalidJSON
    }
    return xml
  }

  private static func androidPluralsXML(
    name: String,
    message: LocalizationPluralMessage,
    keyPath: [String]
  ) throws -> String {
    var lines = ["    <plurals name=\"\(name)\">"]
    for item in try LocalizationPluralExport.androidQuantityItems(
      message,
      format: .xml,
      keyPath: keyPath
    ) {
      let value = escapeAndroidXML(item.value)
      lines.append("        <item quantity=\"\(item.quantity)\">\(value)</item>")
    }
    lines.append("    </plurals>")
    return lines.joined(separator: "\n")
  }

  private static func androidPluralsPreview(
    name: String,
    message: LocalizationPluralMessage,
    keyPath: [String]
  ) throws -> String {
    try androidPluralsXML(name: name, message: message, keyPath: keyPath)
  }

  private static func stringsDictPreview(
    key: String,
    message: LocalizationPluralMessage,
    keyPath: [String]
  ) throws -> String {
    let entry = try LocalizationPluralExport.appleStringsDictEntry(
      key: key,
      message: message,
      keyPath: keyPath
    )
    let data = try PropertyListSerialization.data(
      fromPropertyList: [key: entry],
      format: .xml,
      options: 0
    )
    return String(data: data, encoding: .utf8) ?? ""
  }

  private static func escapeAppleStrings(_ value: String) -> String {
    var escaped = value
    // Backslashes first, or escaping the quotes right after would double
    // up the backslash that step itself just introduced.
    escaped = escaped.replacingOccurrences(of: "\\", with: "\\\\")
    escaped = escaped.replacingOccurrences(of: "\"", with: "\\\"")
    escaped = escaped.replacingOccurrences(of: "\n", with: "\\n")
    return escaped
  }

  private static func escapeAndroidXML(_ value: String) -> String {
    var escaped = value
    escaped = escaped.replacingOccurrences(of: "&", with: "&amp;")
    escaped = escaped.replacingOccurrences(of: "<", with: "&lt;")
    escaped = escaped.replacingOccurrences(of: ">", with: "&gt;")
    escaped = escaped.replacingOccurrences(of: "\"", with: "&quot;")
    // Android treats a bare apostrophe inside a string resource as the start
    // of an escape sequence, so it needs escaping even though plain XML
    // doesn't require it.
    escaped = escaped.replacingOccurrences(of: "'", with: "\\'")
    return escaped
  }
}
