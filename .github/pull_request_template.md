## Summary & Root Cause

Describe the problem being solved, the underlying root cause, and what this PR changes.

## Execution, Keychain & Entitlements Impact

List which invariants this change touches (for example: Keychain secret redaction, parameterized `?` SQLite bindings, AES-256-GCM/HMAC crypto, `RobinScriptCodec` round-trip fidelity, `FlowValidator`, zero external SwiftPM dependencies, or `Resources/Info.plist` / `PowerAutomate.entitlements`) and confirm they remain intact.

## Verification

Check every command you ran locally and summarize the real output:

- [ ] `zsh -n scripts/build-app.sh`
- [ ] `plutil -lint Resources/Info.plist Resources/PowerAutomate.entitlements`
- [ ] `swift test`
- [ ] `swift build -c release --arch arm64 --arch x86_64` + `macautomate-cli validate/run Examples/EndToEndSelfTest.padflow`
- [ ] `python3 .github/scripts/check_agent_policy.py --root .`
- [ ] `python3 -I -W error .github/scripts/test_check_agent_policy.py -v`

**Not verified locally:** (Explicitly state what could not be verified, such as interactive Accessibility/Screen Recording UI flows or notarization.)

## AI Assistance Disclosure

State honestly whether an AI coding agent was used to draft, analyze, or modify any part of this PR. If yes, note which parts it assisted with and confirm that you reviewed and understand every changed line.

## Pre-Merge Checklist

- [ ] Root-cause fix only, zero external SwiftPM dependencies added, and Keychain/SQLite/crypto invariants intact.
- [ ] `AGENTS.md`, `CLAUDE.md`, `.github/copilot-instructions.md`, and `.github/CODEOWNERS` are intact.
- [ ] Unit tests under `Tests/PowerAutomateCoreTests/` were added or updated for behavioral changes.
