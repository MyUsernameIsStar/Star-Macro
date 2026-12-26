; Precision Mining: the server shows a particle target on an ore block, and aiming at it gives +30 % Mining Speed.
; The BlockProbe mod writes the particles it receives (mc_particles.txt: type,color,x,y,z,count,ageMs per row).
; This file finds the target near a block and aims the view at it.
;   PrecisionType     "minecraft:crit": the particle that marks the target spot (Star confirmed it is the crit one). Seen
;                     while mining: smoke, dripping_water, dust, cloud, firework, crit, angry_villager, block, enchant,
;                     witch, large_smoke, portal and happy_villager. Crit also appears when something is hit, so a
;                     particle only counts when it sits on the block being aimed at.
;   PrecisionHitType  "minecraft:happy_villager": Star reports that it appears when the crosshair is on the target.
;   PrecisionMaxAgeMs how long a target particle counts as current. Uncalibrated.
PrecisionOn := true
PrecisionType := "minecraft:crit"
PrecisionHitType := "minecraft:happy_villager"
PrecisionMaxAgeMs := 1500
PrecisionHitAgeMs := 500
PrecisionFile := A_AppData "\WrenchMacros\mc_particles.txt"
PrecisionLogFile := A_AppData "\WrenchMacros\precision_log.txt"
PrecisionLogLines := 0
PrecisionLogLast := 0

NowEpochMs() {
    ft := Buffer(8, 0)
    DllCall("GetSystemTimeAsFileTime", "Ptr", ft)
    return NumGet(ft, 0, "Int64") // 10000 - 11644473600000
}

; Recent particle rows as [type, x, y, z, effectiveAgeMs], newest first. Empty when the file is missing, partial or
; older than 1.5 seconds (then the mod is not running or you are not in a world).
PrecisionRows() {
    global PrecisionFile
    try txt := FileRead(PrecisionFile)
    catch
        return []
    nl := InStr(txt, "`n")
    if !nl || SubStr(txt, 1, 4) != "v=1;"
        return []
    head := SubStr(txt, 1, nl - 1)
    if !RegExMatch(head, "t=(\d+)", &mt)
        return []
    fileAge := NowEpochMs() - Integer(mt[1])
    if fileAge < -2000 || fileAge > 1500
        return []
    out := []
    for line in StrSplit(SubStr(txt, nl + 1), "`n", "`r") {
        f := StrSplit(line, ",")
        if f.Length != 7 || !IsNumber(f[3]) || !IsNumber(f[4]) || !IsNumber(f[5]) || !IsInteger(f[7])
            continue
        out.InsertAt(1, [f[1], Number(f[3]), Number(f[4]), Number(f[5]), Integer(f[7]) + Max(0, fileAge)])
    }
    return out
}

; The newest target particle within maxCheb blocks (largest coordinate difference) of (cx, cy, cz), as [x, y, z], or "".
PrecisionPoint(cx, cy, cz, maxCheb := 0.8) {
    global PrecisionOn, PrecisionType, PrecisionMaxAgeMs
    if !PrecisionOn
        return ""
    best := ""
    for r in PrecisionRows() {
        if r[1] != PrecisionType || r[5] > PrecisionMaxAgeMs
            continue
        if Max(Abs(r[2] - cx), Abs(r[3] - cy), Abs(r[4] - cz)) > maxCheb
            continue
        if !IsObject(best) || r[5] < best[5]
            best := r
    }
    return IsObject(best) ? [best[2], best[3], best[4]] : ""
}

; True when the "crosshair is on the target" particle was seen a moment ago.
PrecisionHit() {
    global PrecisionHitType, PrecisionHitAgeMs
    for r in PrecisionRows() {
        if r[1] = PrecisionHitType && r[5] <= PrecisionHitAgeMs
            return true
    }
    return false
}

; The view is on a mineable block (cb from ModBlock). When a target particle sits on it, turn a little so the crosshair
; is on that spot: a few short fine moves, stopping as soon as the hit particle shows or the angle is under half a degree.
PrecisionRefine(cb) {
    global PrecisionOn, running
    if !PrecisionOn
        return false
    cx := cb["x"] + 0.5, cy := cb["y"] + 0.5, cz := cb["z"] + 0.5
    moved := false
    PrecisionLog(cb)
    Loop 4 {
        if !running
            return moved
        pt := PrecisionPoint(cx, cy, cz)
        if !IsObject(pt) || PrecisionHit()
            return moved
        cam := BlocksCamera()
        if !IsObject(cam)
            return moved
        a := ModAngles(cam, pt[1], pt[2], pt[3])
        if Abs(a[1]) <= 0.5 && Abs(a[2]) <= 0.5
            return moved
        SetState("AIMING AT TARGET")
        ModTurnBy(a[1] + Random(-15, 15) / 100, a[2] + Random(-15, 15) / 100, Random(94, 100) / 100)
        moved := true
        Sleep Random(ModSettleMs[1], ModSettleMs[2])
    }
    return moved
}

; Diagnostics for tuning: at most two lines a second, 400 lines in all, into precision_log.txt. Says what the macro saw
; of the particle file when it was about to aim: the block, how many rows, how many target-type rows, and how far (in
; blocks, largest coordinate difference from the block center) and how old the closest target-type row was.
PrecisionLog(cb) {
    global PrecisionLogFile, PrecisionLogLines, PrecisionLogLast, PrecisionType, PrecisionMaxAgeMs
    if PrecisionLogLines >= 400 || A_TickCount - PrecisionLogLast < 500
        return
    PrecisionLogLast := A_TickCount
    PrecisionLogLines++
    cx := cb["x"] + 0.5, cy := cb["y"] + 0.5, cz := cb["z"] + 0.5
    rows := PrecisionRows()
    n := 0, bestD := "", bestAge := "", bestType := "", bestD2 := ""
    for r in rows {
        d := Max(Abs(r[2] - cx), Abs(r[3] - cy), Abs(r[4] - cz))
        if r[1] = PrecisionType {
            n++
            if bestD = "" || d < bestD
                bestD := d, bestAge := r[5]
        }
        if bestType = "" || d < bestD2 {
            bestD2 := d
            bestType := r[1]
        }
    }
    line := FormatTime(, "HH:mm:ss") " block=" cb["id"] " " cb["x"] "," cb["y"] "," cb["z"]
        . " rows=" rows.Length " targetRows=" n
        . " closestTarget=" (bestD = "" ? "none" : Round(bestD, 2) " age=" bestAge)
        . " closestAny=" (bestType = "" ? "none" : bestType " " Round(bestD2, 2))
        . " hit=" (PrecisionHit() ? 1 : 0) "`n"
    try FileAppend(line, PrecisionLogFile, "UTF-8-RAW")
}
