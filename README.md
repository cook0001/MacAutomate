# MacAutomate

Native macOS desktop workflow automation application and CLI written in Swift and SwiftUI, modeled on Power Automate Desktop's numbered-action designer, `%Variable%` expression language, and Robin script format.

Documentation and signed releases: [macauto.patchcraft.dev](https://macauto.patchcraft.dev/)

## Architecture

- **PowerAutomateCore (`Sources/PowerAutomateCore`)**: Flow data model, `%Variable%` expression evaluator (`PADValue`, `PADDataTable`, `PADDataRow`, collection/table literals, slicing, short-circuit boolean operators), typed static validator (`FlowValidator`), step/block execution engine with `On block error` bubbling and debugger stepping, lossless `RobinScriptCodec`, coordinated `FlowStore`, and 284 built-in actions across 31 categories.
- **PowerAutomateApp (`Sources/PowerAutomateApp`)**: Native SwiftUI Console (`My flows`, `Examples`, `Monitor`, `Settings`) and Flow Designer (Actions library, numbered step canvas with multi-select, Robin clipboard copy/paste, collapsible blocks, breakpoints, Find & Replace, live Variables/UI Elements/Images inspector, and live Errors/Execution Logs drawer) plus desktop recorder, element picker, and coordinate picker overlays.
- **PowerAutomateCLI (`Sources/PowerAutomateCLI`)**: Headless CLI (`macautomate-cli`) for validating flows, running `.padflow` or `.robin` files with typed inputs and JSON output, exporting Robin scripts, managing Keychain credentials, and running the background LaunchAgent trigger daemon.

## Capabilities

- **UI, Screen & Browser Automation**: macOS Accessibility (`AXUIElement`) selector resolution with dynamic `%Variable%` attributes and fallback selectors, template image matching, Apple Vision OCR and barcode scanning, `WKWebView` and Safari/Chrome browser automation (popups, downloads, shadow DOM/same-origin iframes, multi-column paginated extraction).
- **Files, Data & Spreadsheets**: File, folder, CSV, XML/XPath, ZIP/Unzip, non-destructive `.xlsx` editing (preserving existing styles, column widths, and merged cells), SQLite with parameterized `?` bindings and `Begin`/`Commit`/`Rollback` transactions, and PDFKit text/page/image actions with password unlocking.
- **System, Scripting & macOS Integrations**: Persistent interactive `/bin/zsh` terminal sessions, shell/AppleScript/JavaScriptCore/Python execution, Keychain credential vault, AES-256-GCM and SHA/HMAC cryptography, HTTP/SFTP/IMAP/SMTP, EventKit Calendars and Reminders, Spotlight (`mdfind`), Speech transcription, and LaunchAgent triggers.

## Requirements

- macOS 15 (Sequoia) or later on Apple Silicon (`arm64`) or Intel (`x86_64`).
- Xcode / Swift 6 toolchain to build from source (zero external SwiftPM package dependencies).
- Standard macOS privacy permissions as needed per flow: Accessibility, Screen Recording, Automation (Apple Events), Input Monitoring, and Calendars/Reminders.

## Build and Test

Run the test suite:

```zsh
swift test
```

Build a local debug `.app` bundle:

```zsh
./scripts/build-app.sh debug
open dist/MacAutomate.app
```

Build a universal (`arm64` + `x86_64`) Developer ID signed, notarized, and stapled `.app`, `.dmg`, and `.zip`:

```zsh
./scripts/build-app.sh --release-dist --profile <notarytool-profile>
```

## CLI Usage

Validate and run the included end-to-end verification flow ([Examples/EndToEndSelfTest.padflow](Examples/EndToEndSelfTest.padflow)):

```zsh
dist/MacAutomate.app/Contents/MacOS/macautomate-cli validate Examples/EndToEndSelfTest.padflow
dist/MacAutomate.app/Contents/MacOS/macautomate-cli run Examples/EndToEndSelfTest.padflow --input RunLabel=Local --json
```

Other commands:

```zsh
macautomate-cli list
macautomate-cli actions [query]
macautomate-cli robin <flow-name-or-path>
macautomate-cli trigger-daemon
```

## Support

If MacAutomate is useful in your workflow, you can support the project on [GitHub Sponsors](https://github.com/sponsors/cook0001) or [Ko-fi](https://ko-fi.com/patchcraft).

## License

MacAutomate is dual-licensed:

- **Open Source (CPAL-1.0):** Licensed under the [Common Public Attribution License Version 1.0 (CPAL-1.0)](LICENSE). Distributions and External Deployments (including network services) of Covered Code or Modifications must make corresponding Source Code available under CPAL-1.0, preserve Exhibit A notices, and display Exhibit B attribution (`Powered by MacAutomate (PatchCraft)`, `Copyright (c) 2026 Daniel Cook (cook0001). All Rights Reserved.`, `https://github.com/cook0001/MacAutomate`).
- **Commercial License:** Closed-source forks, white-labeling, OEM bundling, and attribution waivers are available under a Commercial License from Daniel Cook (d/b/a PatchCraft). See [COMMERCIAL-LICENSE.md](COMMERCIAL-LICENSE.md) and [patchcraft.dev/licensing/](https://patchcraft.dev/licensing/).

See [NOTICE](NOTICE) (including 17 U.S.C. § 1202 Copyright Management Information notice), [TRADEMARKS.md](TRADEMARKS.md), and [DISCLAIMER.md](DISCLAIMER.md) for trademark boundaries and domain-specific safety/operational disclaimers.

MacAutomate is an independent open-source macOS automation project and is not affiliated with or endorsed by Apple Inc. or Microsoft Corporation.
