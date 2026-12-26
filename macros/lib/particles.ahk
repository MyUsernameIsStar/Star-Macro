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
PrecisionSkip := Map()
PrecisionTryKey := ""
PrecisionTries := 0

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
        if f.Length != 11 || !IsNumber(f[3]) || !IsNumber(f[4]) || !IsNumber(f[5]) || !IsInteger(f[7])
            continue
        ; [type, x, y, z, ageMs, blockStatus]: M mineable now, B bedrock, X other block, A none, - not a target type
        out.InsertAt(1, [f[1], Number(f[3]), Number(f[4]), Number(f[5]), Integer(f[7]) + Max(0, fileAge), f[11]])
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
        if r[1] != PrecisionType || r[5] > PrecisionMaxAgeMs || r[6] != "M"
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

; Diagnostics for tuning: at most two lines a second, 400 lines in all, into precision_log.txt.
PrecisionLog(text) {
    global PrecisionLogFile, PrecisionLogLines, PrecisionLogLast
    if PrecisionLogLines >= 400 || A_TickCount - PrecisionLogLast < 500
        return
    PrecisionLogLast := A_TickCount
    PrecisionLogLines++
    try FileAppend(FormatTime(, "HH:mm:ss") " " text "`n", PrecisionLogFile, "UTF-8-RAW")
}

; The newest target particle that sits on a mineable block (green on the overlay) within reach: [row, [x, y, z]], or "".
; The game puts the target on one particular ore block, so the macro goes to that block, not the other way round.
; A block that could not be put under the crosshair a few times in a row is skipped for a few seconds.
PrecisionPick() {
    global PrecisionOn, PrecisionType, PrecisionMaxAgeMs, ModReach, PrecisionSkip
    if !PrecisionOn
        return ""
    cam := BlocksCamera()
    if !IsObject(cam)
        return ""
    best := ""
    for r in PrecisionRows() {
        if r[1] != PrecisionType || r[5] > PrecisionMaxAgeMs || r[6] != "M"
            continue
        if Sqrt((r[2] - cam["x"]) ** 2 + (r[3] - cam["y"]) ** 2 + (r[4] - cam["z"]) ** 2) > ModReach
            continue
        for row in BlocksList {
            if row[1] != "G" || BlockIsBad(row)
                continue
            key := ModRowKey(row)
            if PrecisionSkip.Has(key) && A_TickCount < PrecisionSkip[key]
                continue
            ; The particle floats a little in front of the block it belongs to (the log shows it 0.1 to 0.3 outside), so
            ; the block is the one whose cube is nearest to the particle. The aim spot is the particle itself, not the
            ; spot on the block behind it: the game counts the crosshair as "on the target" near the particle, and the
            ; video shows the view stopping a hand's width beside the X when it aimed at the block surface instead.
            bx := row[2], by := row[3], bz := row[4]
            ex := Max(bx - r[2], 0, r[2] - (bx + 1))
            ey := Max(by - r[3], 0, r[3] - (by + 1))
            ez := Max(bz - r[4], 0, r[4] - (bz + 1))
            d := Sqrt(ex * ex + ey * ey + ez * ez)
            if d > 0.35
                continue
            if !IsObject(best) || r[5] < best[3] || (r[5] = best[3] && d < best[4])
                best := [row, [r[2], r[3], r[4]], r[5], d]
        }
    }
    return IsObject(best) ? [best[1], best[2], best[3]] : ""
}

; One step toward mining the block that holds the target particle. Returns true when it did something (turned, or
; mined), false when there is no target particle on a mineable block, so the normal block choice goes on.
PrecisionStep() {
    global running, ModNextKey, PrecisionSkip, PrecisionTryKey, PrecisionTries
    pr := PrecisionPick()
    if !IsObject(pr)
        return false
    row := pr[1], pt := pr[2]
    key := ModRowKey(row)
    if key != PrecisionTryKey {
        PrecisionTryKey := key
        PrecisionTries := 0
    }
    ModNextKey := key
    cam := BlocksCamera()
    if !IsObject(cam)
        return false
    a := ModAngles(cam, pt[1], pt[2], pt[3])
    cb := ModBlock()
    onBlock := IsObject(cb) && IsWantedId(cb["id"]) && cb["inreach"] && cb["x"] = row[2] && cb["y"] = row[3] && cb["z"] = row[4]
    aimed := (Abs(a[1]) <= 0.5 && Abs(a[2]) <= 0.5) || PrecisionHit()
    PrecisionLog("pick " key " particleAgeMs=" pr[3] " point=" Round(pt[1], 2) "," Round(pt[2], 2) "," Round(pt[3], 2) " turn=" Round(a[1], 2) "," Round(a[2], 2)
        . " onBlock=" (onBlock ? 1 : 0) " hit=" (PrecisionHit() ? 1 : 0) " tries=" PrecisionTries)
    ; The hit particle means the game itself says the crosshair is on the target, so then mine what the crosshair is on.
    hitOnWanted := PrecisionHit() && IsObject(cb) && IsWantedId(cb["id"]) && cb["inreach"]
    if (onBlock && aimed) || hitOnWanted {
        PrecisionTries := 0
        ModMine(cb)
        return true
    }
    PrecisionTries++
    if PrecisionTries > 8 {
        PrecisionSkip[key] := A_TickCount + 4000
        PrecisionTries := 0
        return false
    }
    SetState("AIMING AT TARGET")
    ModTurnBy(a[1] + Random(-10, 10) / 100, a[2] + Random(-10, 10) / 100, Random(98, 100) / 100)
    Sleep Random(ModSettleMs[1], ModSettleMs[2])
    return true
}
