// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Sip",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Sip",
            path: "Sources/Sip",
            linkerSettings: [
                .linkedFramework("CoreWLAN"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
