// swift-tools-version: 5.9
import PackageDescription

// NEXT Offerwall Mediation for Flutter, iOS side.
// The core (NextOfferwall.xcframework) is built by this repository's CI from the same commit; it is not edited by hand.
let package = Package(
    name: "next_offerwall",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "next-offerwall", targets: ["next_offerwall"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "next_offerwall",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                "NextOfferwall",
            ]
        ),
        .binaryTarget(name: "NextOfferwall", path: "Frameworks/NextOfferwall.xcframework"),
    ]
)
