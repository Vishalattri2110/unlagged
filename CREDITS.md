# Credits

Created and maintained by [snad1](https://github.com/snad1), with code written with the help of Claude, an AI model by Anthropic.

## Inside the app

Unlagged includes **no third-party code**. It uses frameworks that come with macOS: SwiftUI, AppKit, Swift Charts, Foundation, CryptoKit, ImageIO, Core Graphics, CoreWLAN, IOKit, Security, ServiceManagement and UserNotifications.

It also uses the copy of [SQLite](https://sqlite.org) that comes with macOS.

## Needed to build it

| Tool | Used for |
|---|---|
| [Swift](https://github.com/swiftlang/swift) and Swift Package Manager | Compiling and testing |
| Xcode or its command-line tools | The macOS SDK and code signing |
| [Git](https://git-scm.com) | Getting the source |

## Optional

| Tool | Used for |
|---|---|
| [ClamAV](https://github.com/Cisco-Talos/clamav) | Virus scan of Downloads, if you've installed it |
| [Homebrew](https://github.com/Homebrew/brew) | An easy way to install ClamAV |

## Related projects

These are separate projects. Unlagged doesn't include their code.

| Project | What it does | Licence | Can we reuse code? |
|---|---|---|---|
| [LuLu](https://github.com/objective-see/LuLu) | Firewall for outgoing connections | GPL-3.0 | Yes, with credit |
| [Pearcleaner](https://github.com/alienator88/Pearcleaner) | App uninstaller | Apache 2.0 with Commons Clause | No, the Commons Clause conflicts with the GPL |

Before adding code from any project, check its current licence and record it here.
