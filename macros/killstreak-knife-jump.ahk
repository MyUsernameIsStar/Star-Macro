#Requires AutoHotkey v2.0
#SingleInstance Force
; @name: Killstreak Knife Jump
; @game: Roblox
; @category: Roblox macro
; @desc: Mouse 4: knife on 3, double jump, weapon on 1.
; @version: v0.12
; @color: C23B2B
; @icon: KS
; @order: 2
#Include "%A_ScriptDir%\lib\overlay.ahk"
SendMode "Event"
SetKeyDelay 0, 0
SetMouseDelay -1

; ---- Keys ---------------------------------------------------------------------------------
KnifeKey   := "3"     ; hotbar slot of the knife
WeaponKey  := "1"     ; hotbar slot of the weapon
JumpKey    := "Space"
; ------------------------------------------------------------------------------------------

; Uncalibrated values: test them in the game and adjust.
WinMatch      := "ahk_exe RobloxPlayerBeta.exe"   ; unverified for your Roblox install; use Window Spy to check
KeyHoldMs     := [35, 70]       ; how long a key stays down
EquipWaitMs   := [90, 160]      ; after the knife key, before the first jump (the knife has to be in hand)
JumpGapMs     := [150, 240]     ; between the first and the second jump press: the second one has to land in the air
LandWaitMs    := [120, 220]     ; after the second jump press, before going back to the weapon
AutoEveryMs   := 0              ; 0 = the sequence only runs on its key; above 0 = also on its own every N ms while armed

; The hidden extra (not in the overlay, its keys can not be changed there): Left Alt switches it on and off. It looks for
; the picked color only right on the crosshair: a small box around the aim point, a few pixels wide. The color is picked
; with F8 while the mouse is on the thing to look for.
AltBeep       := true           ; a short beep when Left Alt switches it on (high) or off (low); false = silent
AimAt         := "center"       ; "center" = middle of the Roblox window (crosshair), "mouse" = where the mouse pointer is
ScanRadius    := 3              ; the box searched is (2 * this + 1) pixels wide and high, around the aim point: only the crosshair
Tolerance     := 45             ; each of red, green and blue may differ from the picked color by this much
MinPixels     := 1              ; so many matching pixels in the box count as a hit (raise it if stray pixels set it off)
FirePollMs    := 3              ; pause between two searches of the box while armed (a search itself also takes a few ms)
HoldGraceMs   := 450            ; after the last match the button stays down this long: an automatic weapon keeps firing through
                                ; recoil, muzzle flash and hit effects that hide the color for a moment

armed := false
busy := false
runs := 0
firing := false
lastMatch := 0
loopOn := false
tbOn := false
targetColor := -1
ColorIni := A_AppData "\WrenchMacros\killstreak.ini"
DirCreate A_AppData "\WrenchMacros"
saved := IniRead(ColorIni, "Outline", "color", "")
if RegExMatch(saved, "^0x[0-9A-Fa-f]{6}$")
    targetColor := Integer(saved)
CoordMode "Mouse", "Screen"
CoordMode "Pixel", "Screen"

boxSize := 2 * ScanRadius + 1
gDcScreen := DllCall("GetDC", "Ptr", 0, "Ptr")
gDcMem := DllCall("CreateCompatibleDC", "Ptr", gDcScreen, "Ptr")
header := Buffer(40, 0)
NumPut("UInt", 40, header, 0)
NumPut("Int", boxSize, header, 4)
NumPut("Int", -boxSize, header, 8)
NumPut("UShort", 1, header, 12)
NumPut("UShort", 32, header, 14)
gBitmap := DllCall("CreateDIBSection", "Ptr", gDcScreen, "Ptr", header, "UInt", 0, "Ptr*", &bits := 0, "Ptr", 0, "UInt", 0, "Ptr")
gBits := bits
DllCall("SelectObject", "Ptr", gDcMem, "Ptr", gBitmap, "Ptr")

OnExit(Cleanup)
Overlay_Init("Killstreak Knife Jump", WinMatch, [
    Map("id", "start", "label", "Start", "default", "F9", "fn", Start, "show", true),
    Map("id", "stop", "label", "Stop", "default", "F10", "fn", () => Stop("stop key pressed"), "show", true),
    Map("id", "run", "label", "Run sequence", "default", "XButton1", "fn", Trigger, "show", true),
    Map("id", "pick", "label", "Pick", "default", "F8", "fn", PickColor, "show", false)])
HotIf (*) => WinActive(WinMatch)
Hotkey "~LAlt", SecretToggle
HotIf
SetState("Runs: 0")

Ready() => armed && WinActive(WinMatch)

Start() {
    global armed, lastMatch
    if armed {
        Note "already armed (" Overlay_KeyOf("stop") " stops)"
        return
    }
    if !WinActive(WinMatch) {
        MsgBox "Not started: the Roblox window is not active, or WinMatch does not match it."
        return
    }
    armed := true
    lastMatch := 0
    SetStatus(true)
    if AutoEveryMs > 0
        SetTimer AutoTick, AutoEveryMs
    Note "killstreak macro armed (" Overlay_KeyOf("run") " runs the sequence, " Overlay_KeyOf("stop") " stops)"
}

Stop(reason) {
    global armed, tbOn
    armed := false
    tbOn := false
    SetTimer AutoTick, 0
    ReleaseFire()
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

; Hover the mouse on a pixel of the outline and press the key. The strongest color in a small square around the
; pointer is taken (the outline is more vivid than what is behind it), saved for the next start, and shown in the note.
PickColor() {
    global targetColor
    MouseGetPos &mx, &my
    best := -1
    bestScore := -1
    Loop 7 {
        dx := A_Index - 4
        Loop 7 {
            c := PixelGetColor(mx + dx, my + A_Index - 4)
            r := (c >> 16) & 0xFF, g := (c >> 8) & 0xFF, b := c & 0xFF
            score := Max(r, g, b) - Min(r, g, b)
            if score > bestScore {
                bestScore := score
                best := c
            }
        }
    }
    targetColor := best
    hex := Format("0x{:06X}", best)
    IniWrite hex, ColorIni, "Outline", "color"
    Note "color set to " hex
}

; Left Alt (the key still reaches the game): switches the hidden extra on or off. It needs a picked color.
SecretToggle(*) {
    global tbOn
    if tbOn {
        tbOn := false
        ReleaseFire()
        if AltBeep
            SoundBeep 450, 40
        return
    }
    if targetColor < 0 {
        if AltBeep
            SoundBeep 300, 60
        return
    }
    tbOn := true
    StartTriggerLoop()
    if AltBeep
        SoundBeep 800, 40
}

; The aim point: the middle of the Roblox window, or the mouse pointer.
AimPoint(&ax, &ay) {
    if AimAt = "mouse" {
        MouseGetPos &ax, &ay
        return true
    }
    try {
        WinGetClientPos &wx, &wy, &ww, &wh, WinMatch
    } catch
        return false
    ax := wx + ww // 2
    ay := wy + wh // 2
    return true
}

; True when at least MinPixels pixels of the picked color (within Tolerance) are in the box around the aim point.
OutlineAtAim(radius) {
    if !AimPoint(&ax, &ay)
        return false
    side := 2 * radius + 1
    if !DllCall("BitBlt", "Ptr", gDcMem, "Int", 0, "Int", 0, "Int", side, "Int", side
        , "Ptr", gDcScreen, "Int", ax - radius, "Int", ay - radius, "UInt", 0x40CC0020)
        return false
    tr := (targetColor >> 16) & 0xFF, tg := (targetColor >> 8) & 0xFF, tb := targetColor & 0xFF
    found := 0
    Loop side {
        row := (A_Index - 1) * boxSize * 4
        Loop side {
            c := NumGet(gBits, row + (A_Index - 1) * 4, "UInt")
            if Abs(((c >> 16) & 0xFF) - tr) <= Tolerance && Abs(((c >> 8) & 0xFF) - tg) <= Tolerance && Abs((c & 0xFF) - tb) <= Tolerance {
                found++
                if found >= MinPixels
                    return true
            }
        }
    }
    return false
}

; A timer cannot run every 3 ms (Windows timers tick about every 10 to 15 ms), so this is a loop with its own short
; pauses. The system clock is set to 1 ms steps while it runs, so Sleep 3 really is about 3 ms. It ends when the macro stops.
StartTriggerLoop() {
    if loopOn
        return
    SetTimer TriggerLoop, -1
}

TriggerLoop() {
    global loopOn
    if loopOn
        return
    loopOn := true
    DllCall("winmm\timeBeginPeriod", "UInt", 1)
    while tbOn && targetColor >= 0 {
        TriggerTick()
        Sleep FirePollMs
    }
    DllCall("winmm\timeEndPeriod", "UInt", 1)
    loopOn := false
}

; Once switched on with Left Alt: the shot starts in the same tick the outline is seen (no delay), the left button stays down while
; the outline is at the aim point and is let go a moment after it is gone. Paused (button up) while the knife / jump sequence runs, so the knife is not swung by it.
TriggerTick() {
    global firing, lastMatch, tbOn
    if !tbOn
        return
    if !WinActive(WinMatch) {
        tbOn := false
        ReleaseFire()
        return
    }
    if busy {
        ReleaseFire()
        return
    }
    if OutlineAtAim(ScanRadius) {
        lastMatch := A_TickCount
        if !firing {
            Click "Down"
            firing := true
        }
    } else if firing && A_TickCount - lastMatch > HoldGraceMs
        ReleaseFire()
}

ReleaseFire() {
    global firing
    if !firing
        return
    Click "Up"
    firing := false
}

; Mouse 4 pressed: knife, double jump, weapon. The shooting is paused while this runs (TriggerTick).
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
    ReleaseFire()
    ok := RunSequence()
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
    ReleaseFire()
    ReleaseKeys()
    DllCall("DeleteObject", "Ptr", gBitmap)
    DllCall("DeleteDC", "Ptr", gDcMem)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", gDcScreen)
}
