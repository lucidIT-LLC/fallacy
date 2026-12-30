# Fallacy — HOSS packet and profile graduation

Fallacy.app edits game configs and Wine registry keys. It does not run a shell, and it does not ship Wine, CrossOver, or Game Porting Toolkit binaries.

## What the app does

| Capability | Where |
|---|---|
| Live Apple Silicon, Metal, IOKit EDID, and controller telemetry | `Fallacy.app` |
| Pure-Swift Mach-O OS28 audit | `Fallacy.app` |
| Typed config/registry patching and SHA-256 rollback | `Fallacy.app` |
| Typed `--mcp` stdio server, including any-game settings tools | `Fallacy.app --mcp` |
| On-device Apple Intelligence descriptions and Tune Chat | `Fallacy.app`, only when Apple Intelligence is available |

## What this app does not do

Bundle surgery, dyld interposers, Wine runtime migration, and `codesign` checks are not in this app. Export a read-only `HossDiagnosticPacket` JSON if you need to hand those measurements to a later tool.

## Profile graduation

When a verified config fix is worth keeping:

1. Export the `ProfileRecipe` JSON from Workbench or `profile_preview`.
2. Encode enum bounds and paired-key rules in `ProfileValidator.swift`.
3. Add temporary-fixture apply and rollback tests. Do not read or write live user game files in tests.
4. Confirm `swift test` and an unsandboxed `xcodebuild` pass.
