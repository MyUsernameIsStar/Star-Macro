; Uses the block scan that the BlockProbe mod writes (mc_blocks.txt) plus the camera from mc_state.txt:
;   - BlocksWriteWanted() tells the mod which block names are mineable (mc_wanted.txt)
;   - BoToggle() draws a see-through overlay: green = mineable and a face points at you, amber = mineable but
;     covered, red = other blocks with a free face toward you
;   - ModFindTarget() / ModTurnToNearest() let the macro aim at, or turn toward, the nearest mineable block
; Needs modlink.ahk, and the macro's gW, gH, scanL/T/R/B, InExcluded(), InsertNearest(), HumanMove(),
; CountsPerPixel and badBlocks. Without the mod every function here returns "nothing" and the macro uses the screen.
BlocksFile := A_AppData "\WrenchMacros\mc_blocks.txt"
WantedFile := A_AppData "\WrenchMacros\mc_wanted.txt"
BlocksList := []        ; rows [kind, x, y, z, dist] and for "G" also [.., ax, ay, az]; nearest first
BlocksFresh := false
BlocksReadTick := 0
BlockBadMs := 20000     ; how long a block that turned out not to be reachable is left alone
RadPerDeg := 0.017453292519943295

boOn := false
boGui := 0
boDc := 0
boMem := 0
boBmp := 0
boOld := 0
boKeyBrush := 0
boBrushes := Map()

BlocksWriteWanted(onMap) {
    txt := ""
    for id, on in onMap {
        if on
            txt .= id "`n"
    }
    try {
        f := FileOpen(WantedFile, "w", "UTF-8-RAW")
        f.Write(txt)
        f.Close()
    }
}

; Re-reads mc_blocks.txt at most every 150 ms. True when the list is fresh (written in the last few seconds).
BlocksUpdate() {
    global BlocksList, BlocksFresh, BlocksReadTick
    if A_TickCount - BlocksReadTick < 150
        return BlocksFresh
    BlocksReadTick := A_TickCount
    BlocksFresh := false
    try txt := FileRead(BlocksFile)
    catch
        return false
    lines := StrSplit(txt, "`n", "`r")
    if lines.Length < 1 || SubStr(lines[1], 1, 4) != "v=1;"
        return false
    try {
        t := 0
        for part in StrSplit(lines[1], ";") {
            if SubStr(part, 1, 2) = "t="
                t := Number(SubStr(part, 3))
        }
        nowMs := DateDiff(A_NowUTC, "19700101000000", "Seconds") * 1000
        if !t || Abs(nowMs - t) > ModFreshSec * 1000
            return false
        list := []
        Loop lines.Length - 1 {
            ln := lines[A_Index + 1]
            if ln = ""
                continue
            f := StrSplit(ln, ",")
            if f.Length < 5
                continue
            row := [f[1], Integer(f[2]), Integer(f[3]), Integer(f[4]), Number(f[5])]
            if f[1] = "G" {
                if f.Length < 8
                    continue
                row.Push(Number(f[6]), Number(f[7]), Number(f[8]))
            }
            list.Push(row)
        }
    } catch
        return false
    BlocksList := list
    BlocksFresh := true
    return true
}

; The camera from mc_state.txt as Map(x, y, z, yaw, pitch, fov), or "" when there is no fresh data.
BlocksCamera() {
    m := ModRead()
    if !IsObject(m)
        return ""
    for k in ["ex", "ey", "ez", "yaw", "pitch", "fov"] {
        if !m.Has(k) || !IsNumber(m[k])
            return ""
    }
    return Map("x", Number(m["ex"]), "y", Number(m["ey"]), "z", Number(m["ez"])
        , "yaw", Number(m["yaw"]), "pitch", Number(m["pitch"]), "fov", Number(m["fov"]))
}

; Minecraft: yaw 0 looks toward +z, turning right raises yaw, pitch is positive when looking down, and fov is the
; vertical field of view. Returns [screenX, screenY, depth] or "" when the point is behind the camera.
BlocksProject(c, wx, wy, wz) {
    global gW, gH, RadPerDeg
    yaw := c["yaw"] * RadPerDeg
    pit := c["pitch"] * RadPerDeg
    sy := Sin(yaw), cy := Cos(yaw), sp := Sin(pit), cp := Cos(pit)
    fx := -sy * cp, fy := -sp, fz := cy * cp
    rx := -cy, rz := -sy
    ux := -rz * fy, uy := rz * fx - rx * fz, uz := rx * fy
    dx := wx - c["x"], dy := wy - c["y"], dz := wz - c["z"]
    zc := dx * fx + dy * fy + dz * fz
    if zc < 0.05
        return ""
    xc := dx * rx + dz * rz
    yc := dx * ux + dy * uy + dz * uz
    t := Tan(c["fov"] * RadPerDeg / 2)
    return [gW / 2 * (1 + xc / (zc * t * gW / gH)), gH / 2 * (1 - yc / (zc * t)), zc]
}

Atan2Rad(y, x) {
    if x > 0
        return ATan(y / x)
    if x < 0
        return ATan(y / x) + (y >= 0 ? 3.141592653589793 : -3.141592653589793)
    return y > 0 ? 1.5707963267948966 : (y < 0 ? -1.5707963267948966 : 0)
}

BlockIsBad(row) {
    global badBlocks, BlockBadMs
    key := row[2] "," row[3] "," row[4]
    return badBlocks.Has(key) && A_TickCount - badBlocks[key] < BlockBadMs
}

; The mineable block (green) that is nearest to you and is on screen, as [screenX, screenY, "x,y,z"], or [].
; Aims at the middle of the free face. Picks at random among the two nearest, like the color search does.
ModFindTarget() {
    global scanL, scanT, scanR, scanB, gW, gH
    cam := BlocksCamera()
    if !IsObject(cam) || !BlocksUpdate()
        return []
    best := []
    for row in BlocksList {
        if row[1] != "G" || BlockIsBad(row)
            continue
        p := BlocksProject(cam, row[6], row[7], row[8])
        if !IsObject(p)
            continue
        if p[1] < scanL || p[1] > scanR || p[2] < scanT || p[2] > scanB || InExcluded(p[1], p[2], 0)
            continue
        off := Sqrt((p[1] - gW // 2) ** 2 + (p[2] - gH // 2) ** 2)
        InsertNearest(best, [row[5] + off / 400, Round(p[1]), Round(p[2]), row[2] "," row[3] "," row[4]])
    }
    if best.Length = 0
        return []
    pick := best[Random(1, Min(2, best.Length))]
    return [pick[2], pick[3], pick[4]]
}

; Turns the view toward the nearest mineable block when none is on screen. True when it turned.
ModTurnToNearest() {
    global gW, gH, CountsPerPixel, RadPerDeg
    cam := BlocksCamera()
    if !IsObject(cam) || !BlocksUpdate()
        return false
    near := ""
    for row in BlocksList {
        if row[1] = "G" && !BlockIsBad(row) {
            near := row
            break
        }
    }
    if !IsObject(near)
        return false
    dx := near[6] - cam["x"], dy := near[7] - cam["y"], dz := near[8] - cam["z"]
    len := Sqrt(dx * dx + dy * dy + dz * dz)
    if len < 0.1
        return false
    yawT := Atan2Rad(-dx, dz) / RadPerDeg
    pitT := ASin(Max(-1, Min(1, -dy / len))) / RadPerDeg
    dyaw := Mod(yawT - cam["yaw"], 360)
    if dyaw > 180
        dyaw -= 360
    else if dyaw < -180
        dyaw += 360
    dpit := pitT - cam["pitch"]
    if Abs(dyaw) < 4 && Abs(dpit) < 4
        return false
    ; counts per degree at the screen center: pixels per degree there times counts per pixel
    pxPerDeg := (gH / 2) / Tan(cam["fov"] * RadPerDeg / 2) * RadPerDeg
    gain := Random(92, 100) / 100
    mx := Round(Max(-120, Min(120, dyaw)) * pxPerDeg * CountsPerPixel * gain)
    my := Round(Max(-60, Min(60, dpit)) * pxPerDeg * CountsPerPixel * gain)
    SetState("TURNING")
    HumanMove(mx, my)
    Sleep Random(80, 130)
    return true
}

; ---------------------------------------------------------------- overlay

BoToggle() {
    global boOn
    boOn := !boOn
    if boOn {
        BlocksWriteWanted(BlockOn)
        BoCreate()
        SetTimer BoDraw, 40
    } else {
        SetTimer BoDraw, 0
        BoDestroy()
    }
    Note "block overlay " (boOn ? "ON" : "OFF") (IsObject(ModRead()) ? "" : " (BlockProbe mod not found yet)")
}

BoCreate() {
    global boGui, boDc, boMem, boBmp, boOld, boKeyBrush, boBrushes, gW, gH
    BoDestroy()
    boGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x8000020")
    boGui.BackColor := "010101"
    boGui.Show("NoActivate x0 y0 w" gW " h" gH)
    WinSetTransColor("010101", boGui.Hwnd)
    boDc := DllCall("GetDC", "Ptr", boGui.Hwnd, "Ptr")
    boMem := DllCall("CreateCompatibleDC", "Ptr", boDc, "Ptr")
    boBmp := DllCall("CreateCompatibleBitmap", "Ptr", boDc, "Int", gW, "Int", gH, "Ptr")
    boOld := DllCall("SelectObject", "Ptr", boMem, "Ptr", boBmp, "Ptr")
    boKeyBrush := DllCall("CreateSolidBrush", "UInt", 0x010101, "Ptr")
    ; COLORREF is 0x00BBGGRR
    boBrushes := Map("G", DllCall("CreateSolidBrush", "UInt", 0x60E000, "Ptr")
        , "Y", DllCall("CreateSolidBrush", "UInt", 0x00B0FF, "Ptr")
        , "R", DllCall("CreateSolidBrush", "UInt", 0x4040FF, "Ptr"))
}

BoDestroy() {
    global boGui, boDc, boMem, boBmp, boOld, boKeyBrush, boBrushes
    if boMem {
        DllCall("SelectObject", "Ptr", boMem, "Ptr", boOld)
        DllCall("DeleteObject", "Ptr", boBmp)
        DllCall("DeleteDC", "Ptr", boMem)
    }
    if boGui && boDc
        DllCall("ReleaseDC", "Ptr", boGui.Hwnd, "Ptr", boDc)
    if boKeyBrush
        DllCall("DeleteObject", "Ptr", boKeyBrush)
    for k, b in boBrushes
        DllCall("DeleteObject", "Ptr", b)
    if boGui
        boGui.Destroy()
    boGui := 0, boDc := 0, boMem := 0, boBmp := 0, boOld := 0, boKeyBrush := 0, boBrushes := Map()
}

BoDraw() {
    global boOn, boGui, boDc, boMem, boKeyBrush, boBrushes, BlocksList, gW, gH, WinMatch
    if !boOn || !boGui
        return
    rc := Buffer(16, 0)
    NumPut("Int", 0, "Int", 0, "Int", gW, "Int", gH, rc)
    DllCall("FillRect", "Ptr", boMem, "Ptr", rc, "Ptr", boKeyBrush)
    cam := BlocksCamera()
    if WinActive(WinMatch) && IsObject(cam) && BlocksUpdate() {
        ; far to near would be nicer, but the list is nearest first: draw it backwards so near boxes end up on top
        i := BlocksList.Length
        while i >= 1 {
            row := BlocksList[i]
            i--
            x := row[2], y := row[3], z := row[4]
            if !BoRect(cam, x, y, z, &l, &t, &r, &b)
                continue
            if r < 0 || l > gW || b < 0 || t > gH || r - l > gW
                continue
            NumPut("Int", Round(l), "Int", Round(t), "Int", Round(r), "Int", Round(b), rc)
            DllCall("FrameRect", "Ptr", boMem, "Ptr", rc, "Ptr", boBrushes[row[1]])
            if row[1] = "G" {
                NumPut("Int", Round(l) + 1, "Int", Round(t) + 1, "Int", Round(r) - 1, "Int", Round(b) - 1, rc)
                DllCall("FrameRect", "Ptr", boMem, "Ptr", rc, "Ptr", boBrushes["G"])
            }
        }
    }
    DllCall("BitBlt", "Ptr", boDc, "Int", 0, "Int", 0, "Int", gW, "Int", gH, "Ptr", boMem, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
}

; Screen rectangle around the 8 corners of block (x, y, z). False when a corner is behind the camera.
BoRect(cam, x, y, z, &l, &t, &r, &b) {
    global gW, gH
    l := gW, t := gH, r := 0, b := 0
    for cx in [x, x + 1] {
        for cy in [y, y + 1] {
            for cz in [z, z + 1] {
                p := BlocksProject(cam, cx, cy, cz)
                if !IsObject(p)
                    return false
                l := Min(l, p[1]), r := Max(r, p[1]), t := Min(t, p[2]), b := Max(b, p[2])
            }
        }
    }
    return true
}
