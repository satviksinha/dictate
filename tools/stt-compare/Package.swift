// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "stt-compare",
    platforms: [.macOS("26.0")],
    targets: [.executableTarget(name: "stt-compare")],
    swiftLanguageModes: [.v5]
)
