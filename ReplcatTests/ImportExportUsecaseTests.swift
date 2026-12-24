import XCTest
@testable import Replcat

final class ImportExportUsecaseTests: XCTestCase {
  private var stack: InMemoryCoreDataStack!
  private var repo: WSTranslationRepoImpl!

  override func setUpWithError() throws {
    stack = try InMemoryCoreDataStack()
    let context = stack.makeContext()
    repo = WSTranslationRepoImpl(
      localKeySource: WSTranslationKeyLocalDataSource(context: context),
      localGroupSource: WSTranslationGroupLocalDataSource(context: context),
      localValueSource: WSTranslationValueLocalDataSource(context: context)
    )
  }

  override func tearDown() {
    repo = nil
    stack = nil
  }

  func testAvailableFormatsAndSuggestedFileNamesArePlatformAware() {
    XCTAssertEqual(TranslationExportFormat.available(for: SupportedPlatforms.ANDROID.id), [.xml, .json])
    XCTAssertEqual(TranslationExportFormat.available(for: SupportedPlatforms.IOS.id), [.strings, .json])
    XCTAssertEqual(TranslationExportFormat.available(for: SupportedPlatforms.REACT.id), [.json])
    XCTAssertEqual(TranslationExportFormat.json.suggestedFileName(platformId: SupportedPlatforms.REACT.id, lang: "fr", isDefaultLang: false), "fr.json")
    XCTAssertEqual(TranslationExportFormat.strings.suggestedFileName(platformId: SupportedPlatforms.IOS.id, lang: "en", isDefaultLang: true), "Localizable.strings")
    XCTAssertEqual(TranslationExportFormat.xml.suggestedFileName(platformId: SupportedPlatforms.ANDROID.id, lang: "fr", isDefaultLang: false), "strings-fr.xml")
  }

  func testExportUsesNestedJSONAndAppOverride() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "iOS", workspaceId: workspace, platform: SupportedPlatforms.IOS.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let group = try await repo.addGroup(workspaceId: workspace, name: "profile", parentId: root.id)
    let key = try await repo.addTranslation(key: "title", groupId: group.id, workspaceId: workspace, excludedApps: [])
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: "Title", translatedBy: "test", appId: nil)
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: "Profile", translatedBy: "test", appId: app.id)

    let json = try await ExportAppTranslationsUsecase(repo: repo).export(workspaceId: workspace, appId: app.id, lang: "en", format: .json)
    XCTAssertTrue(json.contains("\"profile\""))
    XCTAssertTrue(json.contains("Profile"))
    XCTAssertFalse(json.contains("Title"))
  }

  func testExportMapsSharedPlaceholdersPerPlatform() async throws {
    let workspace = UUID()
    let android = try await repoApp(
      name: "Android",
      workspaceId: workspace,
      platform: SupportedPlatforms.ANDROID.id
    )
    let ios = try await repoApp(name: "iOS", workspaceId: workspace, platform: SupportedPlatforms.IOS.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "orders", groupId: root.id, workspaceId: workspace, excludedApps: [])
    _ = try await repo.upsertValue(
      keyId: key.id,
      lang: "en",
      value: "%2$s ordered %1$d",
      translatedBy: "test",
      appId: nil
    )

    let xml = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: android.id,
      lang: "en",
      format: .xml
    )
    XCTAssertTrue(xml.contains("%2$s ordered %1$d"))
    XCTAssertFalse(xml.contains("%@"))

    let strings = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: ios.id,
      lang: "en",
      format: .strings
    )
    XCTAssertTrue(strings.contains("%2$@ ordered %1$d"))
    XCTAssertFalse(strings.contains("%2$s"))
  }

  func testJSONExportKeepsParentStringAndNestedKeys() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "Web", workspaceId: workspace, platform: SupportedPlatforms.REACT.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let group = try await repo.addGroup(workspaceId: workspace, name: "delete", parentId: root.id)
    let parent = try await repo.addTranslation(key: "delete", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let child = try await repo.addTranslation(key: "account", groupId: group.id, workspaceId: workspace, excludedApps: [])
    _ = try await repo.upsertValue(keyId: parent.id, lang: "en", value: "Delete", translatedBy: "test", appId: nil)
    _ = try await repo.upsertValue(keyId: child.id, lang: "en", value: "Delete account", translatedBy: "test", appId: nil)

    let json = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: app.id,
      lang: "en",
      format: .json
    )
    let data = Data(json.utf8)
    let rootObject = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let delete = try XCTUnwrap(rootObject["delete"] as? [String: Any])
    XCTAssertEqual(delete[""] as? String, "Delete")
    XCTAssertEqual(delete["account"] as? String, "Delete account")

    let importer = ImportAppTranslationsUsecase(
      repo: repo,
      valueUsecase: TranslationValueUsecase(repo: repo),
      listAppsUsecase: ListWorkspaceAppsUsecase(repo: WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext())))
    )
    let plan = try await importer.prepare(
      workspaceId: workspace,
      lang: "en",
      defaultLang: "en",
      format: .json,
      content: json
    )
    let byPath = Dictionary(uniqueKeysWithValues: plan.rows.map { ($0.id, $0) })
    XCTAssertEqual(byPath["delete"]?.keyId, parent.id)
    XCTAssertEqual(byPath["delete"]?.importedValue, "Delete")
    XCTAssertEqual(byPath["delete.account"]?.keyId, child.id)
    XCTAssertEqual(byPath["delete.account"]?.importedValue, "Delete account")
  }

  func testExportOmitsExcludedKeysAndMissingValues() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "Android", workspaceId: workspace, platform: SupportedPlatforms.ANDROID.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let excluded = try await repo.addTranslation(key: "excluded", groupId: root.id, workspaceId: workspace, excludedApps: [app.id])
    let missing = try await repo.addTranslation(key: "missing", groupId: root.id, workspaceId: workspace, excludedApps: [])
    _ = try await repo.upsertValue(keyId: excluded.id, lang: "en", value: "Hidden", translatedBy: "test", appId: nil)
    _ = try await repo.upsertValue(keyId: missing.id, lang: "fr", value: "Manquant", translatedBy: "test", appId: nil)

    let xml = try await ExportAppTranslationsUsecase(repo: repo).export(workspaceId: workspace, appId: app.id, lang: "en", format: .xml)
    XCTAssertFalse(xml.contains("excluded"))
    XCTAssertFalse(xml.contains("missing"))
    XCTAssertTrue(xml.contains("<resources>"))
  }

  func testImportPreservesValuesInOtherLanguages() async throws {
    let workspace = UUID()
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "title", groupId: root.id, workspaceId: workspace, excludedApps: [])
    _ = try await repoApp(name: "iOS", workspaceId: workspace, platform: "ios")
    _ = try await repo.upsertValue(keyId: key.id, lang: "de", value: "Titel", translatedBy: "test", appId: nil)

    let importer = ImportAppTranslationsUsecase(
      repo: repo,
      valueUsecase: TranslationValueUsecase(repo: repo),
      listAppsUsecase: ListWorkspaceAppsUsecase(repo: WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext())))
    )
    let plan = try await importer.prepare(
      workspaceId: workspace,
      lang: "en",
      defaultLang: "en",
      format: .json,
      content: #"{"title":"Title"}"#
    )
    _ = try await importer.apply(plan)

    let values = try await repo.fetchValues(forKeyIds: [key.id])
    XCTAssertEqual(values.count, 2)
    XCTAssertEqual(values.first(where: { $0.lang == "de" })?.value, "Titel")
    XCTAssertEqual(values.first(where: { $0.lang == "en" })?.value, "Title")
  }

  func testImportRejectsEmptyAndMalformedFiles() async throws {
    let workspace = UUID()
    let importer = ImportAppTranslationsUsecase(
      repo: repo,
      valueUsecase: TranslationValueUsecase(repo: repo),
      listAppsUsecase: ListWorkspaceAppsUsecase(repo: WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext())))
    )
    do {
      _ = try await importer.prepare(workspaceId: workspace, lang: "en", format: .json, content: "{}")
      XCTFail("Expected empty-file error")
    } catch let error as AppTranslationImportError {
      guard case .emptyFile = error else { XCTFail("Unexpected import error"); return }
    }
    do {
      _ = try await importer.prepare(workspaceId: workspace, lang: "en", format: .json, content: "not-json")
      XCTFail("Expected invalid-file error")
    } catch let error as AppTranslationImportError {
      guard case .invalidFile = error else { XCTFail("Unexpected import error"); return }
    }
  }

  private func repoApp(name: String, workspaceId: UUID, platform: String) async throws -> WSAppDTO {
    let apps = WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext()))
    return try await apps.create(name: name, description: "Test app", workspaceId: workspaceId, appPlatformId: platform)
  }
}
