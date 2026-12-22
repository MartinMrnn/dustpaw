// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Dustpaw",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Dustpaw", resources: [.embedInCode("cat.html")], swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")]),
        .testTarget(name: "DustpawTests", dependencies: ["Dustpaw"]),
    ]
)
