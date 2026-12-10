// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ax18-tool",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "AX18Control", targets: ["AX18Control"]),
        .executable(name: "ax18", targets: ["ax18"]),
    ],
    targets: [
        // Pure protocol, key tables, action syntax and profile model. No IOKit, no I/O.
        .target(name: "AX18Core"),
        // IOKit HID transport: find/open the device, send reports, query, watch plug/unplug.
        .target(
            name: "AX18HID",
            dependencies: ["AX18Core"],
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        // SwiftUI app (design 1b "Holograma").
        .executableTarget(name: "AX18Control", dependencies: ["AX18Core", "AX18HID"]),
        // Command-line companion: info / dump / write.
        .executableTarget(name: "ax18", dependencies: ["AX18Core", "AX18HID"]),
        // Self-checks for AX18Core. The Command Line Tools ship neither XCTest nor the
        // swift-testing macro plugin, so the checks run as a plain executable.
        .executableTarget(name: "ax18-checks", dependencies: ["AX18Core"]),
    ]
)
