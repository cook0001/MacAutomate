# Desktop Automation & Accessibility Risk Disclaimer

MacAutomate executes desktop workflows, shell actions, filesystem operations, and simulated UI input using macOS Accessibility and Automation permissions.

## 1. Operational Risk

Automated scripts and UI workflows can interact with live applications, modify or delete files, send messages, or trigger irreversible system actions if a window focus changes, UI layout shifts, or a script contains logic errors.

## 2. User Responsibility

- Review and test Robin scripts and workflows on non-critical data before running them against production files or sensitive applications.
- Never run untrusted workflow files obtained from third parties without inspecting every action.
- You assume full responsibility for all actions performed by workflows executed through MacAutomate.

## 3. Non-Affiliation & Trademarks

Apple and macOS are trademarks of Apple Inc. Microsoft and Power Automate are trademarks of Microsoft Corporation. MacAutomate is an independent project and is not affiliated with or endorsed by Apple Inc. or Microsoft Corporation.

## 4. No Warranty

MacAutomate is provided "as is" under [LICENSE](LICENSE) (CPAL-1.0) or an executed Commercial License, without warranty of any kind.
