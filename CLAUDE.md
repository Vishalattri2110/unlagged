# Unlagged

A free Mac app that shows what is filling or slowing a Mac and clears it safely. Swift and SwiftUI, macOS 13 or later, no third-party code, GPL-3.0. Maintained by @snad1.

This app removes people's files, so a wrong match costs someone their data. Read `.claude/rules.md` and `CONTRIBUTING.md` before changing code.

## Layout

| Folder | What's inside |
|---|---|
| `Sources/UnlaggedCore` | Scanning, checking and removing. No interface code |
| `Sources/Unlagged` | The app's screens |
| `Sources/UnlaggedCLI` | Read-only command line tool |
| `Tests/UnlaggedCoreTests` | Tests, which run in throwaway folders |

## Commands

```
bash build.sh                                         # build Unlagged.app
swift test                                            # run every test
bash .github/scripts/x-precommit.sh --ci origin/main  # rule check for this branch
```

## Always

- Remove files only through `Remover`. Never weaken `SafetyGuard` to make a test pass.
- Test what must not be removed, as well as what should be.
- Use temporary folders in tests, never real files.
- Say what failed or was skipped, not only what worked.
- Run the tests and the rule check before saying a change is done. If you couldn't run them, say so.
- End commits you helped write with `Co-Authored-By: Claude <noreply@anthropic.com>`.

## Never

- Go online, except in `Updates.swift` when the person asks.
- Copy code, artwork or wording from closed apps.
- Commit private paths, email addresses or file names.
