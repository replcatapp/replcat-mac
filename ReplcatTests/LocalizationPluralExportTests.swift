import XCTest
@testable import Replcat

final class LocalizationPluralExportTests: XCTestCase {
  func testIcuMessageUsesArgumentName() {
    let message = LocalizationPluralMessage(
      argument: "count",
      kind: .cardinal,
      forms: [.one: "%1$d item", .other: "%1$d items"]
    )
    let icu = LocalizationPluralExport.icuMessage(message)
    XCTAssertEqual(icu, "{count, plural, one{{count} item} other{{count} items}}")
  }

  func testOrdinalUsesSelectOrdinal() {
    let message = LocalizationPluralMessage(
      argument: "n",
      kind: .ordinal,
      forms: [.other: "%1$dth"]
    )
    XCTAssertTrue(LocalizationPluralExport.icuMessage(message).contains("selectordinal"))
  }
}