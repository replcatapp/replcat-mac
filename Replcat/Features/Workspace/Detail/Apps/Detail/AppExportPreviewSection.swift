//
//  AppExportPreviewSection.swift
//  Replcat
//

import SwiftUI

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

      Text("Exact \(format.exportPreviewKeyLabel) and values for this app, language, and format.")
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
                ExportPreviewCopiableRow(
                  keyLabel: format.exportPreviewKeyLabel,
                  exportedKey: row.exportedKey,
                  exportedValue: row.exportedValue,
                  valueError: nil,
                  workspacePath: row.workspacePath
                )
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
