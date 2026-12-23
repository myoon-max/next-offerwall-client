// swift-tools-version:5.7
import Foundation
import PackageDescription

// NEXT Offerwall Mediation for iOS.
//
// The package file is at the top of the repository because Swift Package Manager reads it there.
// The iOS code is in ios/.
//
// The test hooks (NextOfferwallInternal) are built only for this repository's own test app:
// when NEXT_OFFERWALL_TESTING is set, or when the file ios/.next-offerwall-testing exists (CI creates it;
// it is never stored in the repository). A normal build, and the XCFramework, never contain them.
let testing = ProcessInfo.processInfo.environment["NEXT_OFFERWALL_TESTING"] != nil
    || FileManager.default.fileExists(atPath: Context.packageDirectory + "/ios/.next-offerwall-testing")

let package = Package(
    name: "NextOfferwall",
    platforms: [.iOS(.v13)],
    products: [
        .library(name: "NextOfferwall", targets: ["NextOfferwall"])
    ],
    targets: [
        .target(
            name: "NextOfferwall",
            path: "ios/Sources/NextOfferwall",
            resources: [.copy("PrivacyInfo.xcprivacy")],
            swiftSettings: testing ? [.define("NEXT_OFFERWALL_TESTING")] : []
        )
    ]
)
