# NotHoyo

**English** | [简体中文](README.zh-Hans.md)

NotHoyo is a plugin for NotProton that lets you install and play HoYoverse games on your Mac through Steam via the official HoYoPlay launcher!

Use HoYoPlay the way you would on Windows: install, update, and start games right from it. Each game is also added to your Steam library, with artwork and settings preconfigured.

<img src=".github/images/steam-library.en.webp" alt="HoYoPlay and each game as their own shortcuts in Steam" width="838">

## Supported Games

- Genshin Impact
- Honkai: Star Rail
- Zenless Zone Zero
- Honkai Impact 3rd
- Petit Planet

Each game, except Petit Planet, also has [XXMI](https://github.com/SpectrumQT/XXMI-Launcher) mod support.

## Installation

Copy & paste the following into your Terminal:

```bash
curl -fsSL https://github.com/AliciaBurrito/NotHoyo/releases/latest/download/nothoyo.sh | sh
```

Or download it yourself:

1. Download `NotHoyo.zip` from the [latest release](https://github.com/AliciaBurrito/NotHoyo/releases/latest)
2. Unzip it and double-click `Install-NotHoyo.command`

If you get an error that Install-NotHoyo couldn't open, navigate to System Settings > Privacy & Security, scroll to the bottom and click "Open Anyway". 

If that still doesn't work, copy & paste this into your Terminal `xattr -cr` followed by a space, drag-and-drop `Install-NotHoyo.command` into your Terminal, and press Enter. Then try again.

## Requirements

- An Apple Silicon Mac running macOS Sequoia (15) or newer
- [NotProton](https://github.com/NotProtonNot/NotProton) 1.3.2 or newer
- [CrossOver](https://www.codeweavers.com/crossover) 26.3 or newer, but latest ARM64 [CrossOver Preview](https://www.codeweavers.com/preview) is recommended
  - FEX support requires macOS 26.5 and CrossOver Preview ARM64 20260731 or newer
  - CrossArch support requires macOS 27 and CrossOver Preview ARM64 20261211 or newer 

## Updating & Uninstalling

Run the installer again to bring up the option menu to:

- Update NotHoyo
- Repair and manage NotHoyo's Steam shortcuts and prefixes
- Uninstall NotHoyo, keeping your games and their data intact

Game files are stored in the HoYoPlay prefix, whereas game data is stored in their own respective prefixes. To fully remove all traces, delete the respective prefixes from NotProton's app itself. 

## Reporting Bugs

Open an [issue](https://github.com/AliciaBurrito/NotHoyo/issues) here. Hand-written bug reports are preferred, but AI can be used to give additional information. Please include your logs with each bug report.

Logs can be exported from both the installer and via Steam in a respective shortcut's NotHoyo section.

### Known Issues
- Ray-tracing in ZZZ does not render properly.
- FEX crashes in Genshin Impact, and the FEX Crash Workaround option causes slowdown.
  - Use Rosetta 2 or CrossArch instead.
- Genshin Impact, ZZZ, and Petit Planet can crash at startup due to a poor internet connection under Rosetta 2.
  - Enable Connection Timeout Fix, or preferably switch to CrossArch or FEX as applicable.

## Building from Source

Needs Xcode's command line tools and a few Homebrew packages:

```bash
xcode-select --install
```

```bash
brew bundle
```

Then build and install it into NotProton:

```bash
make install
```

`make help` lists the rest, including the tests.

## Credits & Special Thanks
- [NotProton](https://github.com/NotProtonNot/NotProton)
- [YAAGL](https://github.com/yaagl/yet-another-anime-game-launcher)
- [mkrsym1](https://github.com/mkrsym1)
- [XXMI Launcher](https://github.com/SpectrumQT/XXMI-Launcher)
- [SteamGridDB artists](CREDITS.md)

## Disclaimer

NotHoyo is an unofficial project and isn't affiliated with or endorsed by HoYoverse. As with any unofficial project, use it at your own risk.
