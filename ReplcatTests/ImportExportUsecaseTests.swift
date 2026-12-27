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
    XCTAssertEqual(TranslationExportFormat.available(for: SupportedPlatforms.IOS.id), [.strings, .stringsdict, .json])
    XCTAssertEqual(TranslationExportFormat.available(for: SupportedPlatforms.REACT.id), [.json])
    XCTAssertEqual(TranslationExportFormat.available(for: SupportedPlatforms.FLUTTER.id), [.arb])
    XCTAssertEqual(TranslationExportFormat.json.suggestedFileName(platformId: SupportedPlatforms.REACT.id, lang: "fr", isDefaultLang: false), "fr.json")
    XCTAssertEqual(TranslationExportFormat.arb.suggestedFileName(platformId: SupportedPlatforms.FLUTTER.id, lang: "en", isDefaultLang: true), "app_en.arb")
    XCTAssertEqual(TranslationExportFormat.strings.suggestedFileName(platformId: SupportedPlatforms.IOS.id, lang: "en", isDefaultLang: true), "Localizable.strings")
    XCTAssertEqual(TranslationExportFormat.xml.suggestedFileName(platformId: SupportedPlatforms.ANDROID.id, lang: "fr", isDefaultLang: false), "strings-fr.xml")
  }

  func testImportARBICUPluralRoundTrip() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "Flutter", workspaceId: workspace, platform: SupportedPlatforms.FLUTTER.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "items", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let original = try LocalizationPluralMessage(
      argument: "count",
      kind: .cardinal,
      forms: [.one: "%1$d item", .other: "%1$d items"]
    ).encodeToStorageJSON()
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: original, translatedBy: "test", appId: nil)

    let arb = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: app.id,
      lang: "en",
      format: .arb
    )
    let importer = ImportAppTranslationsUsecase(
      repo: repo,
      valueUsecase: TranslationValueUsecase(repo: repo),
      listAppsUsecase: ListWorkspaceAppsUsecase(repo: WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext())))
    )
    let plan = try await importer.prepare(
      workspaceId: workspace,
      lang: "en",
      defaultLang: "en",
      format: .arb,
      content: arb
    )
    XCTAssertEqual(plan.rows.count, 1)
    guard case .success(.plural(let imported)) = LocalizationPluralMessage.parseStoredValue(plan.rows[0].importedValue) else {
      return XCTFail("Expected imported plural JSON")
    }
    XCTAssertEqual(imported.forms[.one], "%1$d item")
    XCTAssertEqual(imported.forms[.other], "%1$d items")
  }

  func testImportAndroidPluralsXML() async throws {
    let workspace = UUID()
    _ = try await repoApp(name: "Android", workspaceId: workspace, platform: SupportedPlatforms.ANDROID.id)
    let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <resources>
      <plurals name="inbox">
        <item quantity="one">%d message</item>
        <item quantity="other">%d messages</item>
      </plurals>
    </resources>
    """
    let importer = ImportAppTranslationsUsecase(
      repo: repo,
      valueUsecase: TranslationValueUsecase(repo: repo),
      listAppsUsecase: ListWorkspaceAppsUsecase(repo: WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext())))
    )
    let plan = try await importer.prepare(
      workspaceId: workspace,
      lang: "en",
      format: .xml,
      content: xml
    )
    XCTAssertEqual(plan.rows.count, 1)
    guard case .success(.plural(let message)) = LocalizationPluralMessage.parseStoredValue(plan.rows[0].importedValue) else {
      return XCTFail("Expected plural from XML")
    }
    XCTAssertEqual(message.forms[.other], "%d messages")
  }

  func testImportStringsDictRoundTrip() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "iOS", workspaceId: workspace, platform: SupportedPlatforms.IOS.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "items", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let stored = try LocalizationPluralMessage(
      argument: "count",
      kind: .cardinal,
      forms: [.one: "%1$d item", .other: "%1$d items"]
    ).encodeToStorageJSON()
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: stored, translatedBy: "test", appId: nil)

    let exported = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: app.id,
      lang: "en",
      format: .stringsdict
    )
    let importer = ImportAppTranslationsUsecase(
      repo: repo,
      valueUsecase: TranslationValueUsecase(repo: repo),
      listAppsUsecase: ListWorkspaceAppsUsecase(repo: WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext())))
    )
    let plan = try await importer.prepare(
      workspaceId: workspace,
      lang: "en",
      defaultLang: "en",
      format: .stringsdict,
      content: exported
    )
    guard case .success(.plural(let imported)) = LocalizationPluralMessage.parseStoredValue(plan.rows[0].importedValue) else {
      return XCTFail("Expected plural from stringsdict import")
    }
    XCTAssertEqual(imported.forms[.other], "%1$d items")
  }

  func testImportARBMatchesWorkspaceKeys() async throws {
    let workspace = UUID()
    _ = try await repoApp(name: "Flutter", workspaceId: workspace, platform: SupportedPlatforms.FLUTTER.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let group = try await repo.addGroup(workspaceId: workspace, name: "profile", parentId: root.id)
    let key = try await repo.addTranslation(key: "title", groupId: group.id, workspaceId: workspace, excludedApps: [])
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: "Local", translatedBy: "test", appId: nil)

    let arb = """
    {
      "@@locale": "en",
      "profile_title": "Imported"
    }
    """
    let importer = ImportAppTranslationsUsecase(
      repo: repo,
      valueUsecase: TranslationValueUsecase(repo: repo),
      listAppsUsecase: ListWorkspaceAppsUsecase(repo: WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext())))
    )
    let plan = try await importer.prepare(
      workspaceId: workspace,
      lang: "en",
      defaultLang: "en",
      format: .arb,
      content: arb
    )
    XCTAssertEqual(plan.rows.count, 1)
    XCTAssertEqual(plan.rows[0].importedValue, "Imported")
    XCTAssertEqual(plan.rows[0].keyId, key.id)
  }

  func testExportFlutterARBFlattensKeysAndSetsLocale() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "Flutter", workspaceId: workspace, platform: SupportedPlatforms.FLUTTER.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let group = try await repo.addGroup(workspaceId: workspace, name: "profile", parentId: root.id)
    let key = try await repo.addTranslation(key: "title", groupId: group.id, workspaceId: workspace, excludedApps: [])
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: "Hello", translatedBy: "test", appId: nil)

    let arb = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: app.id,
      lang: "en",
      format: .arb
    )
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(arb.utf8)) as? [String: Any])
    XCTAssertEqual(object["@@locale"] as? String, "en")
    XCTAssertEqual(object["profile_title"] as? String, "Hello")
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

  func testExportPluralIncludesAllCategoriesInAndroidXML() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "Android", workspaceId: workspace, platform: SupportedPlatforms.ANDROID.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "inbox", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let plural = try LocalizationPluralMessage(
      argument: "count",
      kind: .cardinal,
      forms: [
        .zero: "Empty",
        .one: "%1$d message",
        .few: "%1$d messages",
        .many: "%1$d messages",
        .other: "%1$d messages"
      ]
    ).encodeToStorageJSON()
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: plural, translatedBy: "test", appId: nil)

    let xml = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: app.id,
      lang: "en",
      format: .xml
    )
    XCTAssertTrue(xml.contains("quantity=\"zero\""))
    XCTAssertTrue(xml.contains("quantity=\"few\""))
    XCTAssertTrue(xml.contains(">Empty<"))
  }

  func testExportOrdinalPluralUsesSelectOrdinalInARB() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "Flutter", workspaceId: workspace, platform: SupportedPlatforms.FLUTTER.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "place", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let plural = try LocalizationPluralMessage(
      argument: "n",
      kind: .ordinal,
      forms: [.one: "%1$dst", .other: "%1$dth"]
    ).encodeToStorageJSON()
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: plural, translatedBy: "test", appId: nil)

    let arb = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: app.id,
      lang: "en",
      format: .arb
    )
    XCTAssertTrue(arb.contains("selectordinal"))
  }

  func testExportRespectsExcludedAppsForExtensionStyleTarget() async throws {
    let workspace = UUID()
    let main = try await repoApp(name: "Flutter", workspaceId: workspace, platform: SupportedPlatforms.FLUTTER.id)
    let push = try await repoApp(name: "Android push", workspaceId: workspace, platform: SupportedPlatforms.ANDROID.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let notifGroup = try await repo.addGroup(workspaceId: workspace, name: "notifications", parentId: root.id)
    let shared = try await repo.addTranslation(key: "title", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let pushOnly = try await repo.addTranslation(
      key: "new_message",
      groupId: notifGroup.id,
      workspaceId: workspace,
      excludedApps: [main.id]
    )
    _ = try await repo.upsertValue(keyId: shared.id, lang: "en", value: "App", translatedBy: "test", appId: nil)
    _ = try await repo.upsertValue(keyId: pushOnly.id, lang: "en", value: "New message", translatedBy: "test", appId: nil)

    let flutterARB = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: main.id,
      lang: "en",
      format: .arb
    )
    XCTAssertTrue(flutterARB.contains("\"title\""))
    XCTAssertFalse(flutterARB.contains("notifications_new_message"))

    let pushXML = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: push.id,
      lang: "en",
      format: .xml
    )
    XCTAssertTrue(pushXML.contains("notifications_new_message"))
    XCTAssertTrue(pushXML.contains("name=\"title\""))
  }

  func testStringsExportRejectsPluralValue() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "iOS", workspaceId: workspace, platform: SupportedPlatforms.IOS.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "items", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let plural = try LocalizationPluralMessage(
      argument: "count",
      kind: .cardinal,
      forms: [.other: "%1$d items"]
    ).encodeToStorageJSON()
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: plural, translatedBy: "test", appId: nil)

    do {
      _ = try await ExportAppTranslationsUsecase(repo: repo).export(
        workspaceId: workspace,
        appId: app.id,
        lang: "en",
        format: .strings
      )
      XCTFail("Expected .strings export to reject plural storage")
    } catch let error as AppTranslationExportError {
      XCTAssertEqual(error, .unsupportedPluralMessage(keyPath: "items"))
    }
  }

  func testStringsDictExportFailsWhenNoPlurals() async throws {
    let workspace = UUID()
    let app = try await repoApp(name: "iOS", workspaceId: workspace, platform: SupportedPlatforms.IOS.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "title", groupId: root.id, workspaceId: workspace, excludedApps: [])
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: "Hi", translatedBy: "test", appId: nil)

    do {
      _ = try await ExportAppTranslationsUsecase(repo: repo).export(
        workspaceId: workspace,
        appId: app.id,
        lang: "en",
        format: .stringsdict
      )
      XCTFail("Expected empty stringsdict export to fail")
    } catch let error as AppTranslationExportError {
      XCTAssertEqual(error, .noPluralEntriesForStringsDict)
    }
  }

  func testExportPluralToARBAndroidAndStringsDict() async throws {
    let workspace = UUID()
    let flutter = try await repoApp(name: "Flutter", workspaceId: workspace, platform: SupportedPlatforms.FLUTTER.id)
    let android = try await repoApp(name: "Android", workspaceId: workspace, platform: SupportedPlatforms.ANDROID.id)
    let ios = try await repoApp(name: "iOS", workspaceId: workspace, platform: SupportedPlatforms.IOS.id)
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "items", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let plural = try LocalizationPluralMessage(
      argument: "count",
      kind: .cardinal,
      forms: [.one: "%1$d item", .other: "%1$d items"]
    ).encodeToStorageJSON()
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: plural, translatedBy: "test", appId: nil)
    let export = ExportAppTranslationsUsecase(repo: repo)

    let arb = try await export.export(workspaceId: workspace, appId: flutter.id, lang: "en", format: .arb)
    XCTAssertTrue(arb.contains("{count, plural,"))
    XCTAssertTrue(arb.contains("one{"))
    XCTAssertTrue(arb.contains("\"@items\""))

    let xml = try await export.export(workspaceId: workspace, appId: android.id, lang: "en", format: .xml)
    XCTAssertTrue(xml.contains("<plurals name=\"items\">"))
    XCTAssertTrue(xml.contains("quantity=\"one\""))

    let stringsdict = try await export.export(workspaceId: workspace, appId: ios.id, lang: "en", format: .stringsdict)
    XCTAssertTrue(stringsdict.contains("NSStringFormatSpecTypePlural"))
    XCTAssertTrue(stringsdict.contains("<key>items</key>"))
  }

  func testExportFailsWithKeyPathForMalformedPlaceholder() async throws {
    let workspace = UUID()
    let app = try await repoApp(
      name: "Android",
      workspaceId: workspace,
      platform: SupportedPlatforms.ANDROID.id
    )
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "broken", groupId: root.id, workspaceId: workspace, excludedApps: [])
    _ = try await repo.upsertValue(keyId: key.id, lang: "en", value: "Discount 50%", translatedBy: "test", appId: nil)

    do {
      _ = try await ExportAppTranslationsUsecase(repo: repo).export(
        workspaceId: workspace,
        appId: app.id,
        lang: "en",
        format: .xml
      )
      XCTFail("Expected placeholder validation error")
    } catch let error as AppTranslationExportError {
      XCTAssertEqual(
        error,
        .invalidPlaceholder(keyPath: "broken", reason: .incompleteSpecifier)
      )
    }
  }

  func testExportPlaceholderMatrixThroughXML() async throws {
    let workspace = UUID()
    let app = try await repoApp(
      name: "Android",
      workspaceId: workspace,
      platform: SupportedPlatforms.ANDROID.id
    )
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let plain = try await repo.addTranslation(key: "plain", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let multi = try await repo.addTranslation(key: "multi", groupId: root.id, workspaceId: workspace, excludedApps: [])
    let percent = try await repo.addTranslation(key: "percent", groupId: root.id, workspaceId: workspace, excludedApps: [])
    _ = try await repo.upsertValue(keyId: plain.id, lang: "en", value: "Hello", translatedBy: "test", appId: nil)
    _ = try await repo.upsertValue(
      keyId: multi.id,
      lang: "en",
      value: "%1$d %3$s %2$s",
      translatedBy: "test",
      appId: nil
    )
    _ = try await repo.upsertValue(
      keyId: percent.id,
      lang: "en",
      value: "100%% off",
      translatedBy: "test",
      appId: nil
    )

    let xml = try await ExportAppTranslationsUsecase(repo: repo).export(
      workspaceId: workspace,
      appId: app.id,
      lang: "en",
      format: .xml
    )
    XCTAssertTrue(xml.contains(">Hello</string>"))
    XCTAssertTrue(xml.contains("%1$d %3$s %2$s"))
    XCTAssertTrue(xml.contains("100%% off"))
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

  func testImportCanonicalizesAppleStringsPlaceholders() async throws {
    let workspace = UUID()
    let root = try await repo.addDefGroup(workspaceId: workspace)
    let key = try await repo.addTranslation(key: "orders", groupId: root.id, workspaceId: workspace, excludedApps: [])
    _ = try await repoApp(name: "iOS", workspaceId: workspace, platform: SupportedPlatforms.IOS.id)

    let importer = ImportAppTranslationsUsecase(
      repo: repo,
      valueUsecase: TranslationValueUsecase(repo: repo),
      listAppsUsecase: ListWorkspaceAppsUsecase(repo: WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext())))
    )
    let content = #""orders" = "%2$@ ordered %1$d";"#
    let plan = try await importer.prepare(
      workspaceId: workspace,
      lang: "en",
      defaultLang: "en",
      format: .strings,
      content: content
    )
    XCTAssertEqual(plan.rows.first?.importedValue, "%2$s ordered %1$d")

    _ = try await importer.apply(plan)
    let stored = try await repo.fetchValues(forKeyIds: [key.id]).first(where: { $0.lang == "en" })?.value
    XCTAssertEqual(stored, "%2$s ordered %1$d")
  }

  func testImportRejectsMalformedPlaceholderWithKeyPath() async throws {
    let workspace = UUID()
    _ = try await repo.addDefGroup(workspaceId: workspace)
    let importer = ImportAppTranslationsUsecase(
      repo: repo,
      valueUsecase: TranslationValueUsecase(repo: repo),
      listAppsUsecase: ListWorkspaceAppsUsecase(repo: WSAppsRepoImpl(localSource: WSAppsLocalDataSource(context: stack.makeContext())))
    )
    let content = #""greeting" = "Save 50%";"#
    do {
      _ = try await importer.prepare(
        workspaceId: workspace,
        lang: "en",
        format: .strings,
        content: content
      )
      XCTFail("Expected invalid placeholder")
    } catch let error as AppTranslationImportError {
      XCTAssertEqual(
        error,
        .invalidPlaceholder(keyPath: "greeting", reason: .incompleteSpecifier)
      )
    }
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
