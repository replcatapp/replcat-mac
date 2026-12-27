//
//  EditTranslationsViewModel.swift
//  Replcat
//
//  Created by Fayaz Mohammad on 17/10/26.
//

import Foundation

@Observable
class EditTranslationsViewModel {
  private let getWorkspaceUsecase: GetWorkspaceUsecase
  private let langUsecase: AddLanguageUsecase
  private let valueUsecase: TranslationValueUsecase
  private let listAppsUsecase: ListWorkspaceAppsUsecase
  private let aiTranslationUsecase: AITranslationUsecase
  private let translationRepo: WSTranslationRepo

  init(
    getWorkspaceUsecase: GetWorkspaceUsecase,
    langUsecase: AddLanguageUsecase,
    valueUsecase: TranslationValueUsecase,
    listAppsUsecase: ListWorkspaceAppsUsecase,
    aiTranslationUsecase: AITranslationUsecase,
    translationRepo: WSTranslationRepo
  ) {
    self.getWorkspaceUsecase = getWorkspaceUsecase
    self.langUsecase = langUsecase
    self.valueUsecase = valueUsecase
    self.listAppsUsecase = listAppsUsecase
    self.aiTranslationUsecase = aiTranslationUsecase
    self.translationRepo = translationRepo
  }

  var languages: ViewState<[WSLangDTO]> = .loading()
  var workspaceApps: ViewState<[WSAppDTO]> = .loading()
  var defaultLang: String = ""
  private var values: [String: String] = [:]
  private var pluralDrafts: [String: TranslationPluralDraft] = [:]

  /// When true, each language is stored as plural JSON instead of plain text.
  var isPluralKey: Bool = false
  var pluralArgument: String = "count"
  var pluralKind: LocalizationPluralKind = .cardinal
  var pluralSaveError: String?
  var exportPathSegments: [String] = []

  /// appId -> lang code -> override text. A lang code present here (even
  /// as "") means that app is customized for that language; absent means
  /// it falls back to `values`, the shared default.
  private var overrideValues: [UUID: [String: String]] = [:]

  /// The (appId, lang) overrides that existed when this screen loaded -
  /// used on save() to tell "still customized" apart from "customized
  /// before, reset back to default during this edit", since the latter
  /// needs an explicit delete rather than just skipping an upsert.
  private var originalOverrideKeys: Set<OverrideKey> = []

  var saveResult: ViewState<String> = .idle()
  var aiTranslateResult: ViewState<String> = .idle()

  @Published @ObservationIgnored var saveEvent: ViewEvent<AddTranslationEvents> = .none()

  struct OverrideKey: Hashable {
    let appId: UUID
    let lang: String
  }

  func value(for code: String) -> String {
    values[code] ?? ""
  }

  func setValue(_ value: String, for code: String) {
    values[code] = value
  }

  func pluralDraft(for code: String) -> TranslationPluralDraft {
    pluralDrafts[code] ?? TranslationPluralDraft()
  }

  func setPluralDraft(_ draft: TranslationPluralDraft, for code: String) {
    var updated = draft
    updated.argument = pluralArgument
    updated.kind = pluralKind
    pluralDrafts[code] = updated
  }

  func setIsPluralKey(_ enabled: Bool) {
    guard let langs = languages.data else {
      isPluralKey = enabled
      return
    }
    if enabled, !isPluralKey {
      for lang in langs {
        let seed = values[lang.code] ?? ""
        pluralDrafts[lang.code] = TranslationPluralDraft(plainText: seed)
      }
      pluralArgument = "count"
      pluralKind = .cardinal
    } else if !enabled, isPluralKey {
      for lang in langs {
        let draft = pluralDrafts[lang.code] ?? TranslationPluralDraft()
        let fallback = draft.other.isEmpty ? draft.one : draft.other
        values[lang.code] = fallback
      }
      pluralDrafts = [:]
    }
    isPluralKey = enabled
    pluralSaveError = nil
  }

  /// nil means this app isn't customized for this language - it falls
  /// back to the shared default shown by `value(for:)`.
  func overrideValue(appId: UUID, lang code: String) -> String? {
    overrideValues[appId]?[code]
  }

  func isCustomized(appId: UUID, lang code: String) -> Bool {
    overrideValues[appId]?[code] != nil
  }

  func hasAnyOverride(appId: UUID) -> Bool {
    !(overrideValues[appId]?.isEmpty ?? true)
  }

  /// Starts customizing this app+language, seeded with the current shared
  /// default as a starting point to edit from.
  func startCustomizing(appId: UUID, lang code: String) {
    overrideValues[appId, default: [:]][code] = value(for: code)
  }

  func setOverrideValue(_ value: String, appId: UUID, lang code: String) {
    overrideValues[appId, default: [:]][code] = value
  }

  /// Drops the override, reverting this app+language back to the shared
  /// default. If it was never persisted, this is simply forgotten; if it
  /// was, save() deletes the underlying row.
  func resetToDefault(appId: UUID, lang code: String) {
    overrideValues[appId]?[code] = nil
  }

  /// Unsaved text as it would be written on save (for export preview).
  func storedValueForPreview(lang code: String) -> String {
    if isPluralKey {
      var draft = pluralDraft(for: code)
      draft.argument = pluralArgument
      draft.kind = pluralKind
      return (try? draft.encodeToStoredValue()) ?? ""
    }
    return values[code] ?? ""
  }

  func load(workspaceId: UUID, key: TranslationKeyDTO) {
    let keyId = key.id
    languages = .loading()
    workspaceApps = .loading()
    Task {
      do {
        async let workspaceTask = getWorkspaceUsecase.get(id: workspaceId)
        async let addedLangsTask = langUsecase.getAddedLanguages(workspaceId: workspaceId)
        async let existingValuesTask = valueUsecase.getValues(forKeyId: keyId)
        async let appsTask = listAppsUsecase.list(workspaceId: workspaceId)
        async let groupsTask = translationRepo.fetchAllGroups(workspaceId: workspaceId)

        let (workspace, addedLangs, existingValues, apps, groups) = try await (
          workspaceTask, addedLangsTask, existingValuesTask, appsTask, groupsTask
        )
        let groupsById = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        let pathSegments = AppTranslationPathing.fullPath(for: key, groupsById: groupsById)

        let activeLangs = addedLangs.values
          .filter { $0.active }
          .sorted { lhs, rhs in
            if lhs.code == workspace.defLang { return true }
            if rhs.code == workspace.defLang { return false }
            return lhs.name < rhs.name
          }

        var initialValues: [String: String] = [:]
        var initialOverrides: [UUID: [String: String]] = [:]
        var initialOverrideKeys: Set<OverrideKey> = []

        var detectedPlural = false
        var sharedArgument = "count"
        var sharedKind = LocalizationPluralKind.cardinal
        var initialPluralDrafts: [String: TranslationPluralDraft] = [:]

        for value in existingValues {
          if let appId = value.appId {
            initialOverrides[appId, default: [:]][value.lang] = value.value
            initialOverrideKeys.insert(OverrideKey(appId: appId, lang: value.lang))
          } else {
            initialValues[value.lang] = value.value
            if let draft = TranslationPluralDraft.fromStoredValue(value.value) {
              detectedPlural = true
              initialPluralDrafts[value.lang] = draft
              sharedArgument = draft.argument
              sharedKind = draft.kind
            }
          }
        }

        if detectedPlural {
          for lang in activeLangs where initialPluralDrafts[lang.code] == nil {
            initialPluralDrafts[lang.code] = TranslationPluralDraft(
              plainText: initialValues[lang.code] ?? ""
            )
          }
        }

        await MainActor.run {
          self.defaultLang = workspace.defLang
          self.values = initialValues
          self.isPluralKey = detectedPlural
          self.pluralDrafts = initialPluralDrafts
          self.pluralArgument = sharedArgument
          self.pluralKind = sharedKind
          self.overrideValues = initialOverrides
          self.originalOverrideKeys = initialOverrideKeys
          self.languages = .success(data: activeLangs)
          self.workspaceApps = .success(data: apps)
          self.exportPathSegments = pathSegments
        }
      } catch {
        await MainActor.run {
          self.languages = .failure(error: "Failed to load languages for this workspace")
          self.workspaceApps = .failure(error: "Failed to load this workspace's apps")
        }
      }
    }
  }

  func translateWithAI(
    workspaceId: UUID,
    keyName: String,
    mode: AITranslationFillMode
  ) {
    guard let langs = languages.data else { return }
    let source: String
    if isPluralKey {
      let draft = pluralDrafts[defaultLang] ?? TranslationPluralDraft()
      source = draft.other.trimmingCharacters(in: .whitespacesAndNewlines)
    } else {
      source = values[defaultLang]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    guard !source.isEmpty else {
      aiTranslateResult = .failure(error: TranslationAIError.emptySourceText.localizedDescription)
      return
    }
    aiTranslateResult = .loading()
    Task {
      do {
        let proposed = try await aiTranslationUsecase.proposeForKey(
          workspaceId: workspaceId,
          keyName: keyName,
          defaultLangCode: defaultLang,
          sourceText: source,
          existingValuesByLang: values,
          mode: mode
        )
        await MainActor.run {
          for lang in langs where lang.code != defaultLang {
            if let text = proposed[lang.code] {
              values[lang.code] = text
            }
          }
          let count = proposed.count
          aiTranslateResult = count > 0
            ? .success(data: "Filled \(count) language(s). Review and Save.")
            : .success(data: "Nothing to translate for the chosen mode.")
        }
      } catch {
        await MainActor.run {
          aiTranslateResult = .failure(
            error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
          )
        }
      }
    }
  }

  func save(keyId: UUID) {
    guard let langs = languages.data else { return }
    pluralSaveError = nil
    if isPluralKey {
      for lang in langs {
        var draft = pluralDraft(for: lang.code)
        draft.argument = pluralArgument
        draft.kind = pluralKind
        if let error = draft.validationError {
          pluralSaveError = "\(lang.name): \(error)"
          return
        }
      }
    }
    saveResult = .loading()
    Task {
      do {
        for lang in langs {
          let value: String
          if isPluralKey {
            var draft = pluralDraft(for: lang.code)
            draft.argument = pluralArgument
            draft.kind = pluralKind
            value = try draft.encodeToStoredValue()
          } else {
            value = values[lang.code] ?? ""
          }
          _ = try await valueUsecase.save(keyId: keyId, lang: lang.code, value: value)
        }

        // Per-app overrides: persist everything currently marked
        // customized, then remove any override that existed when this
        // screen loaded but was reset back to the default during this
        // edit (resetToDefault only clears local state - the underlying
        // row needs an explicit delete).
        for (appId, langValues) in overrideValues {
          for (langCode, value) in langValues {
            _ = try await valueUsecase.save(keyId: keyId, lang: langCode, value: value, appId: appId)
          }
        }
        for key in originalOverrideKeys where overrideValues[key.appId]?[key.lang] == nil {
          try await valueUsecase.removeOverride(keyId: keyId, lang: key.lang, appId: key.appId)
        }

        await MainActor.run {
          saveResult = .idle()
          saveEvent = .push(.saved)
        }
      } catch {
        await MainActor.run {
          saveResult = .failure(error: "Failed to save translations. Please try again.")
        }
      }
    }
  }
}
