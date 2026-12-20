// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Raskladka",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "raskladka", targets: ["raskladka"]),
    ],
    targets: [
        .target(
            name: "RaskladkaDomain",
            path: "Sources/RaskladkaDomain"
        ),
        .target(
            name: "RaskladkaApplication",
            dependencies: ["RaskladkaDomain"],
            path: "Sources/RaskladkaApplication"
        ),
        .target(
            name: "RaskladkaInfrastructure",
            dependencies: ["RaskladkaApplication", "RaskladkaDomain"],
            path: "Sources/RaskladkaInfrastructure"
        ),
        .executableTarget(
            name: "raskladka",
            dependencies: ["RaskladkaInfrastructure", "RaskladkaApplication", "RaskladkaDomain"],
            path: "Sources/RaskladkaApp",
            swiftSettings: [.define("RASKLADKA_DEVTOOLS", .when(configuration: .debug))]
        ),
        .target(
            name: "RaskladkaTestSupport",
            dependencies: ["RaskladkaDomain"],
            path: "Tests/RaskladkaTestSupport",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "RaskladkaDomainTests",
            dependencies: ["RaskladkaDomain", "RaskladkaTestSupport"],
            path: "Tests/RaskladkaDomainTests"
        ),
        .testTarget(
            name: "RaskladkaApplicationTests",
            dependencies: ["RaskladkaApplication", "RaskladkaDomain", "RaskladkaTestSupport"],
            path: "Tests/RaskladkaApplicationTests"
        ),
        .testTarget(
            name: "RaskladkaInfrastructureTests",
            dependencies: [
                "RaskladkaInfrastructure",
                "RaskladkaApplication",
                "RaskladkaDomain",
                "RaskladkaTestSupport",
            ],
            path: "Tests/RaskladkaInfrastructureTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
