# Star-Macro

Macros for Roblox and Minecraft games, in one launcher: **Wrench Macros**.

**Download:** https://github.com/MyUsernameIsStar/Star-Macro/releases/latest/download/WrenchMacros.exe

One `WrenchMacros.exe`, nothing to install. It holds the launcher, all macros and an AutoHotkey interpreter.
The exe's "Update launcher" button downloads the newest release from this repo.

## How to use

1. Start `WrenchMacros.exe`. Every macro is a card; open one.
2. Switch to the game window. An on-screen overlay lists the keys of the macro.
3. Press the start key (F9 in every macro). Press F10 to stop. The macro also stops when the game window loses focus.

The keys can be changed in the overlay.

## Macros

| Macro | Game | What it does | Main keys |
| --- | --- | --- | --- |
| Hypixel Fishing | Minecraft | Spots the bite mark, reels in and recasts. | F9 start, F10 stop, F7 show detections, F8 copy cursor color |
| Mithril Mining | Minecraft (Hypixel Dwarven Mines) | Finds mithril, aims like a human and mines on. With the mod it uses the exact block positions. | F9 start, F10 stop, F7 search area, F8 learn color at crosshair, F6 forget learned colors, F4 block readout, Insert calibrate aim, Home block overlay, PgUp / PgDn aim speed |
| Snipe an Animal 2x | Roblox | Spots the x2 bubble and clicks it. | F9 start, F10 stop, F7 show detections, F8 copy cursor color |
| Killstreak Knife Jump | Roblox | Knife on 3, double jump, back to the weapon on 1. | F9 start, F10 stop, mouse button 4 runs the sequence |

The timings and thresholds at the top of each macro file are starting values. They are not calibrated for every PC,
screen or game build, so change them if something is too slow, too fast or misses.

## Minecraft mod (optional, for Mithril Mining)

`mod/` holds **Wrench Blockprobe**, a client-side Fabric mod. It only reads: it never sends input, never mines, never
aims and never changes the world. It writes small text files that the macro reads, and it draws the overlay
(translucent block highlights and a line to the next block) inside the game.

- Built and used with Minecraft 26.2, Fabric Loader 0.20.1 and Fabric API 0.161.0+26.2 (Java 25).
- The jar is built by the `mod` workflow on every push that touches `mod/`: open the newest run in the Actions tab and
  download the artifact `wrench-blockprobe`. Put `wrench-blockprobe-0.1.0.jar` (the one without `-sources`) in the
  `mods` folder.
- Without the mod, Mithril Mining still works from the screen colors alone.

## Publishing an update

1. Raise `AppVersion` at the top of `WrenchLauncher.ahk` (for example `"1.0.1"`) and push to `main`.
2. GitHub builds `WrenchMacros.exe` and `version.txt` and publishes them as release `v1.0.1`. No tag and no `build.bat` needed.

To build locally, run `build.bat`.

## Adding a macro

Put a `.ahk` file in `macros/`. The launcher reads these header lines at the top of the file:

```
; @name: Macro name
; @game: Roblox
; @category: Roblox macro
; @desc: One line for the card.
; @version: v0.1
; @color: C23B2B
; @icon: KS
; @order: 2
```

An optional `<macro file name>.logo.png` next to it (for example `killstreak-knife-jump.logo.png`) is shown on the card.
Shared code is in `macros/lib/`: `overlay.ahk` (on-screen key list and key settings), and for Minecraft `blocks.ahk`,
`modlink.ahk`, `modmine.ahk` and `particles.ahk`.

## Layout

| Path | What is in it |
| --- | --- |
| `WrenchLauncher.ahk` | The launcher window and update logic |
| `macros/` | One `.ahk` file per macro, plus logos and `lib/` |
| `mod/` | The Fabric mod (Gradle project) |
| `ui/`, `tools/` | Launcher artwork and build helpers |
| `.github/workflows/` | `release` (launcher exe) and `mod` (mod jar) |
