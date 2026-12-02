// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "QuestStudio",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "QuestStudio", path: "Sources/QuestStudio")
    ]
)
