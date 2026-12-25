//
//  ReplcatTermsPreferencesTests.swift
//  ReplcatTests
//

import XCTest
@testable import Replcat

final class ReplcatTermsPreferencesTests: XCTestCase {
  private var isolated: TestDefaults!

  override func setUp() {
    super.setUp()
    isolated = TestDefaults()
    ReplcatTermsPreferences.userDefaults = isolated.defaults
  }

  override func tearDown() {
    ReplcatTermsPreferences.userDefaults = .standard
    isolated = nil
    super.tearDown()
  }

  func testNotAcceptedByDefault() {
    XCTAssertFalse(ReplcatTermsPreferences.hasAcceptedCurrentTerms)
  }

  func testAcceptCurrentVersion() {
    ReplcatTermsPreferences.acceptCurrentTerms()
    XCTAssertEqual(ReplcatTermsPreferences.acceptedVersion, ReplcatTerms.currentVersion)
    XCTAssertTrue(ReplcatTermsPreferences.hasAcceptedCurrentTerms)
  }

  func testMigratesLegacyMimikAcceptanceKey() {
    isolated.defaults.set(ReplcatTerms.currentVersion, forKey: "mimik.legal.acceptedTermsVersion")
    XCTAssertTrue(ReplcatTermsPreferences.hasAcceptedCurrentTerms)
    XCTAssertEqual(
      isolated.defaults.string(forKey: ReplcatTermsPreferences.acceptedVersionUserDefaultsKey),
      ReplcatTerms.currentVersion
    )
    XCTAssertNil(isolated.defaults.string(forKey: "mimik.legal.acceptedTermsVersion"))
  }
}