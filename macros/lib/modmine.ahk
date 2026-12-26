; Mining driven only by the BlockProbe mod: no screen grabs, no color search, no readout reading.
; The mod says where the blocks are (mc_blocks.txt), what the crosshair is on and where the camera points
; (mc_state.txt); this file turns that into aiming, mining and walking.
; Needs modlink.ahk and blocks.ahk, plus the macro's Ready(), PressMine(), ReleaseMine(), HumanMove(), MouseRel(),
; WalkForward(), SearchTurn(), TakeBreak(), Approach(), NudgeForward(), IsWantedId(), SetState(), Note().
; How fast the view turns to the next block (milliseconds for one move) and how long it waits for the mod to report the
; new view before checking. Lower numbers = faster, but a move below about 40 ms looks like a teleport.
ModMoveBaseMs := 35
ModMovePerCount := 0.10
ModMoveMaxMs := 220
ModSettleMs := [55, 80]
; Small mouse swirls now and then while mining and after a turn, like a hand that never lies perfectly still: the mouse
; goes around a little circle (radius in counts, so only a degree or two of view) and ends where it began.
; The path of a turn is not a straight smooth line: it bends to one side, wobbles like an S, speeds up and slows down a
; little, shakes slightly, and about half the time stops just short, pauses a moment and finishes with a short slow
; move, like a hand that flicks and then fine-tunes.
ModPathBend := 90           ; sideways bend, up to this many thousandths of the distance
ModPathWobble := [15, 45]   ; S wobble, thousandths of the distance
ModPathFinishChance := 50   ; percent of turns that end with a short fine-tune move
ModSwirlEveryMs := [600, 2000]
ModSwirlRadius := [1.5, 3.5]
ModReach := 5.0         ; blocks closer than this (eye to block, in blocks) count as within reach
ModNextKey := ""        ; "x,y,z" of the block the macro goes to next; the overlay draws a line to it
CountsPerDeg := 0       ; mouse counts for one degree of view turn, measured by ModCalibrate()

; Degrees from the current view to the point (wx, wy, wz): [turn right, look down]; negative is left and up.
ModAngles(cam, wx, wy, wz) {
    global RadPerDeg
    dx := wx - cam["x"], dy := wy - cam["y"], dz := wz - cam["z"]
    len := Sqrt(dx * dx + dy * dy + dz * dz)
    if len < 0.05
        return [0, 0]
    yawT := Atan2Rad(-dx, dz) / RadPerDeg
    pitT := ASin(Max(-1, Min(1, -dy / len))) / RadPerDeg
    dyaw := Mod(yawT - cam["yaw"], 360)
    if dyaw > 180
        dyaw -= 360
    else if dyaw < -180
        dyaw += 360
    return [dyaw, pitT - cam["pitch"]]
}

; Turns the view by degrees: the exact counts per degree come from ModCalibrate().
ModTurnBy(dyaw, dpit, gain := 1.0) {
    global CountsPerDeg
    mx := Round(Max(-150, Min(150, dyaw)) * CountsPerDeg * gain)
    my := Round(Max(-70, Min(70, dpit)) * CountsPerDeg * gain)
    dist := Sqrt(mx * mx + my * my)
    if dist < 1
        return
    ms := Min(ModMoveMaxMs, (ModMoveBaseMs + dist * ModMovePerCount) * Random(90, 112) / 100)
    if dist > 60 && Random(1, 100) <= ModPathFinishChance {
        k := Random(920, 975) / 1000
        ModPath(mx * k, my * k, ms * 0.9)
        Sleep Random(12, 32)
        ModPath(mx - Round(mx * k), my - Round(my * k), Random(35, 70))
        return
    }
    ModPath(mx, my, ms)
}

; One mouse move of (dx, dy) counts in ms milliseconds with a hand-made look. It always ends exactly at (dx, dy).
ModPath(dx, dy, ms) {
    global running, qpcFreq, ModPathBend, ModPathWobble
    dist := Sqrt(dx * dx + dy * dy)
    if dist < 1
        return
    px := -dy / dist
    py := dx / dist
    bend := dist * Random(-ModPathBend, ModPathBend) / 1000
    wob := dist * Random(ModPathWobble[1], ModPathWobble[2]) / 1000 * (Random(0, 1) ? 1 : -1)
    wobF := Random(10, 20) / 10
    ph := Random(0, 628) / 100
    tremor := Min(1.4, 0.4 + dist / 250)
    nx := 0, ny := 0
    t0 := QpcNow()
    sentX := 0, sentY := 0, n := 0
    Loop {
        if !running
            return
        t := Min(1, (QpcNow() - t0) * 1000 / qpcFreq / ms)
        ; speed that varies a little along the way (still always forward), then the usual smooth start and stop
        tw := Max(0, Min(1, t + 0.05 * Sin(6.283185307179586 * 1.7 * t + ph) * Sin(3.141592653589793 * t)))
        s := tw * tw * tw * (10 - 15 * tw + 6 * tw * tw)
        fade := Sin(3.141592653589793 * s)
        arc := 4 * s * (1 - s) * bend + Sin(6.283185307179586 * wobF * s) * wob * fade
        if Mod(n, 8) = 0 {
            nx := Random(-100, 100) / 100 * tremor
            ny := Random(-100, 100) / 100 * tremor
        }
        n++
        if t >= 1 {
            tx := Round(dx)
            ty := Round(dy)
        } else {
            tx := Round(dx * s + px * arc + nx * fade)
            ty := Round(dy * s + py * arc + ny * fade)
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

; Turns the view right by a known number of counts and reads by how many degrees it turned, then turns back.
; Mouse sensitivity is the only thing that matters here, so this is exact and needs no picture.
ModCalibrate() {
    global CountsPerDeg
    result := 0
    for counts in [150, 300] {
        c0 := BlocksCamera()
        if !IsObject(c0)
            return false
        sent := 0
        Loop 12 {
            tgt := Round(counts * A_Index / 12)
            MouseRel(tgt - sent, 0)
            sent := tgt
            Sleep 12
        }
        Sleep 260
        c1 := BlocksCamera()
        Loop 12 {
            tgt := Round(counts * (12 - A_Index) / 12)
            MouseRel(tgt - sent, 0)
            sent := tgt
            Sleep 12
        }
        Sleep 200
        if !IsObject(c1)
            return false
        d := Mod(c1["yaw"] - c0["yaw"], 360)
        if d > 180
            d -= 360
        else if d < -180
            d += 360
        if d < 0.5
            return false
        result := counts / d
    }
    CountsPerDeg := result
    return true
}

; ---------------------------------------------------------------- the loop

ModLoop() {
    global running, searchFails, nextBreakAt, stale, ModNextKey
    stale := 0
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
        if !IsObject(BlocksCamera()) || !BlocksUpdate() {
            SetState("WAITING FOR MOD")
            stale++
            if stale > 60 {
                Stop("no data from the BlockProbe mod (is it in the mods folder, and are you in a world?)")
                return
            }
            Sleep 200
            continue
        }
        stale := 0
        if PrecisionStep() {
            searchFails := 0
            continue
        }
        cb := ModBlock()
        if IsObject(cb) && IsWantedId(cb["id"]) && cb["inreach"] {
            searchFails := 0
            ModMine(cb)
            continue
        }
        row := ModFindRow(ModNextKey)
        if !IsObject(row) || BlockIsBad(row)
            row := ModTarget()
        if !IsObject(row) {
            ModNextKey := ""
            ReleaseMine()
            ModExplore()
            continue
        }
        ModNextKey := ModRowKey(row)
        searchFails := 0
        ModAim(row)
    }
    ModNextKey := ""
    ReleaseAll()
}

ModRowKey(row) {
    return row[2] "," row[3] "," row[4]
}

; The scan row for "x,y,z", or "" when that block is not (or no longer) a green one in the list.
ModFindRow(key) {
    if key = ""
        return ""
    for row in BlocksList {
        if row[1] = "G" && ModRowKey(row) = key
            return row
    }
    return ""
}

; The mineable block (green on the overlay) that needs the smallest turn from where the crosshair is now, so the view
; moves as little as possible. Blocks within reach come first; only when none is, the nearest one farther away.
; Now and then (25 %) the second-best is taken instead when it is almost as close to the crosshair.
ModTarget(exclude := "", pickRandom := true) {
    global RadPerDeg, ModReach
    cam := BlocksCamera()
    if !IsObject(cam)
        return ""
    yaw := cam["yaw"] * RadPerDeg
    pit := cam["pitch"] * RadPerDeg
    fx := -Sin(yaw) * Cos(pit), fy := -Sin(pit), fz := Cos(yaw) * Cos(pit)
    best := []
    for row in BlocksList {
        if row[1] != "G" || BlockIsBad(row) || ModRowKey(row) = exclude
            continue
        dx := row[7] - cam["x"], dy := row[8] - cam["y"], dz := row[9] - cam["z"]
        len := Sqrt(dx * dx + dy * dy + dz * dz)
        if len < 0.05
            continue
        ang := ACos(Max(-1, Min(1, (dx * fx + dy * fy + dz * fz) / len))) / RadPerDeg
        InsertNearest(best, [len <= ModReach ? ang : 1000 + len, row])
    }
    if best.Length = 0
        return ""
    pick := (pickRandom && best.Length >= 2 && best[2][1] < best[1][1] + 8 && Random(1, 100) <= 25) ? best[2] : best[1]
    return pick[2]
}

; One small loop of the mouse that ends exactly where it started, so the aim is not lost.
ModSwirl() {
    global running
    rad := Random(Round(ModSwirlRadius[1] * 10), Round(ModSwirlRadius[2] * 10)) / 10
    steps := Random(9, 15)
    dir := Random(0, 1) ? 1 : -1
    ph := Random(0, 628) / 100
    px := 0, py := 0
    Loop steps {
        if !running
            return
        ; position on the circle relative to where it started: back at (0, 0) after the last step
        a := ph + dir * 6.283185307179586 * A_Index / steps
        nx := Round(rad * (Cos(a) - Cos(ph)))
        ny := Round(rad * (Sin(a) - Sin(ph)) * Random(80, 110) / 100)
        MouseRel(nx - px, ny - py)
        px := nx, py := ny
        Sleep Random(3, 7)
    }
    if px != 0 || py != 0
        MouseRel(-px, -py)
}

; Turns the view until the crosshair is on the middle of the block's free face (angles from the mod, one smooth
; move and a small correction), then checks what the crosshair is really on.
ModAim(row) {
    global CountsPerDeg
    SetState("AIMING")
    Loop 5 {
        if !Ready()
            return
        ; a Precision Mining target showed up: stop this aim at once, the main loop goes to it
        BlocksUpdate()
        if IsObject(PrecisionPick())
            return
        cb := ModBlock()
        if IsObject(cb) && IsWantedId(cb["id"]) {
            ModArrived(row)
            return
        }
        cam := BlocksCamera()
        if !IsObject(cam)
            return
        pt := PrecisionPoint(row[2] + 0.5, row[3] + 0.5, row[4] + 0.5)
        a := IsObject(pt) ? ModAngles(cam, pt[1], pt[2], pt[3]) : ModAngles(cam, row[7], row[8], row[9])
        ; closer than a degree or so is on the face; the face is much bigger than that
        if Abs(a[1]) <= 0.8 && Abs(a[2]) <= 0.8 {
            ModArrived(row)
            return
        }
        ModTurnBy(a[1] + Random(-30, 30) / 100, a[2] + Random(-30, 30) / 100, Random(96, 100) / 100)
        Sleep Random(ModSettleMs[1], ModSettleMs[2])
    }
    ModArrived(row)
}

; The crosshair should be on a mineable block now. Out of reach: walk toward it. On something else (a block in the
; way): leave this one alone for a while.
ModArrived(row) {
    global badBlocks, ModNextKey
    cb := ModBlock()
    if IsObject(cb) && IsWantedId(cb["id"]) {
        if Random(1, 100) <= 35
            ModSwirl()
        if cb["inreach"] || Approach()
            return true
    }
    badBlocks[row[2] "," row[3] "," row[4]] := A_TickCount
    ModNextKey := ""
    return false
}

; Holds the mining click until the crosshair block changes: the block turns into bedrock, or something else is
; under the crosshair. The click stays held the whole time, also from one block to the next: it is only let go when there is nothing left to mine
; (explore), on a timeout, or when the macro stops.
ModMine(cb) {
    global mined, stuckCount, badBlocks, ModNextKey
    x := cb["x"], y := cb["y"], z := cb["z"]
    key := x "," y "," z
    ; plan the next block now, so the overlay can show where the view goes after this one
    nxt := ModTarget(key)
    ModNextKey := IsObject(nxt) ? ModRowKey(nxt) : ""
    SetState("MINING  " StrReplace(cb["id"], "_", " ") "  |  " mined)
    PressMine()
    t0 := A_TickCount
    lastNudge := t0
    nextSwirl := t0 + Random(ModSwirlEveryMs[1], ModSwirlEveryMs[2])
    nextPrecCheck := t0 + 120
    while Ready() {
        Sleep Random(10, 20)
        ; The Precision Mining target on the block being mined: looked at on every pass (about every 15 ms) and read
        ; straight from the particle file, so the view moves the moment the X appears and the block is not gone yet.
        ; Only while the block is still mineable: once it is bedrock (red) the particles mean nothing, the block is done.
        pp := PrecisionPoint(x + 0.5, y + 0.5, z + 0.5, 0.85)
        bq := IsObject(pp) ? ModBlock() : ""
        if IsObject(pp) && IsObject(bq) && bq["id"] != "bedrock" && !PrecisionHit() {
            cam := BlocksCamera()
            if IsObject(cam) {
                pa := ModAngles(cam, pp[1], pp[2], pp[3])
                if (Abs(pa[1]) > 0.5 || Abs(pa[2]) > 0.5) && Abs(pa[1]) < 25 && Abs(pa[2]) < 25 {
                    SetState("MINING  AIMING AT TARGET")
                    PrecisionReact(x "," y "," z)
                    ModTurnBy(pa[1] + Random(-25, 25) / 100, pa[2] + Random(-25, 25) / 100, Random(92, 100) / 100)
                }
            }
        }
        ; A target on another block: leave this one and go there (+30 % beats the progress on this block).
        if A_TickCount >= nextPrecCheck {
            nextPrecCheck := A_TickCount + 60
            BlocksUpdate()
            pr := PrecisionPick()
            if IsObject(pr) && ModRowKey(pr[1]) != key {
                Sleep Random(15, 45)
                return
            }
        }
        m := ModRead()
        if !IsObject(m)
            continue
        done := m["state"] != "block"
        if !done {
            b := ModBlock()
            done := !IsObject(b) || b["id"] = "bedrock" || b["x"] != x || b["y"] != y || b["z"] != z
            if !done && !b["inreach"] && A_TickCount - lastNudge > 1500 {
                NudgeForward()
                lastNudge := A_TickCount
            }
        }
        if done {
            ; the click stays held: the next block is turned to while the button is still down, nothing is released
            mined++
            stuckCount := 0
            SetState("MINING  " mined " blocks")
            Sleep Random(10, 45)
            return
        }
        if A_TickCount >= nextSwirl {
            ModSwirl()
            nextSwirl := A_TickCount + Random(ModSwirlEveryMs[1], ModSwirlEveryMs[2])
        }
        if A_TickCount - t0 > MineTimeoutMs {
            ReleaseMine()
            badBlocks[key] := A_TickCount
            stuckCount++
            WalkForward(Random(ForwardTapMs[1], ForwardTapMs[2]))
            return
        }
    }
    ReleaseMine()
}

; No mineable block with a free face in the scan. A covered one: face it and walk toward it. Nothing at all: look
; around, and after a few tries walk forward.
ModExplore() {
    global badBlocks
    cam := BlocksCamera()
    if IsObject(cam) {
        for row in BlocksList {
            if row[1] = "Y" && !BlockIsBad(row) {
                badBlocks[row[2] "," row[3] "," row[4]] := A_TickCount
                SetState("WALKING")
                a := ModAngles(cam, row[2] + 0.5, row[3] + 0.5, row[4] + 0.5)
                ModTurnBy(a[1], a[2] * 0.5)
                Sleep Random(60, 110)
                WalkForward(Random(ForwardTapMs[1], ForwardTapMs[2]))
                return
            }
        }
    }
    SearchTurn()
}
