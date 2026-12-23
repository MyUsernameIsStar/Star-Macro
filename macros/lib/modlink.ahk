; Reads the one-line state file that the BlockProbe mod writes (see mod\). All of this is optional: when the mod is
; not installed or Minecraft is closed, ModRead()/ModBlock() return "" and the macro uses the screen as before.
ModLinkPath := A_AppData "\WrenchMacros\mc_state.txt"
ModFreshSec := 3

; The whole line as a Map of text values, or "" when there is no file, a partial read, or data older than ModFreshSec.
ModRead() {
    try txt := FileRead(ModLinkPath)
    catch
        return ""
    if SubStr(txt, 1, 4) != "v=1;"
        return ""
    m := Map()
    for part in StrSplit(Trim(txt, " `t`r`n"), ";") {
        p := InStr(part, "=")
        if p
            m[SubStr(part, 1, p - 1)] := SubStr(part, p + 1)
    }
    if !m.Has("t") || !IsInteger(m["t"])
        return ""
    nowMs := DateDiff(A_NowUTC, "19700101000000", "Seconds") * 1000
    if Abs(nowMs - m["t"]) > ModFreshSec * 1000
        return ""
    return m
}

; The block under the crosshair, even beyond reach: Map("id", "light_blue_wool", "dist", 7.3, "reach", 4.5,
; "inreach", false, plus "x", "y", "z"), or "" when there is no fresh data or the crosshair is not on a block.
ModBlock() {
    m := ModRead()
    if !IsObject(m) || !m.Has("state") || m["state"] != "block"
        return ""
    if !m.Has("id") || !m.Has("dist") || !m.Has("reach") || !IsNumber(m["dist"]) || !IsNumber(m["reach"])
        return ""
    id := m["id"]
    if SubStr(id, 1, 10) = "minecraft:"
        id := SubStr(id, 11)
    if !m.Has("x") || !m.Has("y") || !m.Has("z") || !IsInteger(m["x"]) || !IsInteger(m["y"]) || !IsInteger(m["z"])
        return ""
    return Map("id", id, "x", Integer(m["x"]), "y", Integer(m["y"]), "z", Integer(m["z"])
        , "dist", Number(m["dist"]), "reach", Number(m["reach"]), "inreach", Number(m["dist"]) <= Number(m["reach"]))
}
