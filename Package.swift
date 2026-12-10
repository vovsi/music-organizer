// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MusicOrganizer",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "MusicOrganizer", targets: ["MusicOrganizer"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sbooth/CXXTagLib", from: "2.1.1"),
    ],
    targets: [
        .target(
            name: "TagBridge",
            dependencies: [.product(name: "taglib", package: "CXXTagLib")]
        ),
        .target(
            name: "OrganizerCore",
            dependencies: ["TagBridge"]
        ),
        .executableTarget(
            name: "MusicOrganizer",
            dependencies: ["OrganizerCore"]
        ),
        .testTarget(
            name: "OrganizerCoreTests",
            dependencies: ["OrganizerCore"]
        ),
    ],
    swiftLanguageVersions: [.v5],
    cxxLanguageStandard: .cxx17
)
