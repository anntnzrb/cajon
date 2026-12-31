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
            name: "CajonProtocol",
            dependencies: ["CajonCore"],
            swiftSettings: strict
        ),
        .target(
            name: "CajonClient",
            dependencies: ["CajonProtocol"],
            swiftSettings: strict
        ),
        .target(
            name: "CajonMac",
            dependencies: ["CajonCore", "CajonProtocol", "MacPrivate"],
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),
        .executableTarget(
            name: "cajon",
            dependencies: ["CajonClient", "CajonCore", "CajonMac", "CajonProtocol"],
            swiftSettings: strict + [.defaultIsolation(MainActor.self)],
            // Nothing loads the program as a library. Without the other names, it is 4% smaller.
            linkerSettings: [
                .unsafeFlags(
                    ["-Xlinker", "-exported_symbol", "-Xlinker", "_main"],
                    .when(configuration: .release))
            ]
        ),
        .testTarget(
            name: "CajonCoreTests",
            dependencies: ["CajonCore"],
            swiftSettings: strict
        ),
        .testTarget(
            name: "CajonProtocolTests",
            dependencies: ["CajonCore", "CajonProtocol"],
            swiftSettings: strict
        ),
        .testTarget(
            name: "CajonClientTests",
            dependencies: ["CajonClient", "CajonCore", "CajonProtocol"],
            swiftSettings: strict
        ),
        .executableTarget(
            name: "bench",
            dependencies: ["CajonCore"],
            path: "Bench",
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),
        .target(name: "VirtualDisplay", path: "Tests/VirtualDisplay"),
        .executableTarget(
            name: "window-tests",
            dependencies: ["CajonCore", "CajonMac", "CajonProtocol", "VirtualDisplay"],
            path: "Tests/WindowTests",
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "CajonMacTests",
            dependencies: ["CajonCore", "CajonMac", "CajonProtocol"],
            swiftSettings: strict + [.defaultIsolation(MainActor.self)]
        ),
    ]
)
