# CompBar

[Русский](README.md)

CompBar hides app and system icons in the macOS menu bar, saves your layout, and lets you search for hidden menus. Requires **macOS 27 or later on Apple silicon**. The app interface is in Russian.

| App menu search | System icons |
| --- | --- |
| [![Searching app menus](docs/screenshots/search.png)](docs/screenshots/search.png) | [![Managing system icons](docs/screenshots/system.png)](docs/screenshots/system.png) |

## Install

1. Download `CompBar-0.0.1-macos-arm64.zip` from [GitHub Releases](https://github.com/ThePigeonKing/CompBar/releases), unzip it, and move `CompBar.app` to **Applications**.
2. Open CompBar. If macOS blocks the first launch, use **Open Anyway** in **Privacy & Security** if your Mac's policy allows it. The build is ad hoc signed and has not been notarized by Apple. [Apple's instructions](https://support.apple.com/102445)
3. Click **Разрешить доступ** (Grant Access) and enable CompBar under **Device Control and Data Access** or **Accessibility**, depending on your macOS version.

Click the menu bar icon to search. Type an app name and press **Enter** to open its menu. **⌃⌥⌘B** shows all icons and opens CompBar. Right-click the icon to quit.

## Build from source

With Swift 6 and the macOS 27 SDK, run `./scripts/build-app.sh` and move `build/CompBar.app` to **Applications**.

[MIT license](LICENSE)
