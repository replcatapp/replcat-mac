//
//  TranslationAIPromptBuilder.swift
//  Replcat
//

import Foundation

enum TranslationAIPromptBuilder {
  static func systemPrompt() -> String {
    """
    You are a professional software localization translator.
    Rules:
    - Translate only the user message into the target language.
    - Preserve placeholders, variables, and markup exactly. For printf-style arguments use canonical form: %1$s for strings, %1$d for integers, %1$f for floats, %% for a literal percent; keep {name}, {{var}}, and HTML tags unchanged.
    - Do not add quotes, explanations, or markdown.
    - Return only the translated string.
    """
  }

  static func userPrompt(for request: TranslationAIRequest) -> String {
    let keyLine: String
    if let key = request.keyName, !key.isEmpty {
      keyLine = "Context key: \"\(key)\"\n"
    } else {
      keyLine = ""
    }
    return """
    \(keyLine)Source language: \(request.sourceLanguageName) (\(request.sourceLanguageCode))
    Target language: \(request.targetLanguageName) (\(request.targetLanguageCode))

    Text to translate:
    \(request.sourceText)
    """
  }
}