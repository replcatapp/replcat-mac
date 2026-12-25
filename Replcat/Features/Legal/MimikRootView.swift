//
//  ReplcatRootView.swift
//  Replcat
//

import SwiftUI

struct ReplcatRootView: View {
  @EnvironmentObject var router: AppNavigationRouter
  @AppStorage(ReplcatTermsPreferences.acceptedVersionUserDefaultsKey)
  private var acceptedTermsVersion = ""

  private var termsAccepted: Bool {
    ReplcatTermsPreferences.migrateLegacyAcceptanceIfNeeded()
    return acceptedTermsVersion == ReplcatTerms.currentVersion
  }

  var body: some View {
    Group {
      if termsAccepted {
        AppNavigationView()
          .replcatIssueReporting()
      } else {
        TermsOfUseScreen {
          // `acceptCurrentTerms()` updates `@AppStorage` and shows the main UI.
        }
      }
    }
  }
}