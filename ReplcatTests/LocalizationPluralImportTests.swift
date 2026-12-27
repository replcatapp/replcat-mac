import XCTest
@testable import Replcat

final class LocalizationPluralImportTests: XCTestCase {
  func testImportsICUPluralToStorageJSON() throws {
    let icu = "{count, plural, one{{count} item} other{{count} items}}"
    let json = try LocalizationPluralImport.storageJSON(fromICU: icu, placeholderType: "int")
    guard case .success(.plural(let message)) = LocalizationPluralMessage.parseStoredValue(json) else {
      return XCTFail("Expected plural storage")
    }
    XCTAssertEqual(message.forms[.one], "%1$d item")
    XCTAssertEqual(message.forms[.other], "%1$d items")
  }

  func testImportsExactZeroSelector() throws {
    let icu = "{count, plural, =0{none} other{{count} items}}"
    let json = try LocalizationPluralImport.storageJSON(fromICU: icu, placeholderType: "int")
    guard case .success(.plural(let message)) = LocalizationPluralMessage.parseStoredValue(json) else {
      return XCTFail("Expected plural storage")
    }
    XCTAssertEqual(message.forms[.zero], "none")
  }
}