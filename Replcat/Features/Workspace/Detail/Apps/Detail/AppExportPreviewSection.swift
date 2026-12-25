//
//  AppExportPreviewSection.swift
//  Replcat
//

import SwiftUI
import AppKit

struct AppExportPreviewSection: View {
  let rows: [AppTranslationExportPreviewRow]
  let format: TranslationExportFormat
  let isLoading: Bool
  let error: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text("Export preview")
          .font(.subheadline.weight(.semibold))
        Spacer()
        if !isLoading, error == nil {
          Text("\(rows.count) \(rows.count == 1 ? "entry" : "entries")")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }

      Text("Exact \(format.previewKeyLabel) and values for this app, language, and format.")
        .font(.caption)
        .foregroundStyle(.secondary)

      Group {
        if isLoading {
          HStack {
            Spacer()
            ProgressView()
            Spacer()
          }
          .frame(height: 80)
        } else if let error {
          Text(error)
            .font(.caption)
            .foregroundColor(AppColors.danger)
        } else if rows.isEmpty {
          Text("No translations to export for this language.")
            .font(.caption)
            .foregroundStyle(.secondary)
        } else {
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
              ForEach(rows) { row in
                AppExportPreviewRowView(row: row, format: format)
                Divider()
              }
            }
          }
          .frame(maxHeight: 320)
        }
      }
    }
    .padding(.top, 6)
  }
}

private struct AppExportPreviewRowView: View {
  let row: AppTranslationExportPreviewRow
  let format: TranslationExportFormat

  @State private var copiedKey = false
  @State private var copiedValue = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text(format.previewKeyLabel)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(verbatim: row.exportedKey)
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Button(action: { copy(row.exportedKey, flag: .key) }) {
          Image(systemName: copiedKey ? "checkmark" : "doc.on.doc")
            .font(.system(size: 11))
            .foregroundStyle(copiedKey ? AppColors.success : Color.secondary)
        }
        .buttonStyle(.plain)
        .help("Copy exported key")
      }

      if row.workspacePath != row.exportedKey {
        Text("Workspace: \(row.workspacePath)")
          .font(.caption2)
          .foregroundStyle(.tertiary)
          .textSelection(.enabled)
      }

      HStack(alignment: .top, spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Value")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(verbatim: row.exportedValue)
            .font(.caption)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Button(action: { copy(row.exportedValue, flag: .value) }) {
          Image(systemName: copiedValue ? "checkmark" : "doc.on.doc")
            .font(.system(size: 11))
            .foregroundStyle(copiedValue ? AppColors.success : Color.secondary)
        }
        .buttonStyle(.plain)
        .help("Copy exported value")
      }
    }
    .padding(.vertical, 10)
  }

  private enum CopyTarget { case key, value }

  private func copy(_ text: String, flag: CopyTarget) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)

    switch flag {
    case .key:
      copiedKey = true
      Task {
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        await MainActor.run { copiedKey = false }
      }
    case .value:
      copiedValue = true
      Task {
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        await MainActor.run { copiedValue = false }
      }
    }
  }
}

private extension TranslationExportFormat {
  var previewKeyLabel: String {
    switch self {
    case .xml: return "XML name"
    case .strings, .stringsdict: return ".strings key"
    case .json: return "JSON path"
    case .arb: return "ARB key"
    }
  }
}