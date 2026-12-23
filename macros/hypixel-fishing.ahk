#Requires AutoHotkey v2.0
#SingleInstance Force
; @name: Hypixel Fishing
; @game: Minecraft
; @category: Minecraft macro
; @desc: Spots the red !!! bite mark by its shape anywhere on screen, reels in with one right click and recasts about half a second later.
; @version: v0.4
; @color: 0E6F86
; @icon: !!!
; @order: 2
#Include "%A_ScriptDir%\lib\overlay.ahk"
CoordMode "Mouse", "Screen"

; ---- Detection values ------------------------------------------------------------------
; The !!! is a floating label in the world, so its position and size change with the camera and
; the hook. The script therefore looks for its SHAPE anywhere on the screen: three solid red bars of
; equal size side by side, spaced 1.5 bar widths apart. Measured on your screenshot and clip:
; bars are about 2.5 times as tall as wide, exact color 0xFF5555 in the game's own pixels.
BiteColor := 0xFF5555
; ------------------------------------------------------------------------------------------

; Uncalibrated tuning values: test them in the game and adjust.
ScanStep       := 6             ; sample every Nth pixel; lower finds smaller marks but scans slower
MaxChecks      := 80            ; shape checks per scan, so large red areas cannot stall it
WinMatch       := "ahk_exe javaw.exe"   ; unverified for your launcher; use Window Spy to check
PollMs         := 10            ; pause between scans; one scan itself takes time on top of this
ScanBudgetMs   := 150           ; guess for how long one scan takes, used only for the start check
BiteWindowMs   := 1000          ; how long the mark stays catchable; your estimate, not measured
ReactionMs     := [180, 380]    ; wait between seeing the mark and the first right click
RecastMs       := [430, 620]    ; wait between the first and the second right click, about half a second
CooldownMs     := [800, 1200]   ; after recasting, the mark is ignored for this long; kept short so a quick bite is not missed
NoBiteTimeoutMs := 90000        ; stop if no bite was seen for this long

running := false
lastBite := 0
lastHit := []
showHits := false

gW := A_ScreenWidth
gH := A_ScreenHeight
gBits := 0
gDcScreen := 0
gDcMem := 0
gBitmap := 0
InitGrab()
OnExit(Cleanup)

boxGuis := []
Overlay_Init("Hypixel Fishing", WinMatch, [
    Map("id", "start", "label", "Start", "default", "F9", "fn", Start, "show", true),
    Map("id", "stop", "label", "Stop", "default", "F10", "fn", () => Stop("stop key pressed"), "show", true),
    Map("id", "detect", "label", "Show detections", "default", "F7", "fn", ToggleHits, "show", true),
    Map("id", "sample", "label", "Copy cursor color", "default", "F8", "fn", Sample, "show", false)])
SetTimer KeepFramesOnTop, 300

Start() {
    global running, lastBite
    if running {
        Note "already running (" Overlay_KeyOf("stop") " stops)"
        return
    }
    if !IsInteger(BiteColor) {
        MsgBox "Not started: BiteColor is unset at the top of the script."
        return
    }
    if !WinActive(WinMatch) {
        MsgBox "Not started: the Minecraft window is not active, or WinMatch does not match it."
        return
    }
    if ReactionMs[2] + ScanBudgetMs >= BiteWindowMs {
        MsgBox "Not started: the slowest reaction (" ReactionMs[2] " ms) plus one scan (" ScanBudgetMs " ms) does not fit inside BiteWindowMs (" BiteWindowMs " ms)."
        return
    }
    running := true
    lastBite := A_TickCount
    SetTimer Tick, PollMs
    SetStatus(true)
    Note "fishing macro ON (" Overlay_KeyOf("stop") " stops)"
}

Tick() {
    global running, lastBite
    if !running
        return
    if !WinActive(WinMatch) {
        Stop("Minecraft lost focus")
        return
    }
    if A_TickCount - lastBite > NoBiteTimeoutMs {
        Stop("no bite seen for " NoBiteTimeoutMs // 1000 " s")
        return
    }
    if !BiteVisible()
        return

    SetTimer Tick, 0
    if showHits
        ShowHit()
    Sleep Random(ReactionMs[1], ReactionMs[2])
    if !Ready() {
        Stop("interrupted before reel in")
        return
    }
    if !BiteVisible() {
        SetTimer Tick, PollMs
        return
    }
    Click "Right"
    Sleep Random(RecastMs[1], RecastMs[2])
    if !Ready() {
        Stop("interrupted before recast")
        return
    }
    Click "Right"
    Sleep Random(CooldownMs[1], CooldownMs[2])
    lastBite := A_TickCount
    if running
        SetTimer Tick, PollMs
}

Ready() => running && WinActive(WinMatch)

Stop(reason) {
    global running
    running := false
    SetTimer Tick, 0
    SetStatus(false)
    Note "fishing macro OFF: " reason
}

; ---- Screen capture and shape detection ------------------------------------------------

; One 32-bit top-down bitmap of the whole primary screen that is refreshed on every scan.
InitGrab() {
    global gDcScreen, gDcMem, gBitmap, gBits
    gDcScreen := DllCall("GetDC", "Ptr", 0, "Ptr")
    gDcMem := DllCall("CreateCompatibleDC", "Ptr", gDcScreen, "Ptr")
    header := Buffer(40, 0)
    NumPut("UInt", 40, header, 0)
    NumPut("Int", gW, header, 4)
    NumPut("Int", -gH, header, 8)
    NumPut("UShort", 1, header, 12)
    NumPut("UShort", 32, header, 14)
    gBitmap := DllCall("CreateDIBSection", "Ptr", gDcScreen, "Ptr", header, "UInt", 0, "Ptr*", &bits := 0, "Ptr", 0, "UInt", 0, "Ptr")
    gBits := bits
    DllCall("SelectObject", "Ptr", gDcMem, "Ptr", gBitmap, "Ptr")
}

Cleanup(*) {
    DllCall("DeleteObject", "Ptr", gBitmap)
    DllCall("DeleteDC", "Ptr", gDcMem)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", gDcScreen)
}

GrabScreen() {
    return DllCall("BitBlt", "Ptr", gDcMem, "Int", 0, "Int", 0, "Int", gW, "Int", gH
        , "Ptr", gDcScreen, "Int", 0, "Int", 0, "UInt", 0x40CC0020)
}

IsRed(x, y) {
    if x < 0 || y < 0 || x >= gW || y >= gH
        return false
    return (NumGet(gBits, (y * gW + x) * 4, "UInt") & 0xFFFFFF) = BiteColor
}

RunLength(x, y, dx, dy, limit) {
    n := 0
    while n < limit && IsRed(x + dx * (n + 1), y + dy * (n + 1))
        n++
    return n
}

BiteVisible() {
    global lastHit
    try {
        if !GrabScreen()
            return false
        found := FindBite(&hit)
    } catch {
        return false
    }
    if found
        lastHit := hit
    return found
}

; Samples the screen on a grid; every red sample is checked for the three-bar shape.
FindBite(&hit) {
    checks := 0
    y := 0
    while y < gH {
        rowBase := y * gW * 4
        x := 0
        while x < gW {
            if (NumGet(gBits, rowBase + x * 4, "UInt") & 0xFFFFFF) = BiteColor {
                if VerifyBite(x, y, &hit)
                    return true
                if ++checks >= MaxChecks
                    return false
            }
            x += ScanStep
        }
        y += ScanStep
    }
    return false
}

; Is the red pixel (px, py) inside one bar of a three-bar mark? On success, hit = [x, y, width, height] of the whole mark.
VerifyBite(px, py, &hit) {
    barLeft := px - RunLength(px, py, -1, 0, 60)
    barW := px + RunLength(px, py, 1, 0, 60) - barLeft + 1
    if barW < 6 || barW > 48
        return false
    barTop := py - RunLength(px, py, 0, -1, 140)
    barH := py + RunLength(px, py, 0, 1, 140) - barTop + 1
    if barH < 2.1 * barW || barH > 2.9 * barW
        return false
    if !IsRed(barLeft, barTop) || !IsRed(barLeft + barW - 1, barTop)
        || !IsRed(barLeft, barTop + barH - 1) || !IsRed(barLeft + barW - 1, barTop + barH - 1)
        return false

    pitch := 1.5 * barW
    midY := barTop + barH // 2
    Loop 3 {
        first := -(A_Index - 1)
        if BarAt(barLeft, barW, pitch, barTop, barH, first)
            && BarAt(barLeft, barW, pitch, barTop, barH, first + 1)
            && BarAt(barLeft, barW, pitch, barTop, barH, first + 2)
            && GapEmpty(barLeft, barW, pitch, midY, first)
            && GapEmpty(barLeft, barW, pitch, midY, first + 1)
            && !BarAt(barLeft, barW, pitch, barTop, barH, first - 1)
            && !BarAt(barLeft, barW, pitch, barTop, barH, first + 3) {
            markLeft := Round(barLeft + first * pitch)
            hit := [markLeft, barTop, Round(2 * pitch + barW), barH]
            return true
        }
    }
    return false
}

BarAt(barLeft, barW, pitch, barTop, barH, k) {
    cx := Round(barLeft + barW / 2 + k * pitch)
    return IsRed(cx, barTop + barH // 2) && IsRed(cx, barTop + 2) && IsRed(cx, barTop + barH - 3)
}

GapEmpty(barLeft, barW, pitch, midY, k) {
    cx := Round(barLeft + barW / 2 + (k + 0.5) * pitch)
    return !IsRed(cx, midY)
}

; ---- Helpers and overlays --------------------------------------------------------------

; Copies the position and color under the mouse cursor. Only useful while the cursor is free (a menu is open).
Sample() {
    CoordMode "Pixel", "Screen"
    MouseGetPos &x, &y
    text := "x=" x " y=" y " color=" PixelGetColor(x, y)
    A_Clipboard := text
    Note text " (copied)"
}

; Show detections turns on a purple frame around every mark the script detects, shown for a moment. The frame is
; drawn 3 px outside the mark and is click-through, so it does not disturb detection or take focus.
ToggleHits() {
    global showHits
    showHits := !showHits
    Note "detection frames " (showHits ? "ON" : "OFF")
}

ShowHit() {
    ClearBoxes()
    DrawBox(lastHit[1], lastHit[2], lastHit[1] + lastHit[3] - 1, lastHit[2] + lastHit[4] - 1)
    SetTimer ClearBoxes, -700
}

ClearBoxes() {
    global boxGuis
    for g in boxGuis
        g.Destroy()
    boxGuis := []
}

DrawBox(left, top, right, bottom) {
    global boxGuis
    pad := 3
    thick := 2
    x1 := left - pad
    y1 := top - pad
    x2 := right + pad
    y2 := bottom + pad
    w := x2 - x1 + 1
    h := y2 - y1 + 1
    for edge in [[x1, y1, w, thick], [x1, y2 - thick + 1, w, thick], [x1, y1, thick, h], [x2 - thick + 1, y1, thick, h]]
        boxGuis.Push(MakeFrameEdge(edge[1], edge[2], edge[3], edge[4]))
}

MakeFrameEdge(x, y, w, h) {
    g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x8000020")
    g.BackColor := "BF00FF"
    g.Show("NoActivate x" x " y" y " w" w " h" h)
    return g
}

; Windows can push a window that is "always on top" below a newly opened game window.
; Setting the flag again a few times a second brings the detection frames back up without taking focus.
KeepFramesOnTop() {
    for g in boxGuis
        WinSetAlwaysOnTop true, "ahk_id " g.Hwnd
}
