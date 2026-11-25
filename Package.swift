// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "oh-my-repos",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "oh-my-repos",
            path: "Sources/OhMyRepos"
        )
    ]
)
