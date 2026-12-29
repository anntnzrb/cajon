// swift-tools-version: 6.4
import PackageDescription

let strict: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
    .strictMemorySafety(),
    .enableUpcomingFeature("ApproachableConcurrency"),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "cajon",
    platforms: [.macOS(.v27)],
    products: [
        .executable(name: "cajon", targets: ["cajon"])
    ],
    targets: [
        .target(name: "CajonCore", swiftSettings: strict),
        .target(name: "MacPrivate"),
        .target(
            name: "CajonMac",
            dependencies: ["CajonCore", "MacPrivate"],
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),
        .executableTarget(
            name: "cajon",
            dependencies: ["CajonMac"],
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "CajonCoreTests",
            dependencies: ["CajonCore"],
            swiftSettings: strict
        ),
        .executableTarget(
            name: "bench",
            dependencies: ["CajonCore"],
            path: "Bench",
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),
        .executableTarget(
            name: "window-tests",
            dependencies: ["CajonCore", "CajonMac"],
            path: "Tests/WindowTests",
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "CajonMacTests",
            dependencies: ["CajonCore", "CajonMac"],
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),
    ]
)
