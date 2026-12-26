#Requires AutoHotkey v2.0
#SingleInstance Force
; @name: Mithril Mining
; @game: Minecraft
; @category: Minecraft macro
; @desc: Finds mithril, aims like a human and mines on.
; @version: v2.9.1
; @color: 8A5A14
; @icon: MINE
; @order: 3
#Include "%A_ScriptDir%\lib\overlay.ahk"
#Include "%A_ScriptDir%\lib\blockreader.ahk"
#Include "%A_ScriptDir%\lib\modlink.ahk"
#Include "%A_ScriptDir%\lib\blocks.ahk"
#Include "%A_ScriptDir%\lib\particles.ahk"
#Include "%A_ScriptDir%\lib\modmine.ahk"
CoordMode "Mouse", "Screen"

; ---- Which blocks count --------------------------------------------------------------------
; Colors taken from your screenshots: the 60x60 pixels around the crosshair while "Targeted Block"
; named each block (polished_diorite: the white block under the crosshair in your last screenshot), grouped into 8-step color buckets that cover at least 2 % of that patch.
; They are as lit at those spots: a block in a brighter or darker place can fall outside them.
; Fix that in the game: aim at the block, press the learn key (F8) and the script learns the colors around the crosshair.
BaseBlocks := Map(
    "cyan_terracotta", [0x34342C],
    "dark_prismarine", [0x14241C, 0x1C241C, 0x141C14, 0x1C2C24, 0x1C3C2C, 0x1C342C, 0x1C3424, 0x141C1C, 0x1C2C1C],
    "prismarine", [0x3C6454, 0x1C5434, 0x4C745C, 0x4C6C54, 0x647C6C, 0x4C7454],
    "prismarine_bricks", [0x2C4C44, 0x2C544C, 0x3C5C54, 0x34544C, 0x2C5444, 0x546C64, 0x243C34, 0x2C443C, 0x1C3C2C, 0x345C4C, 0x44645C, 0x3C645C],
    "light_blue_wool", [0x143C44, 0x1C444C, 0x143C4C, 0x14444C, 0x244C54, 0x1C4C54, 0x143444, 0x1C4C4C, 0x1C3C44, 0x0C2C3C],
    "gray_wool", [0x2C2C2C, 0x2C342C, 0x343C34, 0x343434],
    "polished_diorite", [0xB4B4B4, 0xA4A4A4, 0xACACA4, 0xA4A49C, 0xACACAC, 0x9C9C9C, 0xBCBCBC, 0xB4B4AC, 0xBCBCB4, 0x9C9C94, 0x949C94, 0x949494, 0xC4C4C4, 0xCCCCC4, 0xD4CCCC, 0xBCB4B4, 0xCCCCCC, 0xC4BCBC, 0xC4C4BC]
)
; Right now the three prismarine types, light_blue_wool and polished_diorite are on. Turn a block type on or off by setting it to true or false. The two gray ones (gray_wool, cyan_terracotta) are
; almost the same color as plain stone and dark wood, so they can match things that cannot be mined.
BlockOn := Map("cyan_terracotta", false, "dark_prismarine", true, "prismarine", true
    , "prismarine_bricks", true, "light_blue_wool", true, "gray_wool", false, "polished_diorite", true)
ColorTol := 11                  ; how far a pixel may be from a palette color (RGB distance); lower = stricter
; A mined block turns into bedrock, which cannot be mined. Bedrock and plain stone are recognized by their
; light, colorless gray: brightness between BedrockMin and BedrockMax, and the three color channels within
; BedrockSpread of each other. Measured on your bedrock screenshot: about 57 % of its pixels fit this (the
; brightest bedrock pixels are about 125), while none of the pixels around the crosshair on your mineable blocks
; do: gray_wool tops out near 60 and polished_diorite starts near 142, so BedrockMax sits in between.
BedrockMin       := 68
BedrockMax       := 135
BedrockSpread    := 16
BedrockMaxShare  := 0.12        ; a box or cell with more bedrock-gray than this does not count as mineable
; ------------------------------------------------------------------------------------------

; ---- Screen layout, measured on your 1920x1080 screenshots (scaled for other sizes) ------
; Area that is searched: leaves out the event bar and top texts, the commission panel, the scoreboard,
; the hotbar and the status bars. The held pickaxe at the bottom right is cut out separately.
ScanRectRef    := [250, 130, 1700, 880]      ; left, top, right, bottom
ExcludeRef     := [[1450, 640, 1700, 880]]   ; left, top, right, bottom
; ------------------------------------------------------------------------------------------

; ---- Uncalibrated tuning values: test them in the game and adjust ---------------------------
CountsPerPixel := 1.0           ; mouse counts needed to move the view by one screen pixel; the aim keys (PgUp/PgDn) change it live
AimGain        := [90, 100]     ; percent of the remaining error covered by each aiming move
AimTolPx       := 18            ; close enough to a target
AimTries       := 4             ; aiming moves before giving up on one target
CenterHotMin   := 0.50          ; share of the crosshair box that must be mineable to count as "on a block"
HotFrac        := 0.55          ; share of a 40 px cell that must match to count as a mineable cell
MineTimeoutMs  := 12000         ; one block taking longer than this counts as stuck (out of reach or unbreakable)
BedDoneMin     := 0.30          ; share of the crosshair box that is bedrock-gray = the block is mined away
ApproachMaxMs  := 3000          ; longest walk toward a block that is still out of reach
MineLostMs     := 900           ; nothing mineable and no bedrock under the crosshair for this long: give up on it
ForwardTapMs   := [260, 650]    ; one walk forward when stuck or when nothing is around
TurnCounts     := [180, 520]    ; mouse counts of one search turn; the angle depends on your sensitivity
HopPx          := [160, 420]    ; how far the aim jumps to a different block after repeated stuck
ReactionMs     := [20, 60]      ; short pause after a block breaks
BreakEveryMin  := [8, 18]       ; a short pause now and then, like a person; set both to 0 for none
BreakSec       := [5, 16]
MaxRunMin      := 0             ; stop by itself after this many minutes; 0 = never
WinMatch       := "ahk_exe javaw.exe"   ; same as your fishing macro
; ------------------------------------------------------------------------------------------

ScanStep     := 8               ; sample every 8th pixel
CellSamples  := 5               ; a cell is 5x5 samples = 40x40 pixels
CenterHalf   := 20              ; crosshair box is 41x41 pixels
CenterStep   := 4

running := false
held := false
wDown := false
mined := 0
stuckCount := 0
searchFails := 0
startTick := 0
nextBreakAt := 0
showScan := false
hotCells := []
lastTarget := []
debugDone := 0
useReadout := false
useMod := false
badBlocks := Map()
badSpots := []
emptyReads := 0
calibrated := 0

gW := A_ScreenWidth
gH := A_ScreenHeight
gBits := 0
gDcScreen := 0
gDcMem := 0
gBitmap := 0
gLut := Buffer(32768, 0)
gBedLut := Buffer(32768, 0)
InitGrab()
ScaleLayout()
DirCreate A_AppData "\WrenchMacros"
IniFile := A_AppData "\WrenchMacros\mining.ini"
learned := []
LoadSettings()
BuildBedrockLut()
BuildLut()
DllCall("winmm\timeBeginPeriod", "UInt", 1)
qpcFreq := 0
DllCall("QueryPerformanceFrequency", "Int64*", &qpcFreq)
OnExit(Cleanup)

boxGuis := []
scanGuis := []
Overlay_Init("Mithril Mining", WinMatch, [
    Map("id", "start", "label", "Start", "default", "F9", "fn", Start, "show", true),
    Map("id", "stop", "label", "Stop", "default", "F10", "fn", () => Stop("stop key pressed"), "show", true),
    Map("id", "detect", "label", "Show search area", "default", "F7", "fn", ToggleScan, "show", true),
    Map("id", "learn", "label", "Learn color at crosshair", "default", "F8", "fn", LearnColor, "show", false),
    Map("id", "forget", "label", "Forget learned colors", "default", "F6", "fn", ForgetLearned, "show", false),
    Map("id", "readout", "label", "Set up block readout", "default", "F4", "fn", ForceDebugSetup, "show", false),
    Map("id", "calibrate", "label", "Calibrate aim", "default", "Insert", "fn", CalibrateNow, "show", false),
    Map("id", "blocks", "label", "Block overlay (needs the mod)", "default", "Home", "fn", BoToggle, "show", false),
    Map("id", "aimup", "label", "Aim moves bigger", "default", "PgUp", "fn", () => TuneAim(1.15), "show", false),
    Map("id", "aimdown", "label", "Aim moves smaller", "default", "PgDn", "fn", () => TuneAim(1 / 1.15), "show", false)])
SetTimer KeepFramesOnTop, 300

Start() {
    global running, mined, stuckCount, searchFails, startTick, nextBreakAt, useReadout, useMod, badBlocks
    if running {
        Note "already running (" Overlay_KeyOf("stop") " stops)"
        return
    }
    if !WinActive(WinMatch) {
        MsgBox "Not started: the Minecraft window is not active, or WinMatch does not match it."
        return
    }
    ; With the BlockProbe mod the macro works from its coordinates only: no screen scanning at all.
    useMod := IsObject(ModRead())
    badBlocks := Map()
    if useMod {
        BlocksWriteWanted(BlockOn)
        if !ModCalibrate() {
            MsgBox "Not started: turning the view did not show up in the mod's data. Are you in a world, with no menu open?"
            return
        }
        mined := 0
        stuckCount := 0
        searchFails := 0
        startTick := A_TickCount
        nextBreakAt := BreakEveryMin[2] > 0 ? A_TickCount + Random(BreakEveryMin[1], BreakEveryMin[2]) * 60000 : 0
        Sleep 400
        running := true
        SetStatus(true)
        Note "mining by BlockProbe coordinates, " Round(CountsPerDeg, 1) " counts per degree (" Overlay_KeyOf("stop") " stops)"
        SetTimer ModLoop, -1
        return
    }
    if PaletteCount() = 0 {
        MsgBox "Not started: no block colors are on. Turn a block type on in BlockOn, or aim at a block and press " Overlay_KeyOf("learn") "."
        return
    }
    ; The macro wants Minecraft's "Targeted Block" readout (top left). If it is not on screen and was never set
    ; up, do the one-time setup first. Looking at air also hides it, so after a successful setup this is skipped.
    if !DebugReadoutVisible() && !debugDone {
        if !SetupDebugReadout()
            return
    }
    ; With the readout on, the block under the crosshair is read from the top left (its name), which is far more
    ; reliable than judging colors; the colors are only a fallback and a way to find blocks in the picture.
    if GrabScreen()
        useReadout := ReadTargetedBlock() != "" || debugDone = 1
    Note "no BlockProbe mod found, using the screen"
    if !calibrated && !CalibrateAim()
        Note "aim calibration did not work, using CountsPerPixel " CountsPerPixel
    mined := 0
    stuckCount := 0
    searchFails := 0
    startTick := A_TickCount
    nextBreakAt := BreakEveryMin[2] > 0 ? A_TickCount + Random(BreakEveryMin[1], BreakEveryMin[2]) * 60000 : 0
    running := true
    SetStatus(true)
    Note "mining macro ON (" Overlay_KeyOf("stop") " stops)"
    SetTimer MainLoop, -1
}

Stop(reason) {
    global running
    if !running && reason != "stop key pressed"
        return
    running := false
    ReleaseAll()
    SetStatus(false)
    SetState("")
    Note "mining macro OFF: " reason
}

Ready() => running && WinActive(WinMatch)

; ---- The loop: look, aim, mine, walk -------------------------------------------------------

MainLoop() {
    global running, searchFails, nextBreakAt, lastTarget
    while running {
        if !WinActive(WinMatch) {
            Stop("Minecraft lost focus")
            return
        }
        if MaxRunMin > 0 && A_TickCount - startTick > MaxRunMin * 60000 {
            Stop("MaxRunMin reached")
            return
        }
        if nextBreakAt && A_TickCount > nextBreakAt {
            TakeBreak()
            nextBreakAt := A_TickCount + Random(BreakEveryMin[1], BreakEveryMin[2]) * 60000
            continue
        }
        if !GrabScreen() {
            Sleep 100
            continue
        }
        if OnMineable() {
            searchFails := 0
            MineCurrent()
            continue
        }
        SetState("LOOKING")
        target := useMod ? ModFindTarget() : []
        if target.Length = 0 && useMod && ModTurnToNearest()
            continue
        if target.Length = 0
            target := FindTarget(0)
        if target.Length = 0 {
            SearchTurn()
            continue
        }
        searchFails := 0
        lastTarget := target
        if showScan
            ShowTarget(target)
        AimAt(target)
    }
    ReleaseAll()
}

; True when the block under the crosshair is one this macro mines. With the readout on, this is its name from the top
; left; without it, the colors in the crosshair box decide. Needs a fresh GrabScreen().
OnMineable() {
    if useReadout
        return IsWantedId(ReadTargetedBlock())
    return CenterHotFrac() >= CenterHotMin
}

IsWantedId(id) => id != "" && id != "?" && id != "bedrock" && BlockOn.Has(id) && BlockOn[id]

; Holds the mining click on the block under the crosshair until it has turned into bedrock (that is how a mined
; block looks here). The break cracks darken the block a little, so a dip in the block colors does not end it:
; only bedrock under the crosshair ends it, and the click stays held the whole time so the progress is not reset.
MineCurrent() {
    global mined, stuckCount
    SetState("MINING  " mined " blocks")
    PressMine()
    t0 := A_TickCount
    lastBlock := t0
    bedHits := 0
    lastId := ""
    lastNudge := t0
    while Ready() {
        Sleep Random(8, 16)
        if !(useReadout ? GrabReadout() : GrabScreen())
            continue
        if useReadout {
            id := ReadTargetedBlock()
            isBed := id = "bedrock"
            present := IsWantedId(id)
        } else {
            CenterStats(&hot, &bed)
            isBed := bed >= BedDoneMin
            present := hot >= CenterHotMin * 0.4
        }
        if isBed {
            bedHits++
            if bedHits >= (useReadout ? 1 : 2) {
                ReleaseMine()
                mined++
                stuckCount := 0
                SetState("MINING  " mined " blocks")
                Sleep Random(ReactionMs[1], ReactionMs[2])
                return
            }
            continue
        }
        bedHits := 0
        if present {
            lastBlock := A_TickCount
            if useReadout && id != lastId {
                lastId := id
                SetState("MINING  " StrReplace(id, "_", " ") "  |  " mined)
            }
        }
        else if A_TickCount - lastBlock > MineLostMs {
            ReleaseMine()
            return
        }
        if A_TickCount - lastNudge > 2600 && A_TickCount - t0 > 2600 {
            NudgeForward()
            lastNudge := A_TickCount
        }
        if A_TickCount - t0 > MineTimeoutMs {
            ReleaseMine()
            Unstick()
            return
        }
    }
    ReleaseMine()
}

Unstick() {
    global stuckCount
    stuckCount++
    if Mod(stuckCount, 3) = 0 {
        SetState("HOPPING")
        if GrabScreen() {
            target := FindTarget(Random(HopPx[1], HopPx[2]))
            if target.Length > 0
                AimAt(target)
        }
    } else {
        WalkForward(Random(ForwardTapMs[1], ForwardTapMs[2]))
    }
}

; Nothing mineable in view: turn the view a bit, and after a few fails walk forward.
SearchTurn() {
    global searchFails, badSpots
    badSpots := []
    SetState("SEARCHING")
    searchFails++
    dir := Random(0, 1) ? 1 : -1
    HumanMove(dir * Random(TurnCounts[1], TurnCounts[2]), Random(-45, 45))
    Sleep Random(50, 110)
    if searchFails >= 4 {
        WalkForward(Random(ForwardTapMs[1], ForwardTapMs[2]))
        searchFails := 0
    }
}

; ---- Aim calibration -----------------------------------------------------------------------
; How many mouse counts turn the view by one screen pixel depends on the in-game sensitivity and the field of view,
; so it is measured once: turn the view by a known number of counts and find by how many pixels the picture slid
; (a sum of absolute differences over a strip of the screen, with the crosshair left out). The result is saved.

CalibrateNow() {
    if running {
        Note "stop the macro first (" Overlay_KeyOf("stop") ")"
        return
    }
    if !WinActive(WinMatch) {
        Note "open Minecraft first"
        return
    }
    if IsObject(ModRead()) {
        Note ModCalibrate() ? "aim calibrated by the mod: " Round(CountsPerDeg, 1) " counts per degree" : "calibration failed, are you in a world?"
        return
    }
    Note CalibrateAim() ? "aim calibrated: " CountsPerPixel " counts per pixel" : "calibration failed, try again looking at a wall"
}

CalibrateAim() {
    global CountsPerPixel, calibrated
    cpp := CalibratePass(120, 8, 700)
    if !cpp
        return false
    ; second pass with a turn of about 300 pixels for a precise value
    cpp2 := CalibratePass(Round(300 * cpp), 100, 650)
    if cpp2
        cpp := cpp2
    CountsPerPixel := Round(cpp, 3)
    calibrated := 1
    SaveSettings()
    return true
}

; Turns the view by `counts` to the right and measures the slide in pixels; gives counts per pixel or 0.
CalibratePass(counts, smin, smax) {
    if !GrabScreen()
        return 0
    cx := gW // 2
    cy := gH // 2
    step := 6
    x0 := cx - 100
    y0 := cy - 150
    smax := Min(smax, x0 - 3)
    refs := []
    xs := []
    ys := []
    Loop 34 {
        x := x0 + (A_Index - 1) * step
        Loop 50 {
            y := y0 + (A_Index - 1) * step
            if Abs(x - cx) < 30 && Abs(y - cy) < 30
                continue
            xs.Push(x)
            ys.Push(y)
            refs.Push((NumGet(gBits, (y * gW + x) * 4, "UInt") >> 8) & 0xFF)
        }
    }
    sent := 0
    Loop 20 {
        tgt := Round(counts * A_Index / 20)
        MouseRel(tgt - sent, 0)
        sent := tgt
        Sleep 10
    }
    Sleep 220
    ok := GrabScreen()
    Loop 20 {
        tgt := Round(counts * (20 - A_Index) / 20)
        MouseRel(tgt - sent, 0)
        sent := tgt
        Sleep 10
    }
    Sleep 150
    if !ok
        return 0
    n := refs.Length
    best := 1e18
    bestShift := 0
    total := 0
    tried := 0
    sh := smin
    while sh <= smax {
        sad := 0
        i := 1
        while i <= n {
            sad += Abs(refs[i] - ((NumGet(gBits, (ys[i] * gW + xs[i] - sh) * 4, "UInt") >> 8) & 0xFF))
            if sad > best
                break
            i++
        }
        total += Min(sad, best)
        tried++
        if sad < best {
            best := sad
            bestShift := sh
        }
        sh += 2
    }
    if !bestShift
        return 0
    ; refine by one pixel around the best coarse shift
    for sh in [bestShift - 1, bestShift + 1] {
        sad := 0
        i := 1
        while i <= n {
            sad += Abs(refs[i] - ((NumGet(gBits, (ys[i] * gW + xs[i] - sh) * 4, "UInt") >> 8) & 0xFF))
            i++
        }
        if sad < best {
            best := sad
            bestShift := sh
        }
    }
    ; a clear minimum is needed, otherwise the picture had no usable detail (or something moved)
    mean := 0
    sh := smin
    cnt := 0
    while sh <= smax && cnt < 40 {
        sad := 0
        i := 1
        while i <= n {
            sad += Abs(refs[i] - ((NumGet(gBits, (ys[i] * gW + xs[i] - sh - 1) * 4, "UInt") >> 8) & 0xFF))
            i += 4
        }
        mean += sad * 4
        cnt++
        sh += Max(1, (smax - smin) // 40)
    }
    mean /= Max(1, cnt)
    if best > mean * 0.75
        return 0
    return counts / bestShift
}

; Moves the view onto a target in one smooth move (a second small one only if still off). With the readout on, the
; arrival is checked by the block's name; a spot that turns out not to be one of the blocks (dark stone, bedrock
; that looks like a block by color) is remembered in badSpots, so the macro does not aim at it again.
AimAt(target) {
    SetState("AIMING")
    Loop AimTries {
        if !Ready()
            return
        ex := target[1] - gW // 2 + Random(-6, 6)
        ey := target[2] - gH // 2 + Random(-6, 6)
        if Abs(ex) <= AimTolPx && Abs(ey) <= AimTolPx {
            if useReadout
                ArrivedCheck(target)
            return
        }
        gain := Random(AimGain[1], AimGain[2]) / 100
        mx := Round(ex * CountsPerPixel * gain)
        my := Round(ey * CountsPerPixel * gain)
        HumanMove(mx, my)
        ShiftBad(mx, my)
        if useReadout {
            if WaitMineable(150)
                return
        } else {
            Sleep Random(60, 130)
            if !GrabScreen()
                return
            if OnMineable()
                return
        }
        if !GrabScreen()
            return
        if useMod
            Sleep Random(60, 90)
        again := useMod ? ModFindTarget() : []
        if again.Length = 0 && useMod {
            if !GrabScreen()
                return
        }
        if again.Length = 0
            again := FindTarget(0)
        if again.Length = 0
            return
        target := again
    }
    if useReadout
        ArrivedCheck(target)
}

; The crosshair is on a target. With the readout on it must name one of our blocks. If the readout is empty
; while the colors say there is a block right there, the block is out of reach (the readout and the pickaxe
; both only work within reach): walk toward it. Anything else is a spot to leave alone.
ArrivedCheck(target) {
    if WaitMineable(160)
        return true
    if useMod {
        b := ModBlock()
        if IsObject(b) && IsWantedId(b["id"]) && !b["inreach"] && Approach()
            return true
    }
    if GrabScreen() && ReadTargetedBlock() = "" && CenterHotFrac() >= CenterHotMin && Approach()
        return true
    MarkBad(target)
    return false
}

; Walks forward while the crosshair stays on the block, until the readout shows a block (it is in reach now).
Approach() {
    global wDown
    SetState("APPROACHING")
    Send "{w down}"
    wDown := true
    t0 := A_TickCount
    id := ""
    while Ready() && A_TickCount - t0 < ApproachMaxMs {
        Sleep 10
        if useMod {
            b := ModBlock()
            if IsObject(b) {
                id := b["id"]
                if !IsWantedId(id) || b["inreach"]
                    break
                continue
            }
        }
        if GrabReadout() {
            id := ReadTargetedBlock()
            if id != ""
                break
        }
    }
    Send "{w up}"
    wDown := false
    Sleep Random(30, 70)
    if useMod && IsObject(b := ModBlock())
        return IsWantedId(b["id"]) && b["inreach"]
    return IsWantedId(id)
}

; A short step forward while the mining click stays held: for a block that is slow to break because it is just
; out of reach.
NudgeForward() {
    global wDown
    Send "{w down}"
    wDown := true
    Sleep Random(130, 220)
    Send "{w up}"
    wDown := false
}

; Polls the readout (only the top-left corner is grabbed, so this is fast) until it shows one of our blocks.
WaitMineable(ms) {
    t0 := A_TickCount
    while A_TickCount - t0 < ms {
        if GrabReadout() && IsWantedId(ReadTargetedBlock())
            return true
        Sleep 8
    }
    return false
}

MarkBad(t) {
    global badSpots, useReadout, emptyReads, badBlocks
    if t.Length >= 3
        badBlocks[t[3]] := A_TickCount
    ; If the readout is empty again and again right on a target, it has probably been switched off in the game:
    ; go back to judging by colors instead of standing around.
    if ReadTargetedBlock() = "" {
        emptyReads++
        if emptyReads >= 4 {
            useReadout := false
            emptyReads := 0
            Note "block readout not visible, using colors instead"
        }
    } else
        emptyReads := 0
    badSpots.Push([t[1], t[2]])
    if badSpots.Length > 40
        badSpots.RemoveAt(1)
}

; The view moved by (dx, dy) mouse counts: what was at a screen position is now shifted the other way.
ShiftBad(dx, dy) {
    for b in badSpots {
        b[1] -= dx / CountsPerPixel
        b[2] -= dy / CountsPerPixel
    }
}

NearBad(x, y) {
    for b in badSpots {
        if Abs(b[1] - x) < 70 && Abs(b[2] - y) < 70
            return true
    }
    return false
}

WalkForward(ms) {
    global wDown, badSpots
    if !Ready()
        return
    badSpots := []
    SetState("WALKING")
    Send "{w down}"
    wDown := true
    t0 := A_TickCount
    while Ready() && A_TickCount - t0 < ms
        Sleep 15
    Send "{w up}"
    wDown := false
    Sleep Random(40, 100)
}

TakeBreak() {
    ReleaseAll()
    secs := Random(BreakSec[1], BreakSec[2])
    SetState("BREAK " secs " s")
    t0 := A_TickCount
    while running && A_TickCount - t0 < secs * 1000
        Sleep 200
}

PressMine() {
    global held
    if held
        return
    Click "Down"
    held := true
}

ReleaseMine() {
    global held
    if !held
        return
    Click "Up"
    held := false
}

ReleaseAll() {
    global wDown
    ReleaseMine()
    if wDown {
        Send "{w up}"
        wDown := false
    }
}

; ---- Human-like mouse movement -------------------------------------------------------------
; Relative moves (the game captures the cursor). A smooth start-and-stop speed curve, a slightly bent path,
; a little hand noise, and now and then a small overshoot that is corrected, with uneven step timing.

HumanMove(dx, dy, ms := 0) {
    dist := Sqrt(dx * dx + dy * dy)
    if dist < 1
        return
    if !ms
        ms := (80 + dist * 0.32) * Random(90, 115) / 100
    ms := Min(ms, 480)
    if dist > 300 && Random(1, 100) <= 12 {
        k := 1 + Random(30, 70) / 1000
        MoveCurve(dx * k, dy * k, ms)
        Sleep Random(40, 100)
        MoveCurve(dx * (1 - k), dy * (1 - k), Random(110, 180))
        return
    }
    MoveCurve(dx, dy, ms)
}

QpcNow() {
    DllCall("QueryPerformanceCounter", "Int64*", &c := 0)
    return c
}

; One smooth move: the position follows the clock (not a fixed number of steps), so a slow frame never makes it
; jump or stutter. The start-and-stop speed curve is a smootherstep and the path bends a little.
MoveCurve(dx, dy, ms) {
    dist := Sqrt(dx * dx + dy * dy)
    if dist < 1
        return
    px := -dy / dist
    py := dx / dist
    bend := dist * Random(-40, 40) / 1000
    t0 := QpcNow()
    sentX := 0
    sentY := 0
    Loop {
        if !running
            return
        t := Min(1, (QpcNow() - t0) * 1000 / qpcFreq / ms)
        s := t * t * t * (10 - 15 * t + 6 * t * t)
        arc := 4 * s * (1 - s) * bend
        if t >= 1 {
            tx := Round(dx)
            ty := Round(dy)
        } else {
            tx := Round(dx * s + px * arc)
            ty := Round(dy * s + py * arc)
        }
        if tx != sentX || ty != sentY {
            MouseRel(tx - sentX, ty - sentY)
            sentX := tx
            sentY := ty
        }
        if t >= 1
            break
        Sleep 1
    }
}

MouseRel(dx, dy) {
    DllCall("mouse_event", "UInt", 0x0001, "Int", dx, "Int", dy, "UInt", 0, "UPtr", 0)
}

; ---- Screen capture and block finding ------------------------------------------------------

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
    ReleaseAll()
    DllCall("winmm\timeEndPeriod", "UInt", 1)
    DllCall("DeleteObject", "Ptr", gBitmap)
    DllCall("DeleteDC", "Ptr", gDcMem)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", gDcScreen)
}

GrabScreen() {
    return DllCall("BitBlt", "Ptr", gDcMem, "Int", 0, "Int", 0, "Int", gW, "Int", gH
        , "Ptr", gDcScreen, "Int", 0, "Int", 0, "UInt", 0x40CC0020)
}

; Only the top-left corner of the screen, where the readout is: about ten times faster than a full grab, so
; the macro sees the block turn into bedrock within a few milliseconds.
GrabReadout() {
    s := Max(1, Round(gH / 360))
    return DllCall("BitBlt", "Ptr", gDcMem, "Int", 0, "Int", 0, "Int", Min(gW, Round(gW * 0.4) + 4), "Int", 36 * s
        , "Ptr", gDcScreen, "Int", 0, "Int", 0, "UInt", 0x40CC0020)
}

ScaleLayout() {
    global scanL, scanT, scanR, scanB, excl
    sx := gW / 1920
    sy := gH / 1080
    scanL := Round(ScanRectRef[1] * sx)
    scanT := Round(ScanRectRef[2] * sy)
    scanR := Round(ScanRectRef[3] * sx)
    scanB := Round(ScanRectRef[4] * sy)
    excl := []
    for r in ExcludeRef
        excl.Push([Round(r[1] * sx), Round(r[2] * sy), Round(r[3] * sx), Round(r[4] * sy)])
}

; A 32x32x32 lookup table over the 5 high bits of each color channel: 1 = close to a palette color.
BuildLut() {
    global gLut
    gLut := Buffer(32768, 0)
    reach := Ceil(ColorTol / 8) + 1
    for c in AllColors() {
        r := (c >> 16) & 0xFF
        g := (c >> 8) & 0xFF
        b := c & 0xFF
        r5 := r >> 3
        g5 := g >> 3
        b5 := b >> 3
        Loop 2 * reach + 1 {
            ri := r5 - reach + A_Index - 1
            if ri < 0 || ri > 31
                continue
            Loop 2 * reach + 1 {
                gi := g5 - reach + A_Index - 1
                if gi < 0 || gi > 31
                    continue
                Loop 2 * reach + 1 {
                    bi := b5 - reach + A_Index - 1
                    if bi < 0 || bi > 31
                        continue
                    dr := ri * 8 + 4 - r
                    dg := gi * 8 + 4 - g
                    db := bi * 8 + 4 - b
                    if dr * dr + dg * dg + db * db <= ColorTol * ColorTol
                        NumPut("UChar", 1, gLut, (ri << 10) | (gi << 5) | bi)
                }
            }
        }
    }
}

; Same table layout as the palette table: 1 = light colorless gray (bedrock or stone).
BuildBedrockLut() {
    global gBedLut
    Loop 32 {
        r := (A_Index - 1) * 8 + 4
        ri := A_Index - 1
        Loop 32 {
            g := (A_Index - 1) * 8 + 4
            gi := A_Index - 1
            Loop 32 {
                b := (A_Index - 1) * 8 + 4
                hi := Max(r, g, b)
                if hi >= BedrockMin && hi <= BedrockMax && hi - Min(r, g, b) <= BedrockSpread
                    NumPut("UChar", 1, gBedLut, (ri << 10) | (gi << 5) | (A_Index - 1))
            }
        }
    }
}

AllColors() {
    list := []
    for name, cols in BaseBlocks {
        if BlockOn.Has(name) && BlockOn[name]
            for c in cols
                list.Push(c)
    }
    for c in learned
        list.Push(c)
    return list
}

PaletteCount() => AllColors().Length

IsHot(v) => NumGet(gLut, (((v >> 19) & 31) << 10) | (((v >> 11) & 31) << 5) | ((v >> 3) & 31), "UChar")
IsBed(v) => NumGet(gBedLut, (((v >> 19) & 31) << 10) | (((v >> 11) & 31) << 5) | ((v >> 3) & 31), "UChar")

; Looks at the crosshair box (the few pixels right at the crosshair are skipped) and gives the share of it that
; is mineable and the share that is bedrock-gray.
CenterStats(&hot, &bed) {
    cx := gW // 2
    cy := gH // 2
    total := 0
    hits := 0
    beds := 0
    y := cy - CenterHalf
    while y <= cy + CenterHalf {
        row := y * gW * 4
        x := cx - CenterHalf
        while x <= cx + CenterHalf {
            if Abs(x - cx) > 8 || Abs(y - cy) > 8 {
                total++
                px := NumGet(gBits, row + x * 4, "UInt")
                if IsHot(px)
                    hits++
                if IsBed(px)
                    beds++
            }
            x += CenterStep
        }
        y += CenterStep
    }
    hot := total ? hits / total : 0
    bed := total ? beds / total : 0
}

; Share of the crosshair box that is mineable (0 when it is mostly bedrock-gray).
CenterHotFrac() {
    CenterStats(&hot, &bed)
    return bed >= BedrockMaxShare ? 0 : hot
}

; Finds the mineable 40x40 cell nearest to the crosshair (colored cells before gray ones) that is at least minDist pixels away from it.
; Picks at random among the three nearest so the choice is not always the same. Returns [x, y] or [].
FindTarget(minDist) {
    global hotCells
    cell := ScanStep * CellSamples
    need := Ceil(HotFrac * CellSamples * CellSamples)
    bedMax := Floor(BedrockMaxShare * CellSamples * CellSamples)
    cx := gW // 2
    cy := gH // 2
    best := []
    y := scanT
    while y + cell <= scanB {
        x := scanL
        while x + cell <= scanR {
            if !InExcluded(x, y, cell) {
                hits := 0
                bed := 0
                gray := 0
                yy := y
                Loop CellSamples {
                    row := yy * gW * 4
                    xx := x
                    Loop CellSamples {
                        px := NumGet(gBits, row + xx * 4, "UInt")
                        if IsHot(px) {
                            hits++
                            r := (px >> 16) & 0xFF
                            g := (px >> 8) & 0xFF
                            b := px & 0xFF
                            if Max(r, g, b) - Min(r, g, b) <= 12
                                gray++
                        }
                        if IsBed(px)
                            bed++
                        xx += ScanStep
                    }
                    yy += ScanStep
                }
                if hits >= need && bed <= bedMax && !NearBad(x + cell // 2, y + cell // 2) {
                    mx := x + cell // 2
                    my := y + cell // 2
                    d := Sqrt((mx - cx) ** 2 + (my - cy) ** 2)
                    ; Dark colorless cells look the same as the dark bedrock a mined block leaves behind, so
                    ; colored cells are preferred: a gray cell is ranked as if it were 700 px further away.
                    if d >= minDist
                        InsertNearest(best, [d + (gray * 2 > hits ? 700 : 0), mx, my])
                }
            }
            x += cell
        }
        y += cell
    }
    if best.Length = 0
        return []
    pick := best[Random(1, best.Length)]
    return [pick[2], pick[3]]
}

; Keeps the three smallest distances, smallest first.
InsertNearest(best, item) {
    at := best.Length + 1
    for i, other in best {
        if item[1] < other[1] {
            at := i
            break
        }
    }
    if at > 3
        return
    best.InsertAt(at, item)
    if best.Length > 3
        best.Pop()
}

InExcluded(x, y, cell) {
    for r in excl {
        if x < r[3] && x + cell > r[1] && y < r[4] && y + cell > r[2]
            return true
    }
    return false
}

; ---- Block readout: Minecraft's "Targeted Block" text in the top left --------------------------
; The text is drawn in the debug color 0xE0E0E0. In your screenshots the top-left corner holds about 6000 pixels of it
; with the readout on, and none without it. It only shows while the crosshair is on a block within reach.

DebugReadoutVisible() {
    if !GrabScreen()
        return false
    sx := gW / 1920
    sy := gH / 1080
    count := 0
    y := 0
    while y < Round(62 * sy) {
        row := y * gW * 4
        x := 0
        while x < Round(470 * sx) {
            v := NumGet(gBits, row + x * 4, "UInt")
            if Abs(((v >> 16) & 0xFF) - 224) <= 2 && Abs(((v >> 8) & 0xFF) - 224) <= 2 && Abs((v & 0xFF) - 224) <= 2
                count++
            x += 2
        }
        y++
    }
    return count >= 300
}

ForceDebugSetup() {
    if running {
        Note "stop the macro first (" Overlay_KeyOf("stop") ")"
        return
    }
    if !WinActive(WinMatch) {
        Note "click into Minecraft first"
        return
    }
    SetupDebugReadout()
}

; F3+F6 opens "Debug Options". Searches for looking_at_, switches looking_at_block_state to Always, closes the screen.
; Returns true when the Always button shows as selected afterwards. Otherwise the screen stays open for you.
SetupDebugReadout() {
    global debugDone
    Note "setting up the block readout (F3+F6)..."
    SendEvent "{F3 down}"
    Sleep 80
    SendEvent "{F6 down}"
    Sleep 80
    SendEvent "{F6 up}"
    Sleep 60
    SendEvent "{F3 up}"

    found := false
    Loop 14 {
        Sleep 150
        if GrabScreen() && FindSearchBox(&bx1, &by1, &bx2, &by2) {
            found := true
            break
        }
    }
    if !found {
        MsgBox "The Debug Options screen did not show up after F3+F6, so nothing was changed.`n`nIf it opened anyway, set looking_at_block_state to Always yourself, close it with Esc, and press the start key again."
        return false
    }
    scale := Max(1, Round((by2 - by1 + 1) / 20))
    MouseMove bx1 + 20 * scale, by1 + (by2 - by1) // 2, 3
    Click
    Sleep 200
    SendText "looking_at_"
    Sleep 450

    ; The first row is looking_at_block_state; its "Always" button sits right of the search box, a fixed distance below it.
    ; Distances measured on your screenshot (GUI scale 3): 44 px left of the box's right edge, 255 px below its top edge.
    cx := bx2 - Round(44 * scale / 3)
    cy := by1 + Round(255 * scale / 3)
    if !AlwaysSelected(cx, cy, scale) {
        MouseMove cx, cy, 4
        Click
        Sleep 250
    }
    ; A button under the mouse is drawn highlighted (yellow text), which hides the red "selected" text, so the
    ; mouse goes to an empty spot of the screen before the check.
    MouseMove bx1 - 120 * scale, by1 + 60 * scale, 4
    Sleep 350
    ok := AlwaysSelected(cx, cy, scale)
    if !ok {
        MsgBox "I could not confirm that looking_at_block_state is set to Always.`n`nClick Always on that row yourself, close the screen with Esc, and press the start key again."
        return false
    }
    Send "{Escape}"
    Sleep 350
    debugDone := 1
    SaveSettings()
    Note "block readout is on (looking_at_block_state = Always)"
    return true
}

; The selected state shows "Always" in red (0xFF5555 dimmed to 0xDF5050 by the screen). Counts reddish pixels around the button.
AlwaysSelected(cx, cy, scale) {
    if !GrabScreen()
        return false
    n := 0
    y := cy - 10 * scale
    while y <= cy + 10 * scale {
        row := y * gW * 4
        x := cx - 24 * scale
        while x <= cx + 24 * scale {
            if x >= 0 && y >= 0 && x < gW && y < gH {
                v := NumGet(gBits, row + x * 4, "UInt")
                r := (v >> 16) & 0xFF
                g := (v >> 8) & 0xFF
                b := v & 0xFF
                if r >= 0xC8 && r - g >= 0x70 && g >= 0x30 && g <= 0x90 && b >= 0x30 && b <= 0x90
                    n++
            }
            x++
        }
        y++
    }
    return n >= 12
}

; Finds the white-bordered search box on the Debug Options screen: a long pure-white line near the top, and the matching
; line below it. Gives the outer corners.
FindSearchBox(&x1, &y1, &x2, &y2) {
    minRun := Round(140 * gW / 1920)
    y := 0
    while y < gH // 3 {
        row := y * gW * 4
        x := 0
        start := -1
        last := -1
        while x < gW {
            if (NumGet(gBits, row + x * 4, "UInt") & 0xF8F8F8) = 0xF8F8F8 {
                if start < 0
                    start := x
                last := x
            } else if start >= 0 {
                if last - start >= minRun
                    break
                start := -1
            }
            x += 2
        }
        if start >= 0 && last - start >= minRun {
            x1 := start
            x2 := last
            y1 := y
            probe := x2 - 20
            yy := y1 + 8
            while yy < y1 + 160 && (NumGet(gBits, yy * gW * 4 + probe * 4, "UInt") & 0xF8F8F8) != 0xF8F8F8
                yy++
            if yy >= y1 + 160
                return false
            while yy < gH && (NumGet(gBits, (yy + 1) * gW * 4 + probe * 4, "UInt") & 0xF8F8F8) = 0xF8F8F8
                yy++
            y2 := yy
            return true
        }
        y += 2
    }
    return false
}

; ---- Learning colors and tuning ------------------------------------------------------------

; Learn key: adds the colors around the crosshair (31x31 pixels) to the palette and saves them.
LearnColor() {
    global learned
    if !GrabScreen() {
        Note "screen grab failed"
        return
    }
    counts := Map()
    total := 0
    cx := gW // 2
    cy := gH // 2
    Loop 31 {
        y := cy - 15 + A_Index - 1
        Loop 31 {
            x := cx - 15 + A_Index - 1
            if Abs(x - cx) <= 8 && Abs(y - cy) <= 8
                continue
            v := NumGet(gBits, (y * gW + x) * 4, "UInt") & 0xFFFFFF
            r := (v >> 16) & 0xFF
            g := (v >> 8) & 0xFF
            b := v & 0xFF
            if Max(r, g, b) < 18 || Min(r, g, b) > 190
                continue
            key := ((r >> 3) * 8 + 4) << 16 | ((g >> 3) * 8 + 4) << 8 | ((b >> 3) * 8 + 4)
            counts[key] := counts.Has(key) ? counts[key] + 1 : 1
            total++
        }
    }
    added := 0
    for key, n in counts {
        if total && n / total >= 0.04 && learned.Length < 48 && !HasColor(key) {
            learned.Push(key)
            added++
        }
    }
    BuildLut()
    SaveSettings()
    Note "learned " added " new colors (" learned.Length " learned in total)"
}

HasColor(key) {
    for c in learned {
        if c = key
            return true
    }
    return false
}

ForgetLearned() {
    global learned
    learned := []
    BuildLut()
    SaveSettings()
    Note "learned colors cleared; the built-in block colors stay"
}

TuneAim(factor) {
    global CountsPerPixel, calibrated
    calibrated := 1
    CountsPerPixel := Round(CountsPerPixel * factor, 3)
    SaveSettings()
    Note "CountsPerPixel " CountsPerPixel " (" Overlay_KeyOf("aimup") " = bigger aim moves, " Overlay_KeyOf("aimdown") " = smaller)"
}

LoadSettings() {
    global CountsPerPixel, learned, debugDone, calibrated
    try debugDone := Integer(IniRead(IniFile, "debug", "done", "0"))
    try calibrated := Integer(IniRead(IniFile, "settings", "calibrated", "0"))
    try CountsPerPixel := Number(IniRead(IniFile, "settings", "CountsPerPixel", CountsPerPixel))
    n := 0
    try n := Integer(IniRead(IniFile, "learned", "count", "0"))
    Loop Min(n, 48) {
        v := IniRead(IniFile, "learned", "c" A_Index, "")
        if v != ""
            learned.Push(Integer(v))
    }
}

SaveSettings() {
    try {
        IniWrite CountsPerPixel, IniFile, "settings", "CountsPerPixel"
        IniWrite calibrated, IniFile, "settings", "calibrated"
        IniWrite debugDone, IniFile, "debug", "done"
        IniDelete IniFile, "learned"
        IniWrite learned.Length, IniFile, "learned", "count"
        for i, c in learned
            IniWrite c, IniFile, "learned", "c" i
    }
}

; ---- Helpers and overlays ------------------------------------------------------------------

; The "show search area" key shows the searched area as a purple frame (click-through) and flashes a frame on every chosen target.
ToggleScan() {
    global showScan, scanGuis
    showScan := !showScan
    for g in scanGuis
        g.Destroy()
    scanGuis := []
    if showScan {
        for edge in [[scanL, scanT, scanR - scanL, 2], [scanL, scanB - 2, scanR - scanL, 2]
            , [scanL, scanT, 2, scanB - scanT], [scanR - 2, scanT, 2, scanB - scanT]]
            scanGuis.Push(MakeFrameEdge(edge[1], edge[2], edge[3], edge[4]))
        for r in excl {
            for edge in [[r[1], r[2], r[3] - r[1], 2], [r[1], r[4] - 2, r[3] - r[1], 2]
                , [r[1], r[2], 2, r[4] - r[2]], [r[3] - 2, r[2], 2, r[4] - r[2]]]
                scanGuis.Push(MakeFrameEdge(edge[1], edge[2], edge[3], edge[4]))
        }
    }
    Note "search area frame " (showScan ? "ON" : "OFF")
}

ShowTarget(target) {
    ClearBoxes()
    DrawBox(target[1] - 20, target[2] - 20, target[1] + 20, target[2] + 20)
    SetTimer ClearBoxes, -600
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
KeepFramesOnTop() {
    for g in boxGuis
        try WinSetAlwaysOnTop true, "ahk_id " g.Hwnd
    for g in scanGuis
        try WinSetAlwaysOnTop true, "ahk_id " g.Hwnd
}
