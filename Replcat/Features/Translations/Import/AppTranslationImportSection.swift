//
//  AppTranslationImportSection.swift
//  Replcat
//

import SwiftUI
import FactoryKit
import AppKit
import UniformTypeIdentifiers
import Flow

struct AppTranslationImportSection: View {
  let workspaceId: UUID
  let apps: [WSAppDTO]
  let languages: [WSLangDTO]
  let defaultLang: String
  var onImported: () -> Void = {}

  @Environment(TranslationsNavigator.self) private var translationsNav
  @Injected(\.importAppTranslationsUsecase) private var importUsecase: ImportAppTranslationsUsecase

  @State private var selectedLang: String = ""
  @State private var selectedFormat: TranslationExportFormat = .json

  @State private var isParsingImport = false
  @State private var importError: String?
  @State private var showImportedToast = false

  var body: some View {
    ZStack(alignment: .bottom) {
      VStack(alignment: .leading, spacing: 14) {
        Text("Import translations")
          .font(.headline)

        if apps.isEmpty {
          Text("Add an app in the Apps tab first — you'll pick target apps when you review the import.")
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if languages.isEmpty {
          Text("No active languages. Add some from the Languages tab first.")
            .font(.caption)
            .foregroundStyle(.secondary)
        } else {
          Text(
            "Pick a JSON, XML, ARB, .strings, or .stringsdict file. Plural files import as canonical JSON in the workspace. In review you'll choose target apps (all selected by default)."
          )
          .font(.caption)
          .foregroundStyle(.secondary)

          importPickers

          Button(action: pickImportFile) {
            HStack {
              if isParsingImport {
                ProgressView()
                  .controlSize(.small)
                  .tint(.white)
              } else {
                Label("Choose file…", systemImage: "square.and.arrow.down")
              }
            }
          }
          .buttonStyle(GradientPillButtonStyle())
          .disabled(isParsingImport)

          if let importError {
            Text(importError)
              .font(.caption)
              .foregroundStyle(AppColors.danger)
          }
        }
      }
      .padding(16)
      .background(RoundedRectangle(cornerRadius: 16).fill(.white))
      .overlay(
        RoundedRectangle(cornerRadius: 16)
          .stroke(AppColors.cardBorder, lineWidth: 1)
      )
      .onAppear {
        if selectedLang.isEmpty, !defaultLang.isEmpty {
          selectedLang = defaultLang
        }
      }

      Snackbar(text: "Imported successfully", show: showImportedToast)
    }
    .padding(.top, 8)
  }

  @ViewBuilder
  private var importPickers: some View {
    HFlow(
      horizontalAlignment: .leading,
      verticalAlignment: .top,
      horizontalSpacing: 24,
      verticalSpacing: 14
    ) {
      VStack(alignment: .leading, spacing: 6) {
        Text("Language")
          .font(.caption.weight(.medium))
          .foregroundColor(.secondary)

        Picker(selection: langBinding()) {
          ForEach(languages) { lang in
            Text(lang.code == defaultLang ? "\(lang.name) (Default)" : lang.name)
              .tag(lang.code)
          }
        } label: {
          EmptyView()
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
      }

      VStack(alignment: .leading, spacing: 6) {
        Text("Format")
          .font(.caption.weight(.medium))
          .foregroundColor(.secondary)

        Picker(selection: $selectedFormat) {
          ForEach(TranslationExportFormat.allCases) { format in
            Text(format.label).tag(format)
          }
        } label: {
          EmptyView()
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(width: CGFloat(TranslationExportFormat.allCases.count) * 70)
      }
    }
  }

  private func langBinding() -> Binding<String> {
    Binding(
      get: { selectedLang.isEmpty ? defaultLang : selectedLang },
      set: { selectedLang = $0 }
    )
  }

  private func pickImportFile() {
    let lang = selectedLang.isEmpty ? defaultLang : selectedLang
    guard !lang.isEmpty else { return }

    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [allowedContentType(for: selectedFormat)]

    panel.begin { response in
      guard response == .OK, let url = panel.url else { return }
      importError = nil
      isParsingImport = true
      Task {
        do {
          let content = try String(contentsOf: url, encoding: .utf8)
          let plan = try await importUsecase.prepare(
            workspaceId: workspaceId,
            lang: lang,
            defaultLang: defaultLang,
            format: selectedFormat,
            content: content
          )
          await MainActor.run {
            isParsingImport = false
            translationsNav.importReview = ImportTranslationReviewSheet(
              store: AppTranslationImportReviewStore(plan: plan)
            )
          }
        } catch {
          await MainActor.run {
            isParsingImport = false
            importError =
              (error as? LocalizedError)?.errorDescription
              ?? "Couldn't read the translation file."
          }
        }
      }
    }
  }

  private func allowedContentType(for format: TranslationExportFormat) -> UTType {
    switch format {
    case .xml: return .xml
    case .json, .arb: return .json
    case .strings: return UTType(filenameExtension: "strings") ?? .plainText
    case .stringsdict: return UTType(filenameExtension: "stringsdict") ?? .xml
    }
  }
}
