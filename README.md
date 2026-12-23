# Star-Macro
Macros for Roblox and Minecraft games

## Wrench Macros launcher

`WrenchLauncher.ahk` shows one card per macro in `macros/`. `build.bat` packs the launcher, all macros and an
AutoHotkey interpreter into one `WrenchMacros.exe`. The exe's "Update launcher" button downloads the newest
release from this repo.

Publishing an update:
1. Raise `AppVersion` at the top of `WrenchLauncher.ahk` (for example `"1.0.1"`) and commit.
2. Push a tag with the same number: `git tag v1.0.1 && git push origin v1.0.1`.
3. GitHub builds `WrenchMacros.exe` and `version.txt` and publishes them as a release.
