//
//  ExportPreviewCopiableRow.swift
//  Replcat
//

import SwiftUI
import AppKit

struct ExportPreviewCopiableRow: View {
  let keyLabel: String
  let exportedKey: String
  let exportedValue: String?
  let valueError: String?
  let workspacePath: String?

  @State private var copiedKey = false
  @State private var copiedValue = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text(keyLabel)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(verbatim: exportedKey)
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Button(action: { copy(exportedKey, flag: .key) }) {
          Image(systemName: copiedKey ? "checkmark" : "doc.on.doc")
            .font(.system(size: 11))
            .foregroundStyle(copiedKey ? AppColors.success : Color.secondary)
        }
        .buttonStyle(.plain)
        .help("Copy exported key")
      }

      if let workspacePath, workspacePath != exportedKey {
        Text("Workspace: \(workspacePath)")
          .font(.caption2)
          .foregroundStyle(.tertiary)
          .textSelection(.enabled)
      }

      if let valueError {
        Text(valueError)
          .font(.caption2)
          .foregroundColor(AppColors.danger)
      } else if let exportedValue {
        HStack(alignment: .top, spacing: 8) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Value")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(.secondary)
            Text(verbatim: exportedValue)
              .font(.caption)
              .foregroundStyle(.secondary)
              .textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true)
          }
          .frame(maxWidth: .infinity, alignment: .leading)

          Button(action: { copy(exportedValue, flag: .value) }) {
            Image(systemName: copiedValue ? "checkmark" : "doc.on.doc")
              .font(.system(size: 11))
              .foregroundStyle(copiedValue ? AppColors.success : Color.secondary)
          }
          .buttonStyle(.plain)
          .help("Copy exported value")
        }
      }
    }
    .padding(.vertical, 8)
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