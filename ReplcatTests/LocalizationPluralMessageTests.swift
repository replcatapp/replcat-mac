import XCTest
@testable import Replcat

final class LocalizationPluralMessageTests: XCTestCase {
  func testParsesPlainString() throws {
    let result = LocalizationPluralMessage.parseStoredValue("Hello")
    XCTAssertEqual(result, .success(.plain("Hello")))
  }

  func testParsesValidPluralEnvelope() throws {
    let json = """
    {"plural":{"argument":"count","kind":"cardinal","forms":{"one":"%1$d item","other":"%1$d items"}}}
    """
    let result = LocalizationPluralMessage.parseStoredValue(json)
    guard case .success(.plural(let message)) = result else {
      return XCTFail("Expected plural")
    }
    XCTAssertEqual(message.argument, "count")
    XCTAssertEqual(message.kind, .cardinal)
    XCTAssertEqual(message.forms[.one], "%1$d item")
    XCTAssertEqual(message.forms[.other], "%1$d items")
  }

  func testRejectsMissingOther() {
    let json = """
    {"plural":{"argument":"count","kind":"cardinal","forms":{"one":"%1$d item"}}}
    """
    let result = LocalizationPluralMessage.parseStoredValue(json)
    XCTAssertEqual(result, .failure(.missingOtherCategory))
  }

  func testRoundTripEncode() throws {
    let message = LocalizationPluralMessage(
      argument: "count",
      kind: .cardinal,
      forms: [.one: "%1$d item", .other: "%1$d items"]
    )
    guard case .success = message.validate() else {
      return XCTFail("Expected valid plural")
    }
    let encoded = try message.encodeToStorageJSON()
    guard case .success(.plural(let decoded)) = LocalizationPluralMessage.parseStoredValue(encoded) else {
      return XCTFail("Expected round-trip plural")
    }
    XCTAssertEqual(decoded, message)
  }

  func testJsonObjectWithoutPluralStaysPlain() {
    let json = "{\"title\":\"Hi\"}"
    XCTAssertEqual(
      LocalizationPluralMessage.parseStoredValue(json),
      .success(.plain(json))
    )
  }
}