// swift-tools-version: 6.0
// SPDX-License-Identifier: CPAL-1.0
// Copyright (c) 2026 Daniel Cook (cook0001), d/b/a PatchCraft. All Rights Reserved.
//
// The contents of this file are subject to the Common Public Attribution License
// Version 1.0 (the "License"); you may not use this file except in compliance
// with the License. You may obtain a copy of the License at
// https://opensource.org/license/CPAL-1.0. The License is based on the Mozilla
// Public License Version 1.1 but Sections 14 and 15 have been added to cover use
// of software over a computer network and provide for limited attribution for
// the Original Developer. In addition, Exhibit A has been modified to be
// consistent with Exhibit B.
//
// Software distributed under the License is distributed on an "AS IS" basis,
// WITHOUT WARRANTY OF ANY KIND, either express or implied. See the License for
// the specific language governing rights and limitations under the License.
//
// The Original Code is MacAutomate.
// The Initial Developer of the Original Code is Daniel Cook (cook0001).
// Commercial dual-licensing is available at https://patchcraft.dev/licensing/.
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
