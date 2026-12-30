// swift-tools-version: 6.3
import Foundation
import PackageDescription

let coreOnly = ProcessInfo.processInfo.environment["CHECKIN_CORE_ONLY"] == "1"

var products: [Product] = [.library(name: "GarageCore", targets: ["GarageCore"])]
var targets: [Target] = [
    .target(
        name: "GarageCore",
        dependencies: [
            .product(name: "DADGBrand", package: "dadg-brand"),
            .product(name: "DADGID", package: "dadg-id-swift"),
            .product(name: "CoreXLSX", package: "CoreXLSX"),
            .product(name: "SwiftCSV", package: "SwiftCSV"),
            .product(name: "KeychainAccess", package: "KeychainAccess"),
            .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            .product(name: "Defaults", package: "Defaults"),
            .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
            .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
        ],
        plugins: [
            .plugin(name: "OpenAPIGenerator", package: "swift-openapi-generator"),
        ]
    ),
    .testTarget(name: "GarageCoreTests", dependencies: ["GarageCore"]),
]
if !coreOnly {
    products.append(.executable(name: "CheckIn", targets: ["CheckIn"]))
    targets.append(.executableTarget(
        name: "CheckIn",
        dependencies: [
            "GarageCore",
            .product(name: "Defaults", package: "Defaults"),
            .product(name: "Sparkle", package: "Sparkle", condition: .when(platforms: [.macOS])),
        ],
        resources: [.process("Media")]
    ))
}

let package = Package(
    name: "CheckIn",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: products,
    dependencies: [
        .package(url: "https://github.com/dadg-tech/dadg-brand.git", from: "0.1.0"),
        .package(url: "https://github.com/dadg-tech/dadg-id-swift.git", from: "0.1.0"),
        .package(url: "https://github.com/CoreOffice/CoreXLSX.git", from: "0.14.2"),
        .package(url: "https://github.com/swiftcsv/SwiftCSV.git", from: "0.10.0"),
        .package(url: "https://github.com/kishikawakatsumi/KeychainAccess.git", from: "4.2.2"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.16"),
        .package(url: "https://github.com/sindresorhus/Defaults.git", from: "8.2.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle.git", from: "2.11.2"),
        .package(url: "https://github.com/apple/swift-openapi-generator.git", from: "1.14.4"),
        .package(url: "https://github.com/apple/swift-openapi-runtime.git", from: "1.13.4"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession.git", from: "1.4.0"),
    ],
    targets: targets
)
