import XCTest
@testable import Replcat

final class LocalizationFormatPlaceholderTests: XCTestCase {

  private func canonical(
    _ value: String,
    hint: LocalizationFormatPlaceholderSourceHint = .unknown
  ) throws -> String {
    switch LocalizationFormatPlaceholder.canonicalize(value, assuming: hint) {
    case .success(let text):
      return text
    case .failure(let error):
      throw error
    }
  }

  func testPlainTextAndCurlyTemplatesUnchanged() throws {
    XCTAssertEqual(try canonical("Hello"), "Hello")
    XCTAssertEqual(try canonical("Welcome, {name}!"), "Welcome, {name}!")
    XCTAssertEqual(try canonical("{{count}} items"), "{{count}} items")
  }

  func testPercentLiteral() throws {
    XCTAssertEqual(try canonical("100%% complete"), "100%% complete")
  }

  func testLonePercentNotAtEndIsLiteral() throws {
    XCTAssertEqual(try canonical("Up to 50% off"), "Up to 50% off")
  }

  func testEndsWithIncompletePercentThrows() {
    XCTAssertThrowsError(try canonical("Discount 50%")) { error in
      XCTAssertEqual(error as? LocalizationFormatPlaceholderError, .incompleteSpecifier)
    }
  }

  func testAndroidPositionalAlreadyCanonical() throws {
    XCTAssertEqual(try canonical("%1$s"), "%1$s")
    XCTAssertEqual(try canonical("%2$s %1$s"), "%2$s %1$s")
    XCTAssertEqual(try canonical("%1$d new"), "%1$d new")
  }

  func testAppleObjectSpecifiersCanonicalizeToStringForm() throws {
    XCTAssertEqual(try canonical("%1$@"), "%1$s")
    XCTAssertEqual(try canonical("%@"), "%s")
    XCTAssertEqual(
      try canonical("%2$@ ordered %1$@", hint: .appleStrings),
      "%2$s ordered %1$s"
    )
  }

  func testIntegerAndDoubleLetters() throws {
    XCTAssertEqual(try canonical("%i items"), "%d items")
    XCTAssertEqual(try canonical("%1$f"), "%1$f")
  }

  func testCanonicalizeIsIdempotent() throws {
    let samples = [
      "%1$s",
      "%1$@",
      "%2$s %1$s",
      "%1$d — %2$s",
      "100%%",
    ]
    for sample in samples {
      let once = try canonical(sample)
      let twice = try canonical(once)
      XCTAssertEqual(twice, once, sample)
    }
  }

  func testMultiplePlaceholdersAndLiteralsInOneString() throws {
    XCTAssertEqual(try canonical("%1$d %3$s %2$s"), "%1$d %3$s %2$s")
    XCTAssertEqual(try canonical("100%% off"), "100%% off")
    XCTAssertEqual(
      try LocalizationFormatPlaceholder.render("%1$d %3$s %2$s", for: .strings).get(),
      "%1$d %3$@ %2$@"
    )
  }

  func testUnsupportedPositionalSpecifierThrows() {
    XCTAssertThrowsError(try canonical("%1$x")) { error in
      guard case .unsupportedSpecifier(let token) = error as? LocalizationFormatPlaceholderError else {
        XCTFail("Unexpected error")
        return
      }
      XCTAssertEqual(token, "%1$x")
    }
  }

  func testRenderUsesObjectSpecifierOnAppleStringsOnly() throws {
    let stored = "%2$s ordered %1$d"
    XCTAssertEqual(
      try LocalizationFormatPlaceholder.render(stored, for: .xml).get(),
      "%2$s ordered %1$d"
    )
    XCTAssertEqual(
      try LocalizationFormatPlaceholder.render(stored, for: .json).get(),
      "%2$s ordered %1$d"
    )
    XCTAssertEqual(
      try LocalizationFormatPlaceholder.render(stored, for: .strings).get(),
      "%2$@ ordered %1$d"
    )
  }

  func testRenderNormalizesAppleSyntaxBeforeEmittingAndroid() throws {
    XCTAssertEqual(
      try LocalizationFormatPlaceholder.render("%1$@", for: .xml).get(),
      "%1$s"
    )
    XCTAssertEqual(
      try LocalizationFormatPlaceholder.render("%1$@", for: .strings).get(),
      "%1$@"
    )
  }

  func testParseSegmentsRoundTripForCanonical() throws {
    let value = "%2$s bought %1$d"
    let segments = try LocalizationFormatPlaceholder.parse(value).get()
    guard case .specifier(let first) = segments[0] else { return XCTFail() }
    XCTAssertEqual(first.position, 2)
    XCTAssertEqual(first.kind, .string)
    XCTAssertEqual(try canonical(value), value)
  }
}