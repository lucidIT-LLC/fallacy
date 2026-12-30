# Fallacy

Fallacy is a Mac app for Apple Silicon. It reads your Mac and display, finds game settings files, and lets you change those settings after writing a backup.

Built by Jimmy Walker, from o-MATIC™.

Fallacy is free and open source under the MIT license.

## What it does

- Reads Apple Silicon chip, memory, and GPU details.
- Reads the current display resolution, refresh rate, and HDR information when macOS exposes it.
- Looks for readable settings files for installed games, not only the five curated profiles.
- Shows a proposed change, the reason for it, and the file diff before writing.
- Writes a SHA-256 backup before each change and can restore that backup.
- Can apply a DualSense Wine/CrossOver controller mapping and CrossOver bottle hygiene keys when those files are present.
- Includes a local `--mcp` server so a chat client can use the same tools.
- Optional on-device Apple Intelligence. Tune Chat can propose settings changes. If Apple Intelligence is unavailable, chat stays off and the Workbench still works.

Fallacy does not install games, Wine, CrossOver, or Apple’s Game Porting Toolkit. It does not ship those binaries.

## Supported games

These profiles are in the app and covered by automated fixture tests:

| Profile | Game | Config Fallacy edits |
|---|---|---|
| `rdr2` | Red Dead Redemption 2 (ported Windows build) | `system.xml` |
| `kcd1` | Kingdom Come: Deliverance (ported Windows build) | `user.cfg` and related CryEngine files |
| `bg3-mac` | Baldur’s Gate 3 (native Mac) | `graphicSettings.lsx` |
| `cyberpunk-mac` | Cyberpunk 2077 (native Mac, Steam or GOG) | `UserSettings.json` |
| `nms-mac` | No Man’s Sky (native Mac) | `TKGRAPHICSSETTINGS.MXML` |

Red Dead Redemption 2 and Kingdom Come: Deliverance were checked live on a Mac Studio. Baldur’s Gate 3, Cyberpunk 2077, and No Man’s Sky have fixture tests. That is not a claim that every Mac, GPU, display, or game build has been tested.

Any other installed game can still be tuned when Fallacy can read a text settings file such as XML, CFG, JSON, INI, or a Wine registry file. If Fallacy cannot find that file, it asks you to point at it. If the settings are binary or encrypted, Fallacy says so and does not guess.

Mac App Store copies of games that live in `~/Library/Containers` are treated as read-only.

## Tune Chat

Tune Chat uses Apple Intelligence on this Mac. No extra model download is required.

1. Open Tune Chat and pick a game. If a game is missing, use Add a Game.
2. Ask for a goal, such as “make this run smoother” or “make it look better,” or name a setting.
3. Review the proposed changes in plain language.
4. Approve to write a backup and apply, or dismiss to leave the file alone.
5. Ask a follow-up such as “a bit less.” Switching games starts a fresh chat.
6. Use Undo or Snapshots to restore the previous file.

Apple Intelligence only proposes keys it recognizes. Fallacy then checks that each key already exists and that the new value has a sane type and range. The rest of the file stays as it is.

If Apple Intelligence is unavailable, Tune Chat is unavailable. The five curated profiles and hand tuning keep working.

## Requirements

- Apple Silicon Mac
- macOS 27 or later
- Xcode 27 or later, if you build from source

Building from source does not need an Apple Developer team ID.

## Install from source

If you have access to this repository:

```bash
git clone https://github.com/lucidIT-LLC/fallacy.git
cd fallacy
swift test
xcodebuild -project App/Fallacy.xcodeproj -scheme Fallacy -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build build
```

The built app is `build/Build/Products/Release/Fallacy.app`. Copy that app to `/Applications` if you want it there.

## First run

1. Open Fallacy.
2. It scans common folders such as CrossOver Bottles, Application Support game prefixes, Steam, GOG, Larian Studios, CD Projekt Red, Hello Games, My Games, Wine homes such as `~/.wine` and `~/.metalsharp`, mounted volumes that are not the boot or backup disk, `~/Applications`, and `/Applications`.
3. If a game lives somewhere else, use **Add Library Folder**.
4. Open Workbench for a curated profile, review the diff, then **Backup & Apply**.
5. Or open Tune Chat and ask for a change.
6. Use Snapshots to roll a change back.

macOS may ask for access to Documents or other protected folders. Allow that if you want Fallacy to read those locations.

## MCP setup

Fallacy can run as a local stdio MCP server:

```text
/Applications/Fallacy.app/Contents/MacOS/Fallacy --mcp
```

If you built from source and did not copy the app, use:

```text
build/Build/Products/Release/Fallacy.app/Contents/MacOS/Fallacy --mcp
```

Cursor example (`~/.cursor/mcp.json`):

```json
{
  "mcpServers": {
    "fallacy": {
      "command": "/Applications/Fallacy.app/Contents/MacOS/Fallacy",
      "args": ["--mcp"]
    }
  }
}
```

The tools are `hardware_snapshot`, `library_scan`, `rosetta_audit`, `game_inspect`, `profile_preview`, `profile_apply`, `backup_list`, `backup_rollback`, `settings_locate`, `settings_read`, `settings_preview`, and `settings_apply`. The settings tools stay limited to recognized game settings files, use the same validation, backup, and undo, and cannot write arbitrary files. There is no shell tool.

The in-app **Connect Chat** screen has snippets for Claude, Claude Code, Codex, Cursor, and Grok.

## Contribute a game profile

1. Confirm the game stores graphics settings in a text config Fallacy can already parse, or add a parser.
2. Add the profile in `Sources/FallacyKit/Tuning/WorkbenchModels.swift`.
3. Add engine bounds in `Sources/FallacyKit/Tuning/ProfileValidator.swift`.
4. Add fixture tests under `Tests/FallacyKitTests/` that apply and roll back using temporary files only. Do not commit real user game files.
5. Say which Mac, macOS version, and game build you actually tested.

See `docs/HOSS-AND-PROFILE-GRADUATION.md`.

## License and trademarks

Source code is MIT. Copyright lucidIT LLC. See `LICENSE`.

The Fallacy name and logo are not covered by the MIT license. Forks need their own name.

o-MATIC™ is a trademark of lucidIT LLC.

Game titles and other product names belong to their owners.
