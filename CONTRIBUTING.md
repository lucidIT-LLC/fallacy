# Contributing a game profile

Fallacy profiles are schema-checked configs with tests. A profile is ready when a temporary fixture can apply it and restore the original bytes.

## Steps

1. Play or inspect the game on Apple Silicon and record the config path.
2. Confirm the file is text Fallacy can parse (XML, LSX, MXML, JSON, CFG, INI, or Wine `.reg`).
3. Add the profile to `Sources/FallacyKit/Tuning/WorkbenchModels.swift`.
4. Add hard engine limits to `Sources/FallacyKit/Tuning/ProfileValidator.swift`.
5. Add tests in `Tests/FallacyKitTests/` that:
   - accept a valid fixture
   - reject a known bad value
   - apply, then roll back, and check SHA-256 identity
6. In the pull request, list the Mac, macOS version, and game build you tested. Do not attach copyrighted game assets or another person’s files.

## What not to add

- Wine, CrossOver, GPTK, or game binaries
- Real user home paths, emails, or device IDs
- Claims that a game is supported if it has no profile and no test

Any-game Tune Chat can still read a text settings file without a curated profile. A curated profile is for guarded knobs, presets, and fixture-backed recommendations.
