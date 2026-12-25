import XCTest
@testable import Replcat

final class AppTranslationExportTests: XCTestCase {
  func testXMLRejectsSanitizedNameCollision() {
    let entries: [(path: [String], value: String)] = [
      (["settings", "account-name"], "A"),
      (["settings", "account_name"], "B"),
    ]

    XCTAssertThrowsError(try ExportAppTranslationsUsecase.validate(entries: entries, format: .xml)) {
      XCTAssertEqual($0 as? AppTranslationExportError,
                     .conflictingPath("settings › account_name"))
    }
  }

  func testJSONAllowsStringAndNestedKeysOnTheSamePath() {
    let entries: [(path: [String], value: String)] = [
      (["settings"], "A"),
      (["settings", "title"], "B"),
    ]

    XCTAssertNoThrow(try ExportAppTranslationsUsecase.validate(entries: entries, format: .json))
  }

  func testExportedKeyMatchesFormat() {
    let path = ["settings", "account-name"]
    XCTAssertEqual(
      ExportAppTranslationsUsecase.exportedKey(for: path, format: .xml),
      "settings_account_name"
    )
    XCTAssertEqual(
      ExportAppTranslationsUsecase.exportedKey(for: path, format: .strings),
      "settings.account-name"
    )
    XCTAssertEqual(
      ExportAppTranslationsUsecase.exportedKey(for: path, format: .json),
      "settings.account-name"
    )
    XCTAssertEqual(
      ExportAppTranslationsUsecase.exportedKey(for: path, format: .arb),
      "settings_account_name"
    )
  }

  func testStringsRejectsDuplicateKey() {
    let entries: [(path: [String], value: String)] = [
      (["account\"name"], "A"),
      (["account\"name"], "B"),
    ]

    XCTAssertThrowsError(try ExportAppTranslationsUsecase.validate(entries: entries, format: .strings))
  }
}
