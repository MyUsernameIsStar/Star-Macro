#Requires AutoHotkey v2.0
#SingleInstance Force
; @name: Killstreak Knife Jump
; @game: Roblox
; @category: Roblox macro
; @desc: Mouse 4: knife on 3, double jump, weapon on 1, then fire while the outline is red.
; @version: v0.4
; @color: C23B2B
; @icon: KS
; @order: 2
#Include "%A_ScriptDir%\lib\overlay.ahk"
SendMode "Event"
SetKeyDelay 0, 0

; ---- Keys ---------------------------------------------------------------------------------
KnifeKey   := "3"     ; hotbar slot of the knife
WeaponKey  := "1"     ; hotbar slot of the weapon
JumpKey    := "Space"
; ------------------------------------------------------------------------------------------

; Uncalibrated timing values: test them in the game and adjust.
WinMatch      := "ahk_exe RobloxPlayerBeta.exe"   ; unverified for your Roblox install; use Window Spy to check
KeyHoldMs     := [35, 70]       ; how long a key stays down
EquipWaitMs   := [90, 160]      ; after the knife key, before the first jump (the knife has to be in hand)
JumpGapMs     := [150, 240]     ; between the first and the second jump press: the second one has to land in the air
LandWaitMs    := [120, 220]     ; after the second jump press, before going back to the weapon
AutoEveryMs   := 0              ; 0 = only when the sequence key is pressed; above 0 = also on its own every N ms while armed
FirePollMs    := [15, 25]       ; how often the outline spot is looked at while mouse 4 is held
FireDelayMs   := [40, 90]       ; between the outline turning red and the shot starting
WatchRadius   := 2              ; the spot is a square of (2 * this + 1) pixels, so a thin outline is not missed by a pixel
RedMin        := 150            ; a pixel counts as red when its red part is at least this high ...
RedRatio      := 2.0            ; ... and at least this many times its green and its blue part (uncalibrated: check the color note)

armed := false
busy := false
runs := 0
WatchIni := A_AppData "\WrenchMacros\killstreak.ini"
DirCreate A_AppData "\WrenchMacros"
watchX := Integer(IniRead(WatchIni, "Watch", "x", "-1"))
watchY := Integer(IniRead(WatchIni, "Watch", "y", "-1"))
CoordMode "Pixel", "Screen"
CoordMode "Mouse", "Screen"

OnExit(Cleanup)
Overlay_Init("Killstreak Knife Jump", WinMatch, [
    Map("id", "start", "label", "Start", "default", "F9", "fn", Start, "show", true),
    Map("id", "stop", "label", "Stop", "default", "F10", "fn", () => Stop("stop key pressed"), "show", true),
    Map("id", "run", "label", "Run sequence", "default", "XButton1", "fn", Trigger, "show", true),
    Map("id", "watch", "label", "Set outline spot", "default", "F8", "fn", SetWatch, "show", true)])
SetState("Runs: 0")

Ready() => armed && WinActive(WinMatch)

Start() {
    global armed
    if armed {
        Note "already armed (" Overlay_KeyOf("stop") " stops)"
        return
    }
    if !WinActive(WinMatch) {
        MsgBox "Not started: the Roblox window is not active, or WinMatch does not match it."
        return
    }
    armed := true
    SetStatus(true)
    if AutoEveryMs > 0
        SetTimer AutoTick, AutoEveryMs
    Note "killstreak macro armed (" Overlay_KeyOf("run") " runs the sequence, " Overlay_KeyOf("stop") " stops"
        . (watchX >= 0 ? ", fires while the outline is red" : ", no outline spot set: " Overlay_KeyOf("watch") " sets it") ")"
}

Stop(reason) {
    global armed
    armed := false
    SetTimer AutoTick, 0
    ReleaseKeys()
    SetStatus(false)
    Note "killstreak macro OFF: " reason
}

AutoTick() {
    if !Ready() {
        if armed
            Stop("Roblox lost focus")
        return
    }
    Trigger()
}

; Hover the mouse on the outline of the bar and press the key: the spot is remembered (also for the next start).
; The note shows the color found there, so it can be checked against what the outline looks like when it turns red.
SetWatch() {
    global watchX, watchY
    MouseGetPos &x, &y
    watchX := x
    watchY := y
    IniWrite x, WatchIni, "Watch", "x"
    IniWrite y, WatchIni, "Watch", "y"
    Note "outline spot set at " x "," y " (color there now: " Format("0x{:06X}", PixelGetColor(x, y)) ")"
}

IsRed(c) {
    r := (c >> 16) & 0xFF, g := (c >> 8) & 0xFF, b := c & 0xFF
    return r >= RedMin && r >= g * RedRatio && r >= b * RedRatio
}

SpotIsRed() {
    Loop 2 * WatchRadius + 1 {
        dx := A_Index - 1 - WatchRadius
        Loop 2 * WatchRadius + 1 {
            if IsRed(PixelGetColor(watchX + dx, watchY + A_Index - 1 - WatchRadius))
                return true
        }
    }
    return false
}

; Mouse 4 pressed: knife, double jump, weapon. Then, as long as mouse 4 stays held, the left button is held down while the
; outline spot is red and let go when it is not.
Trigger() {
    global armed, busy, runs
    if !armed {
        Note "not armed: press " Overlay_KeyOf("start") " first"
        return
    }
    if busy
        return
    if !WinActive(WinMatch) {
        Stop("Roblox lost focus")
        return
    }
    busy := true
    ok := RunSequence()
    if ok && watchX >= 0
        FireWhileRed()
    busy := false
    if ok {
        runs++
        SetState("Runs: " runs)
    } else {
        ReleaseKeys()
        Note "sequence interrupted"
    }
}

; Knife, double jump, weapon. Stops at once (false) if the window is lost or the macro is stopped in between.
RunSequence() {
    if !Tap(KnifeKey)
        return false
    if !Wait(EquipWaitMs)
        return false
    if !Tap(JumpKey)
        return false
    if !Wait(JumpGapMs)
        return false
    if !Tap(JumpKey)
        return false
    if !Wait(LandWaitMs)
        return false
    return Tap(WeaponKey)
}

; The run key without its modifiers, as GetKeyState wants it (mouse 4 is "XButton1").
RunKeyName() => RegExReplace(Overlay_KeyOf("run"), "^(?:(?:Ctrl|Alt|Shift|Win)\+)+")

; The weapon is out again and mouse 4 is still down: shoot while the spot is red.
FireWhileRed() {
    firing := false
    while GetKeyState(RunKeyName(), "P") && Ready() {
        red := SpotIsRed()
        if red && !firing {
            Sleep Random(FireDelayMs[1], FireDelayMs[2])
            Click "Down"
            firing := true
        } else if !red && firing {
            Click "Up"
            firing := false
        }
        Sleep Random(FirePollMs[1], FirePollMs[2])
    }
    if firing
        Click "Up"
}

Tap(key) {
    if !Ready()
        return false
    Send "{" key " down}"
    Sleep Random(KeyHoldMs[1], KeyHoldMs[2])
    Send "{" key " up}"
    return true
}

Wait(range) {
    Sleep Random(range[1], range[2])
    return Ready()
}

ReleaseKeys() {
    for key in [KnifeKey, WeaponKey, JumpKey]
        Send "{" key " up}"
}

Cleanup(*) {
    ReleaseKeys()
}
