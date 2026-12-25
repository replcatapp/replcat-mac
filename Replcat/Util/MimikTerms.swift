//
//  ReplcatTerms.swift
//  Replcat
//

import Foundation

enum ReplcatTerms {
  /// Bump when `terms-and-conditions.md` changes materially; users must re-accept.
  static let currentVersion = "2026.12.15"

  static var markdown: String {
    if let url = Bundle.main.url(
      forResource: "terms-and-conditions",
      withExtension: "md",
      subdirectory: "Legal"
    ) ?? Bundle.main.url(forResource: "terms-and-conditions", withExtension: "md"),
       let text = try? String(contentsOf: url, encoding: .utf8),
       !text.isEmpty
    {
      return text
    }
    return """
    # Replcat Terms of Use

    Version \(currentVersion)

    The bundled terms document could not be loaded. See \(ReplcatGitHubDistribution.repositoryURL.absoluteString) for the latest Terms.
    """
  }
}

enum ReplcatTermsPreferences {
  static let acceptedVersionUserDefaultsKey = "replcat.legal.acceptedTermsVersion"
  private static let legacyAcceptedVersionKey = "mimik.legal.acceptedTermsVersion"

  /// Injectable for unit tests so acceptance isn’t wiped from the app’s real preferences.
  static var userDefaults: UserDefaults = .standard

  static var acceptedVersion: String? {
    migrateLegacyAcceptanceIfNeeded()
    return userDefaults.string(forKey: acceptedVersionUserDefaultsKey)
  }

  static var hasAcceptedCurrentTerms: Bool {
    acceptedVersion == ReplcatTerms.currentVersion
  }

  static func acceptCurrentTerms() {
    userDefaults.set(ReplcatTerms.currentVersion, forKey: acceptedVersionUserDefaultsKey)
  }

  /// One-time copy from pre–Replcat rename (`Mimik` → `Replcat`).
  static func migrateLegacyAcceptanceIfNeeded() {
    guard userDefaults.string(forKey: acceptedVersionUserDefaultsKey) == nil,
          let legacy = userDefaults.string(forKey: legacyAcceptedVersionKey)
    else { return }
    userDefaults.set(legacy, forKey: acceptedVersionUserDefaultsKey)
    userDefaults.removeObject(forKey: legacyAcceptedVersionKey)
  }
}
