// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DarkMatter",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "DarkMatter", targets: ["DarkMatter"]),
        .library(name: "DarkMatterKit", targets: ["DarkMatterKit"]),
        .executable(name: "DarkMatterTestRunner", targets: ["DarkMatterTestRunner"])
    ],
    targets: [
        .target(name: "DarkMatterKit", path: "Sources/DarkMatterKit"),
        .executableTarget(
            name: "DarkMatter",
            dependencies: ["DarkMatterKit"],
            path: "Sources/DarkMatter",
            resources: [.copy("Resources")]
        ),
        .executableTarget(
            name: "DarkMatterTestRunner",
            dependencies: ["DarkMatterKit"],
            path: "Tests/TestRunner"
        )
    ]
)
