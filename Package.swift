// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "oh-my-repos",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "oh-my-repos",
            dependencies: ["OhMyReposKit"],
            path: "Sources/OhMyRepos"
        ),
        .target(
            name: "OhMyReposKit",
            path: "Sources/OhMyReposKit"
        ),
        .testTarget(
            name: "OhMyReposKitTests",
            dependencies: ["OhMyReposKit"],
            path: "Tests/OhMyReposKitTests"
        )
    ]
)
