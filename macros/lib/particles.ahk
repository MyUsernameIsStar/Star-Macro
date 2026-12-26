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
PrecisionReactKey := ""
PrecisionFaceKey := ""
PrecisionPauseUntil := 0   ; while A_TickCount is below this, the perk is ignored and the blocks are mined the normal way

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
    global PrecisionOn, PrecisionType, PrecisionMaxAgeMs, PrecisionPauseUntil
    if !PrecisionOn || A_TickCount < PrecisionPauseUntil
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

; One coordinate of the aim spot. Along the block's face (coordinate inside the block's range) it is kept at least
; 0.12 away from the block's edges, so a target at the very edge does not pull the crosshair onto the neighbor block.
; The coordinate that points out of the face (the particle floats outside the cube) is left as it is.
PrecisionInset(b, p) {
    if p < b || p > b + 1
        return p
    return Min(b + 0.88, Max(b + 0.12, p))
}

; The newest target particle that sits on a mineable block (green on the overlay) within reach: [row, [x, y, z]], or "".
; The game puts the target on one particular ore block, so the macro goes to that block, not the other way round.
; A block that could not be put under the crosshair a few times in a row is skipped for a few seconds.
PrecisionPick() {
    global PrecisionOn, PrecisionType, PrecisionMaxAgeMs, ModReach, PrecisionSkip, PrecisionPauseUntil
    if !PrecisionOn || A_TickCount < PrecisionPauseUntil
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
                best := [row, [PrecisionInset(bx, r[2]), PrecisionInset(by, r[3]), PrecisionInset(bz, r[4])], r[5], d]
        }
    }
    return IsObject(best) ? [best[1], best[2], best[3]] : ""
}

; A new target gets a short human reaction time before the view moves (once per target, not on every step).
PrecisionReact(key) {
    global PrecisionReactKey
    if key = PrecisionReactKey
        return
    PrecisionReactKey := key
    Sleep Random(70, 170)
}

; One step toward mining the block that holds the target particle. Returns true when it did something (turned, walked,
; or mined), false when there is no target particle on a mineable block, so the normal block choice goes on.
; The target spot can sit so near an edge that the crosshair lands on the neighbor block, and it can be a bit past
; the reach: so when the view is on the spot, whatever mineable block the crosshair is on gets mined (and the target's
; own block is left alone for 3 seconds, so the mining is not cut short for it), and when that block is too far, the
; macro walks toward it.
PrecisionStep() {
    global running, ModNextKey, PrecisionSkip, PrecisionTryKey, PrecisionTries, PrecisionFaceKey, PrecisionPauseUntil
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
    PrecisionReact(key)
    cam := BlocksCamera()
    if !IsObject(cam)
        return false
    a := ModAngles(cam, pt[1], pt[2], pt[3])
    cb := ModBlock()
    wantedUnder := IsObject(cb) && IsWantedId(cb["id"])
    aimed := (Abs(a[1]) <= 0.5 && Abs(a[2]) <= 0.5) || PrecisionHit()
    ; The view is on the particle but the crosshair hits a different (red or other) block: the particle floats in front
    ; of an edge, so the ray passes it and lands next to the block. From then on the block's own free-face point from
    ; the mod is the aim spot (it is on the block by definition), and the crosshair being on a mineable block counts.
    if key != PrecisionFaceKey && aimed && !wantedUnder && !PrecisionHit() && row.Length >= 9
        PrecisionFaceKey := key
    if key = PrecisionFaceKey && row.Length >= 9 {
        a := ModAngles(cam, row[7], row[8], row[9])
        aimed := wantedUnder
    }
    PrecisionLog("pick " key " particleAgeMs=" pr[3] " point=" Round(pt[1], 2) "," Round(pt[2], 2) "," Round(pt[3], 2) " turn=" Round(a[1], 2) "," Round(a[2], 2)
        . " under=" (wantedUnder ? cb["x"] "," cb["y"] "," cb["z"] : "no") " inreach=" (wantedUnder && cb["inreach"] ? 1 : 0) " hit=" (PrecisionHit() ? 1 : 0) " face=" (key = PrecisionFaceKey ? 1 : 0) " tries=" PrecisionTries)
    if aimed && wantedUnder {
        PrecisionTries := 0
        if !cb["inreach"] {
            SetState("APPROACHING TARGET")
            Approach()
            return true
        }
        if (cb["x"] "," cb["y"] "," cb["z"]) != key
            PrecisionSkip[key] := A_TickCount + 3000
        ModMine(cb)
        return true
    }
    PrecisionTries++
    if PrecisionTries > 6 {
        ; the perk does not work out here: mine normally for a while, all targets ignored, not just this block
        PrecisionSkip[key] := A_TickCount + 4000
        PrecisionPauseUntil := A_TickCount + Random(2500, 4000)
        PrecisionTries := 0
        PrecisionLog("giving up on the target " key ", mining normally for a few seconds")
        return false
    }
    SetState("AIMING AT TARGET")
    ModTurnBy(a[1] + Random(-25, 25) / 100, a[2] + Random(-25, 25) / 100, Random(92, 100) / 100)
    Sleep Random(ModSettleMs[1], ModSettleMs[2])
    return true
}
