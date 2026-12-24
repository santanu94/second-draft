// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SecondDraft",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SecondDraft", targets: ["SecondDraft"]),
        .executable(name: "SecondDraftMCP", targets: ["SecondDraftMCP"])
    ],
    targets: [
        .target(name: "SecondDraftControl"),
        .executableTarget(name: "SecondDraft", dependencies: ["SecondDraftControl"]),
        .executableTarget(name: "SecondDraftMCP", dependencies: ["SecondDraftControl"])
    ]
)
