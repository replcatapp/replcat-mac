//
//  TranslationKeyExportPreviewSection.swift
//  Replcat
//

import SwiftUI

/// Export key + value for the key currently open in Edit Translations.
struct TranslationKeyExportPreviewSection: View {
  let pathSegments: [String]
  let languages: [WSLangDTO]
  let defaultLang: String
  let storedValue: (String) -> String

  @State private var previewLang: String = ""
  @State private var isExpanded = false

  private let formats: [TranslationExportFormat] = [.arb, .xml, .strings, .stringsdict, .json]

  var body: some View {
    DisclosureGroup(isExpanded: $isExpanded) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Full exported keys and values for this key (from your current edits).")
            .font(.caption)
            .foregroundStyle(.secondary)
          Spacer(minLength: 8)
          if languages.count > 1 {
            Picker("Language", selection: langBinding()) {
              ForEach(languages) { lang in
                Text(lang.code == defaultLang ? "\(lang.name) (Default)" : lang.name)
                  .tag(lang.code)
              }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
          }
        }

        if pathSegments.isEmpty {
          Text("Loading path…")
            .font(.caption)
            .foregroundStyle(.tertiary)
        } else {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(formats, id: \.self) { format in
              previewRow(for: format)
              if format != formats.last {
                Divider()
              }
            }
          }
          .padding(12)
          .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
          .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColors.cardBorder, lineWidth: 1))
        }
      }
      .padding(.top, 8)
    } label: {
      Text("Export preview")
        .font(.subheadline.weight(.semibold))
    }
    .onAppear {
      if previewLang.isEmpty {
        previewLang = defaultLang
      }
    }
    .onChange(of: defaultLang) { _, code in
      if previewLang.isEmpty {
        previewLang = code
      }
    }
  }

  private func langBinding() -> Binding<String> {
    Binding(
      get: { previewLang.isEmpty ? defaultLang : previewLang },
      set: { previewLang = $0 }
    )
  }

  @ViewBuilder
  private func previewRow(for format: TranslationExportFormat) -> some View {
    let lang = previewLang.isEmpty ? defaultLang : previewLang
    let value = storedValue(lang)
    let workspacePath = AppTranslationPathing.displayPath(pathSegments)
    let exportedKey = ExportAppTranslationsUsecase.exportedKey(for: pathSegments, format: format)
    if let row = try? ExportAppTranslationsUsecase.previewEntry(
      path: pathSegments,
      storedValue: value,
      format: format
    ) {
      ExportPreviewCopiableRow(
        keyLabel: format.exportPreviewKeyLabel,
        exportedKey: row.exportedKey,
        exportedValue: row.exportedValue,
        valueError: nil,
        workspacePath: row.workspacePath
      )
    } else {
      ExportPreviewCopiableRow(
        keyLabel: format.exportPreviewKeyLabel,
        exportedKey: exportedKey,
        exportedValue: nil,
        valueError: previewError(value: value, format: format),
        workspacePath: workspacePath
      )
    }
  }

  private func previewError(value: String, format: TranslationExportFormat) -> String {
    do {
      _ = try ExportAppTranslationsUsecase.previewEntry(
        path: pathSegments,
        storedValue: value,
        format: format
      )
      return "Can't preview this format."
    } catch let error as LocalizedError {
      return error.errorDescription ?? "Can't preview this format."
    } catch {
      return "Can't preview this format."
    }
  }
}