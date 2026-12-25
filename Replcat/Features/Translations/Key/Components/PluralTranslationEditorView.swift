//
//  PluralTranslationEditorView.swift
//  Replcat
//

import SwiftUI

struct PluralTranslationEditorView: View {
  let languageLabel: String
  @Binding var draft: TranslationPluralDraft
  @Binding var sharedArgument: String
  @Binding var sharedKind: LocalizationPluralKind
  @State private var showAdvanced = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(languageLabel)
        .font(.subheadline.weight(.semibold))

      HStack(spacing: 16) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Argument")
            .font(.caption2)
            .foregroundStyle(.secondary)
          TextField("count", text: $sharedArgument)
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 120)
        }
        VStack(alignment: .leading, spacing: 4) {
          Text("Kind")
            .font(.caption2)
            .foregroundStyle(.secondary)
          Picker("", selection: $sharedKind) {
            Text("Cardinal").tag(LocalizationPluralKind.cardinal)
            Text("Ordinal").tag(LocalizationPluralKind.ordinal)
          }
          .labelsHidden()
          .pickerStyle(.segmented)
          .frame(width: 200)
        }
      }

      pluralField("One", text: $draft.one, hint: "%1$d item")
      pluralField("Other (required)", text: $draft.other, hint: "%1$d items")

      Button(showAdvanced ? "Hide extra categories" : "Show zero, two, few, many…") {
        showAdvanced.toggle()
      }
      .buttonStyle(.plain)
      .font(.caption)
      .foregroundStyle(AppColors.primaryStart)

      if showAdvanced {
        pluralField("Zero", text: $draft.zero, hint: "Optional")
        pluralField("Two", text: $draft.two, hint: "Optional")
        pluralField("Few", text: $draft.few, hint: "Optional")
        pluralField("Many", text: $draft.many, hint: "Optional")
      }

      Text("Use canonical placeholders (%1$d, %1$s). Exports to ARB, Android <plurals>, or iOS .stringsdict.")
        .font(.caption2)
        .foregroundStyle(.tertiary)
    }
    .padding(12)
    .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColors.cardBorder, lineWidth: 1))
    .onChange(of: sharedArgument) { _, newValue in
      draft.argument = newValue
    }
    .onChange(of: sharedKind) { _, newValue in
      draft.kind = newValue
    }
    .onAppear {
      draft.argument = sharedArgument
      draft.kind = sharedKind
      showAdvanced = !(draft.zero.isEmpty && draft.two.isEmpty && draft.few.isEmpty && draft.many.isEmpty)
    }
  }

  private func pluralField(_ title: String, text: Binding<String>, hint: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title)
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
      TextField(hint, text: text, axis: .vertical)
        .textFieldStyle(.roundedBorder)
        .lineLimit(2...4)
    }
  }
}