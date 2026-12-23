// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SecondDraft",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "SecondDraft", targets: ["SecondDraft"])],
    targets: [
        .executableTarget(name: "SecondDraft", path: "Sources/SecondDraft")
    ]
)
