//
//  AppExportGuidanceView.swift
//  Replcat
//

import SwiftUI

/// Short, format-specific export hints for app detail (#43 task 6).
struct AppExportGuidanceView: View {
  let platformId: String
  let format: TranslationExportFormat

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let headline = headline {
        Text(headline)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      if !bullets.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(Array(bullets.enumerated()), id: \.offset) { _, line in
            Text("• \(line)")
              .font(.caption2)
              .foregroundStyle(.tertiary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      Link("Flutter extensions, plurals & limitations", destination: pluralDocURL)
        .font(.caption2)
    }
    .padding(.top, 4)
  }

  private var pluralDocURL: URL {
    URL(string: "https://github.com/replcatapp/replcat-mac/blob/main/docs/FLUTTER_EXTENSIONS_AND_PLURALS.md")!
  }

  private var headline: String? {
    switch (platformId, format) {
    case (SupportedPlatforms.FLUTTER.id, .arb):
      return "Copy into your Flutter project’s l10n ARB directory (e.g. lib/l10n/). Run flutter gen-l10n."
    case (SupportedPlatforms.ANDROID.id, .xml):
      return "Copy into res/values/ or res/values-<lang>/ (widget or notification modules use their own res/)."
    case (SupportedPlatforms.IOS.id, .strings):
      return "Plain keys only — use .stringsdict for plurals stored as JSON in the workspace."
    case (SupportedPlatforms.IOS.id, .stringsdict):
      return "Plural keys only. Keep Localizable.strings for non-plural strings in the same target."
    default:
      return nil
    }
  }

  private var bullets: [String] {
    switch format {
    case .arb:
      return [
        "Plural messages use ICU in ARB; store them as JSON in the editor (see docs).",
        "Notification/widget strings: add a separate Android/iOS app in this workspace."
      ]
    case .xml:
      return [
        "<plurals> export when the translation value is plural JSON.",
        "Exclude keys per app when an extension should not receive them."
      ]
    case .stringsdict:
      return ["Each exported key matches the .strings dot-path for that plural message."]
    case .strings, .json:
      return []
    }
  }
}