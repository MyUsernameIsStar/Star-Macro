# Star-Macro
Macros for Roblox and Minecraft games

## Wrench Macros launcher

`WrenchLauncher.ahk` shows one card per macro in `macros/`. `build.bat` packs the launcher, all macros and an
AutoHotkey interpreter into one `WrenchMacros.exe`. The exe's "Update launcher" button downloads the newest
release from this repo.

Publishing an update:
1. Raise `AppVersion` at the top of `WrenchLauncher.ahk` (for example `"1.0.1"`) and push to `main`.
2. GitHub builds `WrenchMacros.exe` and `version.txt` and publishes them as release `v1.0.1`. No tag and no build.bat needed.
