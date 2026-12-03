// swift-tools-version: 5.9
import PackageDescription

// The same production domain model is testable on macOS without an iOS runtime.
let package = Package(
    name: "PhotoOrganizeCore",
    defaultLocalization: "en",
    platforms: [.iOS("18.0"), .macOS(.v14)],
    products: [.library(name: "PhotoOrganizeCore", targets: ["PhotoOrganize"])],
    targets: [
        .target(name: "PhotoOrganize", path: "PhotoOrganize/Domain", resources: [.process("Localization"), .process("Geography")]),
        .testTarget(name: "PhotoOrganizeCoreTests", dependencies: ["PhotoOrganize"], path: "PhotoOrganizeTests", resources: [.process("Fixtures")])
    ]
)
