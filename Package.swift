// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacAutomate",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "PowerAutomateCore",
            targets: ["PowerAutomateCore"]
        ),
        .executable(
            name: "MacAutomate",
            targets: ["PowerAutomateApp"]
        ),
        .executable(
            name: "macautomate-cli",
            targets: ["PowerAutomateCLI"]
        )
    ],
    targets: [
        .target(
            name: "PowerAutomateCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("EventKit"),
                .linkedFramework("JavaScriptCore"),
                .linkedFramework("PDFKit"),
                .linkedFramework("Security"),
                .linkedFramework("Speech"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("Vision"),
                .linkedFramework("WebKit"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "PowerAutomateApp",
            dependencies: ["PowerAutomateCore"],
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("WebKit")
            ]
        ),
        .executableTarget(
            name: "PowerAutomateCLI",
            dependencies: ["PowerAutomateCore"]
        ),
        .testTarget(
            name: "PowerAutomateCoreTests",
            dependencies: ["PowerAutomateCore"]
        )
    ],
    swiftLanguageModes: [.v5]
)
