//
//  AppTranslationImportModels.swift
//  Replcat
//

import Foundation

enum AppTranslationImportResolution: String, CaseIterable, Identifiable {
  case keepLocal
  case useImported

  var id: String { rawValue }

  var label: String {
    switch self {
    case .keepLocal: return "Keep in app"
    case .useImported: return "Use imported"
    }
  }
}

enum AppTranslationImportTargetStatus: Equatable {
  case newValue
  case unchanged
  case conflict
}

struct AppTranslationImportAppOption: Identifiable, Equatable {
  let id: UUID
  let name: String
  var platformId: String = ""
}

struct AppTranslationImportTarget: Identifiable, Equatable {
  let appId: UUID
  let appName: String
  let localValue: String
  let status: AppTranslationImportTargetStatus
  var isSelected: Bool
  var resolution: AppTranslationImportResolution

  var id: UUID { appId }
}

struct AppTranslationImportRow: Identifiable, Equatable {
  let id: String
  let displayPath: String
  let keyId: UUID?
  let importedValue: String
  let originalKey: String?
  var appTargets: [AppTranslationImportTarget]

  var isUnmatched: Bool { keyId == nil }

  init(
    pathSegments: [String],
    keyId: UUID?,
    importedValue: String,
    originalKey: String? = nil,
    appTargets: [AppTranslationImportTarget] = []
  ) {
    self.id = AppTranslationPathing.dotPath(pathSegments)
    self.displayPath = AppTranslationPathing.displayPath(pathSegments)
    self.keyId = keyId
    self.importedValue = importedValue
    self.originalKey = originalKey
    self.appTargets = appTargets
  }
}

struct AppTranslationImportPlan: Equatable {
  let workspaceId: UUID
  let lang: String
  let isDefaultLanguage: Bool
  let format: TranslationExportFormat
  var apps: [AppTranslationImportAppOption]
  var rows: [AppTranslationImportRow]
  /// Global app selection is independent of individual key eligibility.
  /// A key can be unmatched or excluded while the app still needs a visible,
  /// editable selection state in the review screen.
  var selectedAppIds: Set<UUID>? = nil

  init(
    workspaceId: UUID,
    lang: String,
    isDefaultLanguage: Bool = false,
    format: TranslationExportFormat,
    apps: [AppTranslationImportAppOption],
    rows: [AppTranslationImportRow],
    selectedAppIds: Set<UUID>? = nil
  ) {
    self.workspaceId = workspaceId
    self.lang = lang
    self.isDefaultLanguage = isDefaultLanguage
    self.format = format
    self.apps = apps
    self.rows = rows
    self.selectedAppIds = selectedAppIds
  }

  func shouldApply(_ target: AppTranslationImportTarget) -> Bool {
    if let selectedAppIds, !selectedAppIds.contains(target.appId) { return false }
    guard target.isSelected else { return false }
    switch target.status {
    case .newValue: return true
    case .conflict, .unchanged: return target.resolution == .useImported
    }
  }

  var applyCount: Int {
    rows.reduce(0) { partial, row in
      partial + row.appTargets.filter { shouldApply($0) }.count
    }
  }

  var newTargetCount: Int {
    rows.flatMap(\.appTargets).filter { $0.status == .newValue }.count
  }

  var conflictTargetCount: Int {
    rows.flatMap(\.appTargets).filter { $0.status == .conflict }.count
  }

  var unchangedTargetCount: Int {
    rows.flatMap(\.appTargets).filter { $0.status == .unchanged }.count
  }

  var unmatchedCount: Int { rows.filter(\.isUnmatched).count }

  var hasSelectedApps: Bool {
    apps.contains { isAppEnabled($0.id) }
  }

  mutating func setAppEnabled(_ appId: UUID, enabled: Bool) {
    if selectedAppIds == nil {
      selectedAppIds = Set(apps.map(\.id).filter { isAppEnabledFromTargets($0) })
    }
    if enabled { selectedAppIds!.insert(appId) }
    else { selectedAppIds!.remove(appId) }
  }

  func isAppEnabled(_ appId: UUID) -> Bool {
    if let selectedAppIds { return selectedAppIds.contains(appId) }
    return isAppEnabledFromTargets(appId)
  }

  private func isAppEnabledFromTargets(_ appId: UUID) -> Bool {
    let targets = rows.flatMap(\.appTargets).filter { $0.appId == appId }
    guard !targets.isEmpty else { return false }
    return targets.allSatisfy(\.isSelected)
  }

  mutating func applyBulkConflictResolution(_ resolution: AppTranslationImportResolution) {
    for rowIndex in rows.indices {
      for targetIndex in rows[rowIndex].appTargets.indices {
        if rows[rowIndex].appTargets[targetIndex].status == .conflict {
          rows[rowIndex].appTargets[targetIndex].resolution = resolution
        }
      }
    }
  }
}

enum AppTranslationImportError: LocalizedError, Equatable {
  case invalidFile(String)
  case emptyFile
  case invalidPlaceholder(keyPath: String, reason: LocalizationFormatPlaceholderError)

  var errorDescription: String? {
    switch self {
    case .invalidFile(let detail): return detail
    case .emptyFile: return "The file doesn't contain any translations."
    case .invalidPlaceholder(let keyPath, let reason):
      return "Translation at \(keyPath): \(reason.errorDescription ?? "Invalid format placeholder.")"
    }
  }
}
