// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TodoDesk",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TodoDesk", targets: ["TodoDesk"]),
    ],
    targets: [
        .executableTarget(name: "TodoDesk", path: "Sources/TodoDesk"),
        .testTarget(name: "TodoDeskTests", dependencies: ["TodoDesk"], path: "Tests/TodoDeskTests"),
    ],
    swiftLanguageModes: [.v5]
)
