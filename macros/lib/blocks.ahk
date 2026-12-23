; (The overlay itself is drawn by the mod in the game now; the BoCreate/BoDraw window code further down is no longer used.)
; Uses the block scan that the BlockProbe mod writes (mc_blocks.txt) plus the camera from mc_state.txt:
;   - BlocksWriteWanted() tells the mod which block names are mineable (mc_wanted.txt)
;   - BoToggle() tints the visible faces of the blocks like an ESP box: translucent green with a soft glow = mineable,
;     translucent red = bedrock, thin solid blue edges around both
;   - ModFindTarget() / ModTurnToNearest() let the macro aim at, or turn toward, the nearest mineable block
; The overlay also draws a green line from the crosshair to the block the macro goes to next (see modmine.ahk).
; Needs modlink.ahk, and the macro's gW, gH, scanL/T/R/B, InExcluded(), InsertNearest(), HumanMove(),
; CountsPerPixel and badBlocks. Without the mod every function here returns "nothing" and the macro uses the screen.
BlocksFile := A_AppData "\WrenchMacros\mc_blocks.txt"
WantedFile := A_AppData "\WrenchMacros\mc_wanted.txt"
BlocksList := []        ; rows [kind, x, y, z, dist, faceMask] and for "G" also [.., ax, ay, az]; nearest first
BlocksFresh := false
BlocksReadTick := 0
BlockBadMs := 20000     ; how long a block that turned out not to be reachable is left alone
RadPerDeg := 0.017453292519943295

boOn := true
OverlayFile := A_AppData "\WrenchMacros\mc_overlay.txt"
OvLast := ""
OvWantedSent := false
boGui := 0
boDc := 0
boMem := 0
boBmp := 0
boOld := 0
boKeyBrush := 0
boBrushes := Map()
boPens := Map()
boLineGui := 0
boLineDc := 0
boLineMem := 0
boLineBmp := 0
boLineOld := 0
boLinePen := 0
boRingPen := 0
boEdgePen := 0
; Cube faces: [bit in the face mask, axis (1 x, 2 y, 3 z), 0 for the low side or 1 for the high side]
BoFaceDefs := [[0, 1, 0], [1, 1, 1], [2, 2, 0], [3, 2, 1], [4, 3, 0], [5, 3, 1]]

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
            if f.Length < 6
                continue
            row := [f[1], Integer(f[2]), Integer(f[3]), Integer(f[4]), Number(f[5]), Integer(f[6])]
            if f[1] = "G" {
                if f.Length < 9
                    continue
                row.Push(Number(f[7]), Number(f[8]), Number(f[9]))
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
        p := BlocksProject(cam, row[7], row[8], row[9])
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
    dx := near[7] - cam["x"], dy := near[8] - cam["y"], dz := near[9] - cam["z"]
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
    BlocksWriteWanted(BlockOn)
    ModOverlaySync()
    Note "block overlay " (boOn ? "ON" : "OFF") (IsObject(ModRead()) ? "" : " (BlockProbe mod not found yet)")
}

; The overlay is drawn by the BlockProbe mod inside the game. This tells it whether to draw (on=) and where the line
; goes (next=x,y,z, empty for no line) through mc_overlay.txt. Written only when the text changes. While the macro is
; not running the line points at the block it would pick next.
ModOverlaySync() {
    global boOn, running, ModNextKey, OverlayFile, OvLast, OvWantedSent
    if !OvWantedSent {
        OvWantedSent := true
        try BlocksWriteWanted(BlockOn)
    }
    key := ""
    if boOn {
        if running {
            key := ModNextKey
        } else {
            try {
                row := ModTarget("", false)
                if IsObject(row)
                    key := ModRowKey(row)
            }
        }
    }
    txt := "on=" (boOn ? 1 : 0) "`n" "next=" key "`n"
    if txt = OvLast
        return
    OvLast := txt
    try {
        f := FileOpen(OverlayFile, "w", "UTF-8-RAW")
        f.Write(txt)
        f.Close()
    }
}

BoCreate() {
    global boGui, boDc, boMem, boBmp, boOld, boKeyBrush, boBrushes, boPens, gW, gH
    global boLineGui, boLineDc, boLineMem, boLineBmp, boLineOld, boLinePen, boRingPen, boEdgePen
    BoDestroy()
    boGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x8000020")
    boGui.BackColor := "010101"
    boGui.Show("NoActivate x0 y0 w" gW " h" gH)
    ; color key 010101 is see-through, everything else is drawn with this much opacity (0 to 255)
    WinSetTransColor("010101 110", boGui.Hwnd)
    boDc := DllCall("GetDC", "Ptr", boGui.Hwnd, "Ptr")
    boMem := DllCall("CreateCompatibleDC", "Ptr", boDc, "Ptr")
    boBmp := DllCall("CreateCompatibleBitmap", "Ptr", boDc, "Int", gW, "Int", gH, "Ptr")
    boOld := DllCall("SelectObject", "Ptr", boMem, "Ptr", boBmp, "Ptr")
    boKeyBrush := DllCall("CreateSolidBrush", "UInt", 0x010101, "Ptr")
    ; COLORREF is 0x00BBGGRR: green and red
    boBrushes := Map("G", DllCall("CreateSolidBrush", "UInt", 0x60E000, "Ptr")
        , "R", DllCall("CreateSolidBrush", "UInt", 0x3030FF, "Ptr"))
    ; the pen is wider than the edge, so the fill spills a few pixels past the block: a soft glow
    boPens := Map("G", DllCall("CreatePen", "Int", 0, "Int", 6, "UInt", 0x60E000, "Ptr")
        , "R", DllCall("CreatePen", "Int", 0, "Int", 6, "UInt", 0x3030FF, "Ptr"))
    ; a second window for the line to the next block: same see-through color key but no fading, so it stays solid
    boLineGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x8000020")
    boLineGui.BackColor := "010101"
    boLineGui.Show("NoActivate x0 y0 w" gW " h" gH)
    WinSetTransColor("010101", boLineGui.Hwnd)
    boLineDc := DllCall("GetDC", "Ptr", boLineGui.Hwnd, "Ptr")
    boLineMem := DllCall("CreateCompatibleDC", "Ptr", boLineDc, "Ptr")
    boLineBmp := DllCall("CreateCompatibleBitmap", "Ptr", boLineDc, "Int", gW, "Int", gH, "Ptr")
    boLineOld := DllCall("SelectObject", "Ptr", boLineMem, "Ptr", boLineBmp, "Ptr")
    boLinePen := DllCall("CreatePen", "Int", 0, "Int", 3, "UInt", 0x00FF00, "Ptr")
    boRingPen := DllCall("CreatePen", "Int", 0, "Int", 2, "UInt", 0x00FF00, "Ptr")
    boEdgePen := DllCall("CreatePen", "Int", 0, "Int", 2, "UInt", 0xFF5A28, "Ptr")   ; blue edges, 0x00BBGGRR
}

BoDestroy() {
    global boGui, boDc, boMem, boBmp, boOld, boKeyBrush, boBrushes, boPens
    global boLineGui, boLineDc, boLineMem, boLineBmp, boLineOld, boLinePen, boRingPen, boEdgePen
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
    for k, b in boPens
        DllCall("DeleteObject", "Ptr", b)
    if boLineMem {
        DllCall("SelectObject", "Ptr", boLineMem, "Ptr", boLineOld)
        DllCall("DeleteObject", "Ptr", boLineBmp)
        DllCall("DeleteDC", "Ptr", boLineMem)
    }
    if boLineGui && boLineDc
        DllCall("ReleaseDC", "Ptr", boLineGui.Hwnd, "Ptr", boLineDc)
    if boLinePen
        DllCall("DeleteObject", "Ptr", boLinePen)
    if boRingPen
        DllCall("DeleteObject", "Ptr", boRingPen)
    if boEdgePen
        DllCall("DeleteObject", "Ptr", boEdgePen)
    if boLineGui
        boLineGui.Destroy()
    boLineGui := 0, boLineDc := 0, boLineMem := 0, boLineBmp := 0, boLineOld := 0, boLinePen := 0, boRingPen := 0, boEdgePen := 0
    if boGui
        boGui.Destroy()
    boGui := 0, boDc := 0, boMem := 0, boBmp := 0, boOld := 0, boKeyBrush := 0, boBrushes := Map(), boPens := Map()
}

BoDraw() {
    global boOn, boGui, boDc, boMem, boLineMem, boKeyBrush, BlocksList, gW, gH, WinMatch
    if !boOn || !boGui
        return
    rc := Buffer(16, 0)
    NumPut("Int", 0, "Int", 0, "Int", gW, "Int", gH, rc)
    DllCall("FillRect", "Ptr", boMem, "Ptr", rc, "Ptr", boKeyBrush)
    DllCall("FillRect", "Ptr", boLineMem, "Ptr", rc, "Ptr", boKeyBrush)
    cam := BlocksCamera()
    if WinActive(WinMatch) && IsObject(cam) && BlocksUpdate() {
        ; the list is nearest first: draw it backwards so near blocks end up on top
        i := BlocksList.Length
        while i >= 1 {
            row := BlocksList[i]
            i--
            if row[1] = "G" || row[1] = "R"
                BoBlock(cam, row)
        }
    }
    DllCall("BitBlt", "Ptr", boDc, "Int", 0, "Int", 0, "Int", gW, "Int", gH, "Ptr", boMem, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
    BoDrawLine(cam)
}

; (BoDraw has already cleared this window and drawn the blue block edges into it.)
; A solid green line from the crosshair to the block the macro goes to next, with a ring on the block. While the macro
; is not running it shows the block it would pick (the one nearest to the crosshair). A block behind you gets a line
; that points in its direction instead.
BoDrawLine(cam) {
    global boLineDc, boLineMem, boLinePen, boRingPen, boKeyBrush, gW, gH, WinMatch, running, ModNextKey
    if !boLineMem
        return
    if WinActive(WinMatch) && IsObject(cam) && BlocksFresh {
        row := ModFindRow(ModNextKey)
        if !IsObject(row) && !running
            row := ModTarget("", false)
        if IsObject(row) {
            cx := gW // 2, cy := gH // 2
            p := BlocksProject(cam, row[7], row[8], row[9])
            behind := !IsObject(p)
            if behind {
                a := ModAngles(cam, row[7], row[8], row[9])
                n := Sqrt(a[1] * a[1] + a[2] * a[2])
                n := n < 0.01 ? 1 : n
                ex := cx + a[1] / n * gH * 0.4, ey := cy + a[2] / n * gH * 0.4
            } else {
                ex := p[1], ey := p[2]
            }
            DllCall("SelectObject", "Ptr", boLineMem, "Ptr", boLinePen)
            DllCall("MoveToEx", "Ptr", boLineMem, "Int", cx, "Int", cy, "Ptr", 0)
            DllCall("LineTo", "Ptr", boLineMem, "Int", Round(ex), "Int", Round(ey))
            if !behind {
                DllCall("SelectObject", "Ptr", boLineMem, "Ptr", boRingPen)
                DllCall("SelectObject", "Ptr", boLineMem, "Ptr", DllCall("GetStockObject", "Int", 5, "Ptr"))
                DllCall("Ellipse", "Ptr", boLineMem, "Int", Round(ex) - 9, "Int", Round(ey) - 9, "Int", Round(ex) + 9, "Int", Round(ey) + 9)
            }
        }
    }
    DllCall("BitBlt", "Ptr", boLineDc, "Int", 0, "Int", 0, "Int", gW, "Int", gH, "Ptr", boLineMem, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
}

; Fills the faces of one block that are free (no block in front of them) and turned toward the camera.
BoBlock(cam, row) {
    global boMem, boLineMem, boEdgePen, boBrushes, boPens, BoFaceDefs
    x := row[2], y := row[3], z := row[4], mask := row[6]
    DllCall("SelectObject", "Ptr", boMem, "Ptr", boBrushes[row[1]])
    DllCall("SelectObject", "Ptr", boMem, "Ptr", boPens[row[1]])
    ; edges go into the solid window: thin blue lines, no fill
    DllCall("SelectObject", "Ptr", boLineMem, "Ptr", boEdgePen)
    DllCall("SelectObject", "Ptr", boLineMem, "Ptr", DllCall("GetStockObject", "Int", 5, "Ptr"))
    pts := Buffer(32, 0)
    for f in BoFaceDefs {
        if !(mask & (1 << f[1]))
            continue
        axis := f[2], hi := f[3]
        plane := (axis = 1 ? x : (axis = 2 ? y : z)) + hi
        camv := axis = 1 ? cam["x"] : (axis = 2 ? cam["y"] : cam["z"])
        if (hi ? camv <= plane : camv >= plane)
            continue
        ok := true
        n := 0
        for uv in [[0, 0], [1, 0], [1, 1], [0, 1]] {
            u := uv[1], v := uv[2]
            cx := axis = 1 ? plane : x + u
            cy := axis = 2 ? plane : y + (axis = 1 ? u : v)
            cz := axis = 3 ? plane : z + v
            p := BlocksProject(cam, cx, cy, cz)
            if !IsObject(p) {
                ok := false
                break
            }
            NumPut("Int", Round(p[1]), "Int", Round(p[2]), pts, n * 8)
            n++
        }
        if ok {
            DllCall("Polygon", "Ptr", boMem, "Ptr", pts, "Int", 4)
            DllCall("Polygon", "Ptr", boLineMem, "Ptr", pts, "Int", 4)
        }
    }
}
SetTimer ModOverlaySync, 120
