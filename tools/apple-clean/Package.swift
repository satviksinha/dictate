// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-clean",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "../../Packages/DictationCore")],
    targets: [.executableTarget(name: "apple-clean", dependencies: ["DictationCore"])],
    swiftLanguageModes: [.v5]
)
