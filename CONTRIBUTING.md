# Contributing to Unlagged

Thanks for helping. Bug reports, ideas, translations, design and code all count.

## Before you start

- **Small fix?** Open a pull request.
- **New feature?** Open an issue first, so nobody builds something that can't be merged.
- **Want an idea?** See the [roadmap](ROADMAP.md) or issues marked **good first issue**.

## Set up

You need macOS 13 or later and Xcode.

```
git clone https://github.com/YOUR-NAME/unlagged.git
cd unlagged
bash dev.sh
```

`dev.sh` rebuilds and tests whenever you save, and writes the result to `build.log`.

## Where things are

| Folder | What's inside |
|---|---|
| `Sources/UnlaggedCore` | Scanning, checking and removing. No interface code |
| `Sources/Unlagged` | The app's screens |
| `Tests/UnlaggedCoreTests` | Tests, which run in throwaway folders |

## Safety rules

This app removes people's files, so these rules come first.

1. **Use the Trash.** Permanent deletion needs a strong reason and a clear warning.
2. **Go through `SafetyGuard`.** Never call a delete or move function anywhere else.
3. **Match exact names.** Never guess that a file is safe because its name looks similar.
4. **Leave risky things unticked.** People choose them on purpose.
5. **Test what must not be removed**, as well as what should be.
6. **Never test on real files.** Use a temporary folder.
7. **Stay offline** unless the person asked for something that needs the internet.

## Pull requests

1. Make a branch from `main`.
2. Keep each pull request to one change.
3. Add or update tests, then run `swift test`.
4. Say what changed and how you checked it. Add a screenshot for interface changes.

Two checks run on every pull request, and both must pass:

| Check | What it does |
|---|---|
| **mac** | Builds the app and runs every test |
| **Rule check (bash)** | Looks for secrets, conflict leftovers, and code that removes files, goes online or starts programs outside the approved places |

Run the rule check yourself first:

```
bash .github/scripts/x-precommit.sh --ci origin/main
```

The rules are in [.claude/rules.md](.claude/rules.md). If one seems wrong, say so in your pull request. Checks use the rules on `main`, so changing them in your branch won't affect your own result.

AI tools are welcome. You're still responsible for the code: read it, test it, and say so in the commit, for example `Co-Authored-By: Claude <noreply@anthropic.com>`.

The maintainer, [@snad1](https://github.com/snad1), reviews and merges pull requests.

## Using other people's code

Unlagged is GPL-3.0. Only add code under a compatible licence, keep its copyright notice, and list it in [CREDITS.md](CREDITS.md). Don't copy code, artwork or text from paid or closed apps, and don't submit code taken from decompiling them.

By contributing, you agree that your work is released under the GPL-3.0.
