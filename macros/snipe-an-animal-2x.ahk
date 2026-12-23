#Requires AutoHotkey v2.0
#SingleInstance Force
; @name: Snipe an Animal 2x
; @game: Roblox
; @category: Roblox macro
; @desc: Finds the floating purple x2 bubble by its yellow hand icon and clicks it. The counter only goes up once the bubble is really gone.
; @version: v0.3
; @color: 5B1FBF
; @icon: x2
; @order: 1
; @focus: 0.15
CoordMode "Mouse", "Screen"
SendMode "Event"
SetMouseDelay 30

; ---- Detection values ------------------------------------------------------------------
; The purple x2 bubble moves around the screen, so the script finds it by its hand icon:
; the icon is always the exact color 0xFFDC5D (measured on your screenshots, 3 of 3 clear shots,
; one connected cluster of about 2200 to 2500 pixels). Around the icon the bubble body must be
; purple, which separates it from any other yellow on screen. Hand size and layout were measured
; on the same shots: about 52 to 61 px wide and 78 to 82 px tall, bubble center 3 px right and
; 1 px below the center of the hand.
HandColor := 0xFFDC5D
; ------------------------------------------------------------------------------------------

; Uncalibrated tuning values: test them in the game and adjust.
ScanStep       := 8             ; sample every Nth pixel; the hand is wider than this, so lower is rarely needed
MaxChecks      := 6             ; shape checks per scan, so stray yellow cannot stall it
WinMatch       := "ahk_exe RobloxPlayerBeta.exe"   ; unverified for your Roblox install; use Window Spy to check
PollMs         := 20            ; pause between scans
ReactionMs     := [120, 300]    ; wait between seeing the bubble and clicking it
CooldownMs     := [1200, 1800]  ; after a click, the bubble is ignored for this long
ClickJitterPx  := 10            ; the click lands within this many pixels of the bubble center
MaxAttempts    := 4             ; clicks tried on one bubble before giving up
HoverMs        := [80, 140]     ; mouse rests on the bubble before pressing, so Roblox registers the hover
HoldMs         := [60, 110]     ; how long the button is held down
RetryWaitMs    := [260, 360]    ; after each click, wait this long and look again before trying once more
NoBubbleTimeoutMs := 0          ; stop if no bubble was seen for this long; 0 means never

running := false
lastSeen := 0
lastHit := []
showHits := false
clicks := 0

gW := A_ScreenWidth
gH := A_ScreenHeight
gBits := 0
gDcScreen := 0
gDcMem := 0
gBitmap := 0
InitGrab()
OnExit(Cleanup)

boxGuis := []
statusGui := ""
statusOutline := ""
statusText := ""
statusClicks := ""
BuildStatus()
SetTimer KeepOnTop, 300

F9::Start()
F10::Stop("F10 pressed")
F7::ToggleHits()
F8::Sample()

Start() {
    global running, lastSeen
    if running {
        Note "already running (F10 stops)"
        return
    }
    if !WinActive(WinMatch) {
        MsgBox "Not started: the Roblox window is not active, or WinMatch does not match it."
        return
    }
    running := true
    lastSeen := A_TickCount
    SetTimer Tick, PollMs
    SetStatus(true)
    Note "snipe 2x macro ON (F10 stops)"
}

Tick() {
    global running, lastSeen, clicks
    if !running
        return
    if !WinActive(WinMatch) {
        Stop("Roblox lost focus")
        return
    }
    if NoBubbleTimeoutMs > 0 && A_TickCount - lastSeen > NoBubbleTimeoutMs {
        Stop("no bubble seen for " NoBubbleTimeoutMs // 1000 " s")
        return
    }
    if !BubbleVisible()
        return

    SetTimer Tick, 0
    lastSeen := A_TickCount
    if showHits
        ShowHit()
    Sleep Random(ReactionMs[1], ReactionMs[2])
    if !Ready() {
        Stop("interrupted before the click")
        return
    }
    if !BubbleVisible() {
        SetTimer Tick, PollMs
        return
    }
    if ClickBubbleUntilGone() {
        clicks++
        statusClicks.Text := "CLICKS: " clicks
        Note "x2 bubble clicked and gone (" clicks " so far)"
    } else {
        Note "clicked, but the bubble is still there"
    }
    Sleep Random(CooldownMs[1], CooldownMs[2])
    lastSeen := A_TickCount
    if running
        SetTimer Tick, PollMs
}

Ready() => running && WinActive(WinMatch)

Stop(reason) {
    global running
    running := false
    SetTimer Tick, 0
    SetStatus(false)
    Note "snipe 2x macro OFF: " reason
}

; Clicks the bubble and only reports success once it has really disappeared, trying again if it is still there.
; The mouse goes back to where it was afterwards.
ClickBubbleUntilGone() {
    MouseGetPos &oldX, &oldY
    gone := false
    Loop MaxAttempts {
        if !BubbleVisible() {
            gone := A_Index > 1
            break
        }
        PressAt(lastHit[1], lastHit[2])
        Sleep Random(RetryWaitMs[1], RetryWaitMs[2])
        if !Ready()
            break
    }
    if !gone && Ready()
        gone := !BubbleVisible()
    MouseMove oldX, oldY, 4
    return gone
}

; Moves onto the bubble, rests a moment, then holds the left button down and releases it.
PressAt(cx, cy) {
    targetX := cx + Random(-ClickJitterPx, ClickJitterPx)
    targetY := cy + Random(-ClickJitterPx, ClickJitterPx)
    MouseMove targetX, targetY, 4
    MouseMove 2, 1, 2, "R"
    Sleep Random(HoverMs[1], HoverMs[2])
    Click "Down"
    Sleep Random(HoldMs[1], HoldMs[2])
    Click "Up"
}

; ---- Screen capture and bubble detection -----------------------------------------------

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

IsHand(x, y) {
    if x < 0 || y < 0 || x >= gW || y >= gH
        return false
    return (NumGet(gBits, (y * gW + x) * 4, "UInt") & 0xFFFFFF) = HandColor
}

; The bubble body is a vertical gradient from (210,135,253) at the top to (136,51,231) at the bottom.
IsPurple(x, y) {
    if x < 0 || y < 0 || x >= gW || y >= gH
        return false
    c := NumGet(gBits, (y * gW + x) * 4, "UInt")
    r := (c >> 16) & 0xFF
    g := (c >> 8) & 0xFF
    b := c & 0xFF
    d := r - g
    return b >= 225 && r >= 125 && r <= 220 && g >= 40 && g <= 145 && d >= 60 && d <= 100
}

BubbleVisible() {
    global lastHit
    try {
        if !GrabScreen()
            return false
        found := FindBubble(&hit)
    } catch {
        return false
    }
    if found
        lastHit := hit
    return found
}

FindBubble(&hit) {
    checks := 0
    y := 0
    while y < gH {
        rowBase := y * gW * 4
        x := 0
        while x < gW {
            if (NumGet(gBits, rowBase + x * 4, "UInt") & 0xFFFFFF) = HandColor {
                if VerifyBubble(x, y, &hit)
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

; Is the hand-colored pixel (px, py) part of the hand icon of a purple bubble? On success, hit = [centerX, centerY].
VerifyBubble(px, py, &hit) {
    minX := 1000000
    minY := 1000000
    maxX := -1
    maxY := -1
    count := 0
    y := py - 90
    while y <= py + 90 {
        x := px - 75
        while x <= px + 75 {
            if IsHand(x, y) {
                count++
                minX := Min(minX, x)
                maxX := Max(maxX, x)
                minY := Min(minY, y)
                maxY := Max(maxY, y)
            }
            x += 2
        }
        y += 2
    }
    handW := maxX - minX
    handH := maxY - minY
    if count < 200 || handW < 40 || handW > 95 || handH < 55 || handH > 115
        return false

    cx := (minX + maxX) // 2 + 3
    cy := (minY + maxY) // 2 + 1
    purple := 0
    Loop 8 {
        angle := (A_Index - 1) * 0.7853981634
        if IsPurple(Round(cx + 68 * Cos(angle)), Round(cy + 68 * Sin(angle)))
            purple++
    }
    if purple < 5
        return false
    hit := [cx, cy]
    return true
}

; ---- Helpers and overlays --------------------------------------------------------------

; F8 copies the position and color under the mouse cursor. Only useful while the cursor is free.
Sample() {
    CoordMode "Pixel", "Screen"
    MouseGetPos &x, &y
    text := "x=" x " y=" y " color=" PixelGetColor(x, y)
    A_Clipboard := text
    Note text " (copied)"
}

Note(text) {
    ToolTip text
    SetTimer () => ToolTip(), -3000
}

; F7 turns on a purple frame around every bubble the script detects, shown for a moment. The frame is
; drawn outside the bubble and is click-through, so it does not disturb detection or take focus.
ToggleHits() {
    global showHits
    showHits := !showHits
    Note "detection frames " (showHits ? "ON" : "OFF")
}

ShowHit() {
    ClearBoxes()
    DrawBox(lastHit[1] - 86, lastHit[2] - 86, lastHit[1] + 86, lastHit[2] + 86)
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

; Small rounded status window in the top-right corner: click-through, never takes focus from the game.
BuildStatus() {
    global statusGui, statusOutline, statusText, statusClicks
    ; Two stacked rounded windows: a neon purple one behind, and a dark one in front that is 1 px smaller
    ; on every side, so the purple shows as a thin rounded outline.
    radius := 14
    statusOutline := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x8000020")
    statusOutline.BackColor := "BF00FF"

    statusGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x8000020")
    statusGui.BackColor := "14141F"
    statusGui.MarginX := 16
    statusGui.MarginY := 10
    statusGui.SetFont("s13 cBF00FF", "Segoe UI Symbol")
    dot := statusGui.AddText("w20", Chr(0x25CF))
    statusGui.SetFont("s11 bold cWhite", "Consolas")
    statusText := statusGui.AddText("x+6 yp+2 w170", "")
    statusGui.SetFont("s10 bold cB79CFF", "Consolas")
    statusClicks := statusGui.AddText("xm y+6 w196", "CLICKS: 0")
    statusGui.SetFont("s9 norm cB79CFF", "Consolas")
    statusGui.AddText("xm y+8 w196", "F9   start`nF10  stop`nF7   show detections`nF8   copy cursor color")

    statusGui.Show("NoActivate Hide AutoSize")
    statusGui.GetPos(, , &width, &height)
    x := A_ScreenWidth - width - 17
    y := 16
    statusOutline.Show("NoActivate x" (x - 1) " y" (y - 1) " w" (width + 2) " h" (height + 2))
    WinSetRegion("0-0 W" (width + 2) " H" (height + 2) " R" radius "-" radius, "ahk_id " statusOutline.Hwnd)
    statusGui.Show("NoActivate x" x " y" y)
    WinSetRegion("0-0 W" width " H" height " R" (radius - 1) "-" (radius - 1), "ahk_id " statusGui.Hwnd)
    SetStatus(false)
}

SetStatus(on) {
    statusText.Text := on ? "STATUS: ON" : "STATUS: OFF"
    statusText.SetFont(on ? "cLime" : "cRed")
}

; Windows can push a window that is "always on top" below a newly opened game window.
; Setting the flag again a few times a second brings the status window and the frames back up without taking focus.
KeepOnTop() {
    WinSetAlwaysOnTop true, "ahk_id " statusOutline.Hwnd
    WinSetAlwaysOnTop true, "ahk_id " statusGui.Hwnd
    for g in boxGuis
        WinSetAlwaysOnTop true, "ahk_id " g.Hwnd
}
