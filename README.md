# DS WinPortSoft

Run Windows games on your Mac (Apple Silicon or Intel): Steam and any installer, a library with cover art, three graphics engines (D3DMetal, DXMT, DXVK), separate bottles. Free.

[![Latest release](https://img.shields.io/github/v/release/dstudiolabs/ds-winportsoft?label=download&color=C6F43F&labelColor=0E0F12)](https://github.com/dstudiolabs/ds-winportsoft/releases)
[![macOS 14.6+](https://img.shields.io/badge/macOS-14.6%2B-0E0F12)](#macos)
[![License: MIT](https://img.shields.io/badge/license-MIT-0E0F12)](LICENSE)

**Download for macOS:** [DS-WinPortSoft.dmg](https://github.com/dstudiolabs/ds-winportsoft/releases/latest/download/DS-WinPortSoft.dmg) · [all files](https://github.com/dstudiolabs/ds-winportsoft/releases)

<p align="center">
  <img src="docs/en-03-library.png" width="48.0%" alt="DS WinPortSoft — game library" title="DS WinPortSoft — game library">
  <img src="docs/en-05-inspector.png" width="48.0%" alt="DS WinPortSoft — game settings" title="DS WinPortSoft — game settings">
</p>
<p align="center">
  <img src="docs/en-07-setup.png" width="32.8%" alt="DS WinPortSoft — setup" title="DS WinPortSoft — setup">
  <img src="docs/en-09-new-bottle.png" width="32.8%" alt="DS WinPortSoft — new bottle" title="DS WinPortSoft — new bottle">
  <img src="docs/en-15-settings-general.png" width="30.5%" alt="DS WinPortSoft — settings: general" title="DS WinPortSoft — settings: general">
</p>

Install Steam or a compatible Windows game from its installer — it shows up in your library with cover art. Pick a graphics engine and hit Play. No Windows, no virtual machines, no paid CrossOver.

> **What this app ships and what it downloads.** The app and this repository contain only DStudio code (MIT). Wine, the wrapper and the graphics layers are **not** included: on first launch the app downloads them from the public GitHub releases of [Sikarugir-App](https://github.com/Sikarugir-App) (SHA-256 checked).
>
> **D3DMetal** is Apple’s proprietary component from the [Game Porting Toolkit](https://developer.apple.com/games/game-porting-toolkit/). It comes inside the Sikarugir template, not from us, and stays off until you read and accept Apple’s license in the app (Apple silicon only). Apple licenses it as an evaluation environment for developing, testing and evaluating games and allows distribution only for non-commercial purposes — read the full text and decide for yourself. Without it the app uses the open-source DXMT or DXVK.
>
> Not affiliated with, endorsed or sponsored by Apple, Valve, CodeWeavers, Microsoft or the Wine project. Windows, Steam, CrossOver and D3DMetal are trademarks of their owners. Run only games you own or are licensed to use; games with kernel-level anti-cheat usually do not work under Wine.
>
> **Requirements:** macOS 14.6 or later (the Sikarugir wrapper needs 14.6), Apple Silicon or Intel. On Apple Silicon the Wine engine runs through Rosetta 2 — the app installs it with one button. D3DMetal works only on Apple Silicon; on Intel use DXMT or DXVK. So far we have tested on Apple Silicon only.

## Features

- **Cover art, automatically** — Pulled from Steam or the game’s icon. Your library looks like a library, not a folder of shortcuts.
- **Three graphics engines** — D3DMetal by Apple, DXMT and DXVK. If a game won’t run on one, switch to another.
- **Gaming keyboard layout** — While the game is on screen — ABC, so WASD works. Quit, and your language comes back.
- **Separate bottles** — Each game or Steam lives in its own environment. If one breaks, the others are fine.
- **FPS counter** — FPS in the corner of the game — see how it runs on your Mac.
- **For power users** — Custom launch options, the launch file, the game folder and the Wine log — under Advanced.

17 interface languages (follows the system, switchable in Settings), light and dark theme, built-in update check.
Everything runs on your computer — no accounts, no servers of ours.

## Install

### macOS

**Download:** [DS-WinPortSoft.dmg](https://github.com/dstudiolabs/ds-winportsoft/releases/latest/download/DS-WinPortSoft.dmg) (or [DS-WinPortSoft.zip](https://github.com/dstudiolabs/ds-winportsoft/releases/latest/download/DS-WinPortSoft.zip)) from the [latest release](https://github.com/dstudiolabs/ds-winportsoft/releases) or from
[dstudio.com.ua/soft/ds-winportsoft](https://dstudio.com.ua/soft/ds-winportsoft/). Open the .dmg and drag **DS WinPortSoft** to Applications.
The app is signed with a Developer ID and notarized by Apple.

**Homebrew:**

```sh
brew tap dstudiolabs/tap
brew trust dstudiolabs/tap   # Homebrew 5 asks to trust third-party taps once
brew install --cask ds-winportsoft
```

Requires macOS 14.6 or later, Apple Silicon or Intel.

## Build from source

This repository holds the macOS app. Needs Xcode Command Line Tools (`xcode-select --install`) and Python 3 —
no Xcode project, no SwiftPM.

```sh
git clone https://github.com/dstudiolabs/ds-winportsoft.git
cd ds-winportsoft
bin/build.sh games               # → build/games/DS WinPortSoft.app
bin/build.sh games --universal   # arm64 + x86_64
```

Without a signing certificate the app is signed ad-hoc (`SIGN_ID=-`); set `SIGN_ID="Developer ID Application: …"` to use yours.

Layout: `games/` — the app (`app.conf`, `Sources/`, `i18n/`), `DStudioKit/` — the shared base of DStudio apps
(theme, onboarding, settings, permissions, components, updates), `tools/strings.py` — builds the localizations and stops
the build if a string is missing in any language.

## Third-party components (downloaded on first launch, not part of this repository)

- [Wine](https://www.winehq.org) — LGPL-2.1-or-later; engine build `WS12WineSikarugir11.0_1` from [Sikarugir-App/Engines](https://github.com/Sikarugir-App/Engines) (sources: [gitlab.winehq.org/wine/wine](https://gitlab.winehq.org/wine/wine), [Sikarugir-App/wine](https://github.com/Sikarugir-App/wine))
- Wrapper `Template-1.0.29` — [Sikarugir-App/Template](https://github.com/Sikarugir-App/Template): Configure.app LGPL-2.1 ([sources](https://github.com/Sikarugir-App/Sikarugir-foss-sources)), Sikarugir Launcher — under Sikarugir’s own terms
- [DXMT](https://github.com/3Shain/dxmt) — LGPL-2.1 · [DXVK](https://github.com/doitsujin/dxvk) — zlib · [MoltenVK](https://github.com/KhronosGroup/MoltenVK) — Apache-2.0 · GStreamer — LGPL (inside the template)
- D3DMetal — © Apple Inc., [Apple Game Porting Toolkit license](https://github.com/Sikarugir-App/Sikarugir/blob/main/D3DMetal/4.0/License.pdf); used only after you accept it
- Steam installer — downloaded from Valve’s servers only when you choose “Install Steam”
- Cover art — Steam store images, © their owners; shown only in your local library

## License

[MIT](LICENSE) © 2026 DStudio. Made in [DStudio](https://dstudio.com.ua) — more free apps: <https://dstudio.com.ua/soft>.

## Українською

**DS WinPortSoft** — Запуск Windows-ігор на Mac (Apple Silicon або Intel): Steam і будь-які установники, бібліотека з обкладинками, три рушії графіки (D3DMetal, DXMT, DXVK), окремі пляшки. Безкоштовно.

- macOS 14.6+ (Apple Silicon і Intel): [DS-WinPortSoft.dmg](https://github.com/dstudiolabs/ds-winportsoft/releases/latest/download/DS-WinPortSoft.dmg) (або [.zip](https://github.com/dstudiolabs/ds-winportsoft/releases/latest/download/DS-WinPortSoft.zip)).
- Через Homebrew: `brew tap dstudiolabs/tap && brew trust dstudiolabs/tap && brew install --cask ds-winportsoft`
- Сторінка програми: <https://dstudio.com.ua/soft/ds-winportsoft/>

Безкоштовно, відкритий код (MIT). Працює на вашому комп’ютері, без наших серверів.
