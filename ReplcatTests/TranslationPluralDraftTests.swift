import XCTest
@testable import Replcat

final class TranslationPluralDraftTests: XCTestCase {
  func testEncodesRequiredOtherForm() throws {
    var draft = TranslationPluralDraft()
    draft.one = "%1$d item"
    draft.other = "%1$d items"
    let json = try draft.encodeToStoredValue()
    guard case .success(.plural) = LocalizationPluralMessage.parseStoredValue(json) else {
      return XCTFail("Expected plural JSON")
    }
  }
}