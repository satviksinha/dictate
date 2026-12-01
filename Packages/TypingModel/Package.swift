// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TypingModel",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "TypingModel", targets: ["TypingModel"])],
    targets: [
        .target(name: "TypingModel", exclude: ["Resources/LICENSE-Unicode.txt"], resources: [.copy("Resources/en.hextm"), .copy("Resources/en.spellings"), .copy("Resources/emoji-index-en.txt")]),
        .testTarget(name: "TypingModelTests", dependencies: ["TypingModel"]),
    ]
)
