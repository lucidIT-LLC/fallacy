---
name: fallacy-was-triage
description: Drive Fallacy's local --mcp tools for evidence-first Apple Silicon game tuning, OS28 Zero-Rosetta auditing, and SHA-256 rollback safety.
---

# Was Game-Tuning Skill (`fallacy-was-triage`)

Use this skill when tuning ported Windows games (CrossOver / GPTK / D3DMetal / Hadron) or native Mac games with Fallacy connected over local stdio MCP (`Fallacy.app/Contents/MacOS/Fallacy --mcp`).

## Operating Rules

1. **Measure before changing anything.** Start with `hardware_snapshot` and `library_scan` (or `rosetta_audit`).
2. **Never guess CVars or bypass engine guardrails.**
   - **RDR2 (`rdr2`):** `anisotropicFiltering` is strictly `0..4` (`4 = 16x AF`); `dlssIndex=0` must pair with `dlssQuality=5`; keep `ssdoResolution` at Low or Medium; disable `msaa` under D3DMetal.
   - **KCD I (`kcd1`):** CryEngine 3 VRAM wraparound is addressed with init-time `user.cfg`; do not emit `WINEMSYNC=1` on Hadron `inproc_sync` runtimes.
   - **DualSense Bluetooth (`054C:0CE6`):** Wine/CrossOver XInput uses `Services\winebus` (`Enable SDL=1`, `Map Controllers=1`, `DisableHidraw=1`) in `system.reg`.
3. **Preview before apply.**
   - Call `game_inspect` and `profile_preview` first.
   - Do not write Mac App Store container paths under `~/Library/Containers`.
   - Every `profile_apply` runs `ProcessGuard`, writes a SHA-256 `BackupStore` snapshot, and returns a `snapshotID`.
4. **Do not attempt bundle surgery from this app.** If a problem needs `.app` relinking, dyld inserts, or Wine runtime migration, export the HOSS packet and say that work is outside Fallacy.app.

## Tool Playbook

1. `hardware_snapshot`
2. `library_scan`
3. `rosetta_audit`
4. `game_inspect`
5. `profile_preview`
6. `profile_apply`
7. `backup_list`
8. `backup_rollback`
9. `settings_locate`
10. `settings_read`
11. `settings_preview`
12. `settings_apply`

Use the settings tools for installed games outside the five curated profiles. Stay inside recognized game settings files. Preview first, then apply only after the player wants the change.
