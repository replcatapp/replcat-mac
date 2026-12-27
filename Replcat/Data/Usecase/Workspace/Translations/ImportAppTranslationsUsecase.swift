//
//  ImportAppTranslationsUsecase.swift
//  Replcat
//

import Foundation

class ImportAppTranslationsUsecase {
  private let repo: WSTranslationRepo
  private let valueUsecase: TranslationValueUsecase
  private let listAppsUsecase: ListWorkspaceAppsUsecase

  private static let importProvenance = "{\"source\":\"file-import\"}"

  init(
    repo: WSTranslationRepo,
    valueUsecase: TranslationValueUsecase,
    listAppsUsecase: ListWorkspaceAppsUsecase
  ) {
    self.repo = repo
    self.valueUsecase = valueUsecase
    self.listAppsUsecase = listAppsUsecase
  }

  func prepare(
    workspaceId: UUID,
    lang: String,
    defaultLang: String? = nil,
    format: TranslationExportFormat,
    content: String
  ) async throws -> AppTranslationImportPlan {
    let rawParsed = try parse(content: content, format: format)
    let pathNormalized = Self.normalizeImportedPaths(rawParsed, format: format)
    let canonicalized = try Self.canonicalizeImported(pathNormalized, format: format)
    let parsed = canonicalized.map { entry in
      // JSON already expresses groups as nested objects. Only flattened
      // formats need underscore-based hierarchy reconstruction.
      let path = entry.path
      let flatKey = format.usesFlatResourceNames
        ? AppTranslationPathing.androidResourceName(from: path)
        : nil
      return (path: path, value: entry.value, originalKey: flatKey)
    }
    guard !parsed.isEmpty else { throw AppTranslationImportError.emptyFile }

    async let keysTask = repo.fetchKeysByWorkspaceId(workspaceId: workspaceId)
    async let groupsTask = repo.fetchAllGroups(workspaceId: workspaceId)
    async let appsTask = listAppsUsecase.list(workspaceId: workspaceId)
    let (allKeys, allGroups, apps) = try await (keysTask, groupsTask, appsTask)

    let groupsById = Dictionary(uniqueKeysWithValues: allGroups.map { ($0.id, $0) })
    let index = try PathIndex(keys: allKeys, groupsById: groupsById)

    let values = try await repo.fetchValues(forKeyIds: allKeys.map(\.id))
      .filter { $0.lang == lang }

    var rows: [AppTranslationImportRow] = []
    for entry in parsed {
      let key = index.key(forPath: entry.path, format: format)
      guard let key else {
        let targets = apps.map {
          AppTranslationImportTarget(
            appId: $0.id,
            appName: $0.name,
            localValue: "",
            status: .newValue,
            isSelected: true,
            resolution: .useImported
          )
        }
        rows.append(
          AppTranslationImportRow(
            pathSegments: entry.path,
            keyId: nil,
            importedValue: entry.value,
            originalKey: entry.originalKey,
            appTargets: targets
          )
        )
        continue
      }

      let targets = apps.compactMap { app -> AppTranslationImportTarget? in
        guard !key.excludedApps.contains(app.id) else { return nil }
        let local = Self.effectiveValue(
          values: values,
          appId: app.id,
          keyId: key.id
        )
        let status = Self.status(local: local, imported: entry.value)
        return AppTranslationImportTarget(
          appId: app.id,
          appName: app.name,
          localValue: local,
          status: status,
          isSelected: true,
          resolution: .useImported
        )
      }

      rows.append(
        AppTranslationImportRow(
          pathSegments: entry.path,
          keyId: key.id,
          importedValue: entry.value,
          originalKey: entry.originalKey,
          appTargets: targets
        )
      )
    }

    rows.sort { $0.displayPath.localizedCaseInsensitiveCompare($1.displayPath) == .orderedAscending }
    let appOptions = apps.map {
      AppTranslationImportAppOption(id: $0.id, name: $0.name, platformId: $0.appPlatformId)
    }
    return AppTranslationImportPlan(
      workspaceId: workspaceId,
      lang: lang,
      isDefaultLanguage: defaultLang == lang,
      format: format,
      apps: appOptions,
      rows: rows
    )
  }

  private static func sourceHint(for format: TranslationExportFormat) -> LocalizationFormatPlaceholderSourceHint {
    switch format {
    case .strings:
      return .appleStrings
    case .xml:
      return .androidXML
    case .json, .arb:
      return .replcatCanonical
    case .stringsdict:
      return .replcatCanonical
    }
  }

  private static func canonicalizeImported(
    _ entries: [(path: [String], value: String)],
    format: TranslationExportFormat
  ) throws -> [(path: [String], value: String)] {
    let hint = sourceHint(for: format)
    return try entries.map { entry in
      switch LocalizationPluralMessage.parseStoredValue(entry.value) {
      case .success(.plural(let message)):
        var forms: [LocalizationPluralCategory: String] = [:]
        for (category, form) in message.forms {
          switch LocalizationFormatPlaceholder.canonicalize(form, assuming: hint) {
          case .success(let value):
            forms[category] = value
          case .failure(let error):
            throw AppTranslationImportError.invalidPlaceholder(
              keyPath: AppTranslationPathing.displayPath(entry.path),
              reason: error
            )
          }
        }
        let updated = LocalizationPluralMessage(
          argument: message.argument,
          kind: message.kind,
          forms: forms
        )
        return (entry.path, try updated.encodeToStorageJSON())
      case .success(.plain(let text)):
        switch LocalizationFormatPlaceholder.canonicalize(text, assuming: hint) {
        case .success(let value):
          return (entry.path, value)
        case .failure(let error):
          throw AppTranslationImportError.invalidPlaceholder(
            keyPath: AppTranslationPathing.displayPath(entry.path),
            reason: error
          )
        }
      case .failure(let reason):
        throw AppTranslationImportError.invalidFile(reason.errorDescription ?? "Invalid plural value.")
      }
    }
  }

  private static func normalizeImportedPaths(
    _ entries: [(path: [String], value: String)],
    format: TranslationExportFormat
  ) -> [(path: [String], value: String)] {
    guard format != .json else { return entries }
    let paths = entries.map { $0.path.flatMap { $0.split(separator: "_").map(String.init) } }
    return entries.enumerated().map { index, entry in
      let parts = paths[index]
      var groupLength = 0
      if parts.count > 1 {
        for length in stride(from: parts.count - 1, through: 1, by: -1) {
          let prefix = Array(parts.prefix(length))
          let matches = paths.filter { $0.count > length && Array($0.prefix(length)) == prefix }
          if matches.count >= 2 { groupLength = length; break }
        }
      }
      let normalized = groupLength > 0
        ? Array(parts.prefix(groupLength)) + [parts.dropFirst(groupLength).joined(separator: "_")]
        : [entry.path.joined(separator: "_")]
      return (path: normalized, value: entry.value)
    }
  }

  func apply(_ plan: AppTranslationImportPlan) async throws -> Int {
    var applied = 0
    for row in plan.rows {
      let keyId: UUID
      if let existing = row.keyId {
        keyId = existing
      } else {
        let selected = row.appTargets.filter { plan.shouldApply($0) }
        guard !selected.isEmpty else { continue }
        let root = try await repo.addDefGroup(workspaceId: plan.workspaceId)
        var groupId = root.id
        if row.id.split(separator: ".").count > 1 {
          for segment in row.id.split(separator: ".").dropLast() {
            let name = String(segment)
            let groups = try await repo.fetchGroupsByParent(parentId: groupId)
            if let existing = groups.first(where: { $0.key == name }) {
              groupId = existing.id
            } else {
              groupId = try await repo.addGroup(workspaceId: plan.workspaceId, name: name, parentId: groupId).id
            }
          }
        }
        let createdKey = try await repo.addTranslation(
          key: row.id.split(separator: ".").last.map(String.init) ?? row.id,
          groupId: groupId,
          workspaceId: plan.workspaceId,
          excludedApps: plan.apps.map(\.id).filter { appId in !selected.contains(where: { $0.appId == appId }) }
        )
        keyId = createdKey.id
      }

      for target in row.appTargets where plan.shouldApply(target) {
        _ = try await valueUsecase.save(
          keyId: keyId,
          lang: plan.lang,
          value: row.importedValue,
          translatedBy: Self.importProvenance,
          appId: plan.isDefaultLanguage ? nil : target.appId
        )
        applied += 1
      }
    }
    return applied
  }

  private static func status(local: String, imported: String) -> AppTranslationImportTargetStatus {
    if local.isEmpty { return .newValue }
    if local == imported { return .unchanged }
    return .conflict
  }

  private static func effectiveValue(
    values: [TranslationValueDTO],
    appId: UUID,
    keyId: UUID
  ) -> String {
    if let override = values.first(where: { $0.keyId == keyId && $0.appId == appId }) {
      return override.value
    }
    return values.first(where: { $0.keyId == keyId && $0.appId == nil })?.value ?? ""
  }

  // MARK: - Parsing

  private func parse(
    content: String,
    format: TranslationExportFormat
  ) throws -> [(path: [String], value: String)] {
    switch format {
    case .json:
      return try Self.parseJSON(content)
    case .strings:
      return try Self.parseAppleStrings(content)
    case .xml:
      return try Self.parseAndroidXML(content)
    case .arb:
      return try Self.parseARB(content)
    case .stringsdict:
      return try Self.parseAppleStringsDict(content)
    }
  }

  private static func parseJSON(_ content: String) throws -> [(path: [String], value: String)] {
    guard let data = content.data(using: .utf8) else {
      throw AppTranslationImportError.invalidFile("Couldn't read JSON. Check the file format.")
    }
    let root: [String: Any]
    do {
      guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw AppTranslationImportError.invalidFile("Couldn't read JSON. Check the file format.")
      }
      root = object
    } catch let error as AppTranslationImportError {
      throw error
    } catch {
      throw AppTranslationImportError.invalidFile("Couldn't read JSON. Check the file format.")
    }
    return flattenJSON(root).sorted { AppTranslationPathing.dotPath($0.path) < AppTranslationPathing.dotPath($1.path) }
  }

  private static func arbStoredValue(
    forKey key: String,
    string: String,
    metadata: Any?
  ) throws -> String {
    guard LocalizationPluralImport.isICUPluralMessage(string) else {
      return string
    }
    let placeholderType = arbPlaceholderType(from: metadata)
    do {
      return try LocalizationPluralImport.storageJSON(fromICU: string, placeholderType: placeholderType)
    } catch let error as LocalizationPluralImportError {
      throw AppTranslationImportError.invalidFile(
        "Entry \"\(key)\": \(error.errorDescription ?? "Invalid ICU plural.")"
      )
    } catch let error as LocalizationPluralMessageError {
      throw AppTranslationImportError.invalidFile(
        "Entry \"\(key)\": \(error.errorDescription ?? "Invalid plural.")"
      )
    }
  }

  private static func arbPlaceholderType(from metadata: Any?) -> String? {
    guard let meta = metadata as? [String: Any],
          let placeholders = meta["placeholders"] as? [String: Any]
    else { return nil }
    for (_, raw) in placeholders {
      guard let spec = raw as? [String: Any], let type = spec["type"] as? String else { continue }
      return type
    }
    return nil
  }

  private static func parseAppleStringsDict(_ content: String) throws -> [(path: [String], value: String)] {
    guard let data = content.data(using: .utf8) else {
      throw AppTranslationImportError.invalidFile("Couldn't read .stringsdict.")
    }
    var format = PropertyListSerialization.PropertyListFormat.xml
    let plist: Any
    do {
      plist = try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
    } catch {
      throw AppTranslationImportError.invalidFile("Couldn't parse .stringsdict.")
    }
    guard let root = plist as? [String: Any] else {
      throw AppTranslationImportError.invalidFile("Couldn't parse .stringsdict.")
    }
    var entries: [(path: [String], value: String)] = []
    for key in root.keys.sorted() {
      guard let dict = root[key] as? [String: Any] else { continue }
      do {
        let storage = try LocalizationPluralImport.storageJSON(fromStringsDictEntry: dict)
        let path = key.split(separator: ".").map(String.init)
        entries.append((path.isEmpty ? [key] : path, storage))
      } catch let error as LocalizationPluralImportError {
        throw AppTranslationImportError.invalidFile(
          "Key \"\(key)\": \(error.errorDescription ?? "Invalid plural entry.")"
        )
      }
    }
    if entries.isEmpty {
      throw AppTranslationImportError.invalidFile("No plural entries found in .stringsdict.")
    }
    return entries
  }

  private static func parseARB(_ content: String) throws -> [(path: [String], value: String)] {
    guard let data = content.data(using: .utf8) else {
      throw AppTranslationImportError.invalidFile("Couldn't read ARB. Check the file format.")
    }
    let object: [String: Any]
    do {
      guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw AppTranslationImportError.invalidFile("Couldn't read ARB. Check the file format.")
      }
      object = root
    } catch let error as AppTranslationImportError {
      throw error
    } catch {
      throw AppTranslationImportError.invalidFile("Couldn't read ARB. Check the file format.")
    }

    var entries: [(path: [String], value: String)] = []
    for key in object.keys.sorted() where !key.hasPrefix("@") {
      guard let value = object[key] else { continue }
      if let string = value as? String {
        let stored = try arbStoredValue(
          forKey: key,
          string: string,
          metadata: object["@\(key)"]
        )
        entries.append(([key], stored))
      } else {
        throw AppTranslationImportError.invalidFile(
          "Entry \"\(key)\" must be a string (plain or ICU plural)."
        )
      }
    }
    if entries.isEmpty {
      throw AppTranslationImportError.invalidFile("No translation entries found in the ARB file.")
    }
    return entries
  }

  private static func flattenJSON(
    _ object: [String: Any],
    prefix: [String] = []
  ) -> [(path: [String], value: String)] {
    var entries: [(path: [String], value: String)] = []
    for key in object.keys.sorted() {
      guard let value = object[key] else { continue }
      let path = prefix + [key]
      if let string = value as? String {
        // Empty key is the string for this object itself (`delete` + `delete.account`).
        if key.isEmpty, !prefix.isEmpty {
          entries.append((prefix, string))
        } else if !key.isEmpty {
          entries.append((path, string))
        }
      } else if let nested = value as? [String: Any] {
        entries.append(contentsOf: flattenJSON(nested, prefix: path))
      }
    }
    return entries
  }

  private static func parseAppleStrings(_ content: String) throws -> [(path: [String], value: String)] {
    let pattern = #"^\s*"((?:\\.|[^"\\])*)"\s*=\s*"((?:\\.|[^"\\])*)"\s*;\s*$"#
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else {
      throw AppTranslationImportError.invalidFile("Couldn't parse .strings file.")
    }
    let range = NSRange(content.startIndex..., in: content)
    var entries: [(path: [String], value: String)] = []
    regex.enumerateMatches(in: content, options: [], range: range) { match, _, _ in
      guard let match, match.numberOfRanges == 3,
            let keyRange = Range(match.range(at: 1), in: content),
            let valueRange = Range(match.range(at: 2), in: content)
      else { return }
      let key = unescapeAppleStrings(String(content[keyRange]))
      let value = unescapeAppleStrings(String(content[valueRange]))
      let path = key.split(separator: ".").map(String.init)
      guard !path.isEmpty else { return }
      entries.append((path, value))
    }
    if entries.isEmpty {
      throw AppTranslationImportError.invalidFile("No translation entries found in the .strings file.")
    }
    return entries
  }

  private static func parseAndroidXML(_ content: String) throws -> [(path: [String], value: String)] {
    let pattern = #"<string\s+name="([^"]+)"[^>]*>([\s\S]*?)</string>"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else {
      throw AppTranslationImportError.invalidFile("Couldn't parse XML.")
    }
    let range = NSRange(content.startIndex..., in: content)
    var entries: [(path: [String], value: String)] = []
    regex.enumerateMatches(in: content, options: [], range: range) { match, _, _ in
      guard let match, match.numberOfRanges == 3,
            let nameRange = Range(match.range(at: 1), in: content),
            let valueRange = Range(match.range(at: 2), in: content)
      else { return }
      let name = String(content[nameRange])
      let value = unescapeAndroidXML(String(content[valueRange]))
      // Android exports flatten the workspace hierarchy with underscores:
      // account_settings -> account group + settings key. Recreate that
      // hierarchy during import so unmatched keys are stored consistently
      // with the existing group/key convention.
      entries.append(([name], value))
    }
    entries.append(contentsOf: try parseAndroidPlurals(content))
    if entries.isEmpty {
      throw AppTranslationImportError.invalidFile("No <string> or <plurals> entries found in the XML file.")
    }
    return entries
  }

  private static func parseAndroidPlurals(_ content: String) throws -> [(path: [String], value: String)] {
    let blockPattern = #"<plurals\s+name="([^"]+)"[^>]*>([\s\S]*?)</plurals>"#
    guard let blockRegex = try? NSRegularExpression(pattern: blockPattern) else {
      return []
    }
    let itemPattern = #"<item\s+quantity="([^"]+)"[^>]*>([\s\S]*?)</item>"#
    guard let itemRegex = try? NSRegularExpression(pattern: itemPattern) else {
      return []
    }
    var entries: [(path: [String], value: String)] = []
    let fullRange = NSRange(content.startIndex..., in: content)
    blockRegex.enumerateMatches(in: content, options: [], range: fullRange) { match, _, _ in
      guard let match, match.numberOfRanges == 3,
            let nameRange = Range(match.range(at: 1), in: content),
            let bodyRange = Range(match.range(at: 2), in: content)
      else { return }
      let name = String(content[nameRange])
      let body = String(content[bodyRange])
      var items: [(String, String)] = []
      let bodyNSRange = NSRange(body.startIndex..., in: body)
      itemRegex.enumerateMatches(in: body, options: [], range: bodyNSRange) { itemMatch, _, _ in
        guard let itemMatch, itemMatch.numberOfRanges == 3,
              let quantityRange = Range(itemMatch.range(at: 1), in: body),
              let valueRange = Range(itemMatch.range(at: 2), in: body)
        else { return }
        let quantity = String(body[quantityRange])
        let value = unescapeAndroidXML(String(body[valueRange]))
        items.append((quantity, value))
      }
      guard let json = try? LocalizationPluralImport.storageJSON(fromAndroidPlurals: name, items: items) else {
        return
      }
      entries.append(([name], json))
    }
    return entries
  }

  private static func unescapeAppleStrings(_ value: String) -> String {
    var result = ""
    var iterator = value.makeIterator()
    while let char = iterator.next() {
      if char == "\\", let next = iterator.next() {
        switch next {
        case "n": result.append("\n")
        case "t": result.append("\t")
        case "\"": result.append("\"")
        case "\\": result.append("\\")
        default: result.append(contentsOf: [char, next])
        }
      } else {
        result.append(char)
      }
    }
    return result
  }

  private static func unescapeAndroidXML(_ value: String) -> String {
    var escaped = value
    escaped = escaped.replacingOccurrences(of: "\\'", with: "'")
    escaped = escaped.replacingOccurrences(of: "&quot;", with: "\"")
    escaped = escaped.replacingOccurrences(of: "&lt;", with: "<")
    escaped = escaped.replacingOccurrences(of: "&gt;", with: ">")
    escaped = escaped.replacingOccurrences(of: "&amp;", with: "&")
    return escaped
  }
}

// MARK: - Path index

private struct PathIndex {
  private let bySegments: [[String]: TranslationKeyDTO]
  private let byAndroidName: [String: TranslationKeyDTO]

  init(keys: [TranslationKeyDTO], groupsById: [UUID: TranslationGroupDTO]) throws {
    var bySegments: [[String]: TranslationKeyDTO] = [:]
    var byAndroidName: [String: TranslationKeyDTO] = [:]
    for key in keys {
      let path = AppTranslationPathing.fullPath(for: key, groupsById: groupsById)
      guard bySegments.updateValue(key, forKey: path) == nil else {
        throw AppTranslationImportError.invalidFile("The file maps to duplicate translation path \(AppTranslationPathing.displayPath(path)).")
      }
      let androidName = AppTranslationPathing.androidResourceName(from: path)
      guard byAndroidName.updateValue(key, forKey: androidName) == nil else {
        throw AppTranslationImportError.invalidFile("The workspace contains duplicate Android resource name \(androidName).")
      }
    }
    self.bySegments = bySegments
    self.byAndroidName = byAndroidName
  }

  func key(forPath path: [String], format: TranslationExportFormat) -> TranslationKeyDTO? {
    switch format {
    case .xml, .arb:
      return byAndroidName[AppTranslationPathing.androidResourceName(from: path)]
    case .json, .strings, .stringsdict:
      return bySegments[path]
    }
  }
}
