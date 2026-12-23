#Requires AutoHotkey v2.0
#SingleInstance Force

; Wrench Macros launcher: one card per script in the "macros" folder next to this file.
; A card reads its text from comment lines at the top of the macro (first 25 lines):
;   ; @name: Shown as the card title        (default: file name)
;   ; @category: Roblox macro               (default: Macro)
;   ; @desc: One to three short lines       (default: empty)
;   ; @version: v1.0                        (default: empty)
;   ; @color: 5B1FBF                        (banner color, RRGGBB; default below)
;   ; @icon: x2                             (text in the banner; default: first letter of the name)
;   ; @order: 1                             (sort position; default 100)
; A picture named like the script (my-macro.png / .jpg / .jpeg, same folder) replaces the banner.
; Run as a script, it starts macros with the AutoHotkey that runs it. Compiled with build.bat, one
; exe carries the launcher, all macros, their pictures and the AutoHotkey interpreter inside it.
#Include *i EmbeddedMacros.ahk
;@Ahk2Exe-SetName Wrench Macros
;@Ahk2Exe-SetMainIcon ui\wrench.ico
;@Ahk2Exe-SetDescription Wrench Macros launcher

; ---- Updates -------------------------------------------------------------------------------
; Raise AppVersion every time you publish a new exe. Friends' "Update launcher" button compares it
; with the version.txt next to the new exe. UpdateBaseUrl is YOUR download folder and is not set yet:
; with GitHub releases it looks like "https://github.com/OWNER/REPO/releases/latest/download".
; The folder must hold WrenchMacros.exe and version.txt (build.bat makes version.txt).
AppVersion    := "1.0.3"
UpdateBaseUrl := "https://github.com/MyUsernameIsStar/Star-Macro/releases/latest/download"
; ---------------------------------------------------------------------------------------------

; ---- Look ----------------------------------------------------------------------------------
Accent        := "BF00FF"       ; button color
BgColor       := "0B0B10"
CardColor     := "17171F"
SubColor      := "8A8A99"
DefaultBanner := "5B1FBF"
CardW         := 270
CardH         := 272
CardGap       := 18
WinPad        := 24
MaxCols       := 3
; ---------------------------------------------------------------------------------------------

AhkExe := A_AhkPath
MacroDir := A_ScriptDir "\macros"
UiDir := A_ScriptDir "\ui"
updateBtn := ""
artMode := false
pages := Map()
updW := 0
updH := 0
if A_IsCompiled {
    ; The exe unpacks its macros and an AutoHotkey interpreter to a temp folder on every start.
    EmbedDir := A_Temp "\WrenchMacros"
    try {
        ExtractEmbedded(EmbedDir)
    } catch as err {
        MsgBox "Could not unpack the macros to " EmbedDir ":`n`n" err.Message, "Wrench Macros", 0x10
        ExitApp
    }
    AhkExe := EmbedDir "\AutoHotkey64.exe"
    MacroDir := EmbedDir "\macros"
    UiDir := EmbedDir "\ui"
}
macros := []
mainGui := ""

ParseMacros()
if macros.Length = 0 {
    DirCreate MacroDir
    MsgBox "No macros found. Put your .ahk macro scripts into:`n`n" MacroDir, "Wrench Macros", 0x30
    ExitApp
}
; With the pictures from tools\make_ui.py present, the window is the drawn one; otherwise the plain native one.
if FileExist(UiDir "\layout.ini")
    BuildArtWindow()
else
    BuildWindow()
OnExit(Cleanup)
SetTimer Refresh, 500
SetTimer CheckUpdateQuietly, -800

ParseMacros() {
    global macros, MacroDir, DefaultBanner
    Loop Files MacroDir "\*.ahk" {
        base := RegExReplace(A_LoopFileName, "i)\.ahk$")
        m := Map("path", A_LoopFileFullPath, "file", A_LoopFileName, "name", base, "category", "Macro",
                 "desc", "", "version", "", "color", DefaultBanner, "icon", "", "order", "100",
                 "pid", 0, "running", false)
        for ext in ["png", "jpg", "jpeg"] {
            if FileExist(MacroDir "\" base "." ext) {
                m["image"] := MacroDir "\" base "." ext
                break
            }
        }
        text := FileRead(A_LoopFileFullPath, "UTF-8")
        n := 0
        Loop Parse text, "`n", "`r" {
            if ++n > 25
                break
            if RegExMatch(A_LoopField, "i)^;\s*@(\w+)\s*:\s*(.+?)\s*$", &hit) {
                key := StrLower(hit[1])
                if key = "name" || key = "category" || key = "desc" || key = "version" || key = "color" || key = "icon" || key = "order"
                    m[key] := hit[2]
            }
        }
        if !RegExMatch(m["color"], "i)^[0-9a-f]{6}$")
            m["color"] := DefaultBanner
        if !IsInteger(m["order"])
            m["order"] := "100"
        InsertSorted(m)
    }
}

InsertSorted(m) {
    global macros
    at := macros.Length + 1
    for i, other in macros {
        o1 := Integer(m["order"])
        o2 := Integer(other["order"])
        if o1 < o2 || (o1 = o2 && StrCompare(m["name"], other["name"]) < 0) {
            at := i
            break
        }
    }
    macros.InsertAt(at, m)
}

BuildWindow() {
    global mainGui, macros, BgColor, SubColor, CardW, CardH, CardGap, WinPad, MaxCols, updateBtn, AppVersion
    mainGui := Gui("-MaximizeBox", "Wrench Macros")
    mainGui.BackColor := BgColor
    mainGui.OnEvent("Close", (*) => ExitApp())

    cols := Min(macros.Length, MaxCols)
    rows := Ceil(macros.Length / cols)
    winW := WinPad * 2 + cols * CardW + (cols - 1) * CardGap
    headH := 96
    winH := headH + rows * CardH + (rows - 1) * CardGap + WinPad

    mainGui.SetFont("s9 bold c" SubColor, "Segoe UI")
    mainGui.AddText("x" WinPad " y18 w300 BackgroundTrans", "YOUR LIBRARY")
    mainGui.SetFont("s24 bold cFFFFFF", "Segoe UI")
    mainGui.AddText("x" WinPad " y34 w300 h46 BackgroundTrans", "Macros")
    mainGui.SetFont("s9 norm c" SubColor, "Segoe UI")
    mainGui.SetFont("s9 norm c" SubColor, "Segoe UI")
    mainGui.AddText("x" (winW - WinPad - 330) " y58 w330 Right BackgroundTrans", "v" AppVersion "   |   " macros.Length " macros")
    mainGui.SetFont("s9 bold cFFFFFF", "Segoe UI")
    updateBtn := mainGui.AddText("x" (winW - WinPad - 150) " y18 w150 h30 Center +0x200 Background2C2C3A", "Update launcher")
    updateBtn.OnEvent("Click", (*) => DoUpdate())

    for i, m in macros {
        col := Mod(i - 1, cols)
        row := (i - 1) // cols
        MakeCard(m, WinPad + col * (CardW + CardGap), headH + row * (CardH + CardGap))
    }

    mainGui.Show("w" winW " h" winH)
    ; Dark title bar and purple border; Windows 11 only, harmless where unsupported.
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", mainGui.Hwnd, "int", 20, "int*", 1, "int", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", mainGui.Hwnd, "int", 35, "int*", 0x100B0B, "int", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", mainGui.Hwnd, "int", 36, "int*", 0xFFFFFF, "int", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", mainGui.Hwnd, "int", 34, "int*", 0xFF00BF, "int", 4)
}

BuildArtWindow() {
    global mainGui, macros, updateBtn, artMode, updW, updH, UiDir, pages
    lay := UiDir "\layout.ini"
    winW := Integer(IniRead(lay, "window", "w"))
    winH := Integer(IniRead(lay, "window", "h"))
    games := Integer(IniRead(lay, "window", "games", "0"))
    artMode := true

    mainGui := Gui("-MaximizeBox", "Wrench Macros")
    mainGui.BackColor := "0A0A0F"
    mainGui.MarginX := 0
    mainGui.MarginY := 0
    mainGui.OnEvent("Close", (*) => ExitApp())

    byFile := Map()
    for m in macros
        byFile[m["file"]] := m

    ; The home page shows one card per game. Each game has its own page with its macros.
    pages["home"] := [mainGui.AddPicture("x0 y0 w" winW " h" winH, UiDir "\" IniRead(lay, "home", "bg"))]
    Loop games {
        sec := "game" A_Index
        name := IniRead(lay, sec, "name")
        count := Integer(IniRead(lay, sec, "count", "0"))
        AddNavPic(pages["home"], lay, sec, "card", IniRead(lay, sec, "card_img"), name)
        pages[name] := [mainGui.AddPicture("x0 y0 w" winW " h" winH, UiDir "\" IniRead(lay, sec, "bg"))]
        AddNavPic(pages[name], lay, sec, "back", "back.png", "home")
        Loop count {
            msec := sec "_m" A_Index
            file := IniRead(lay, msec, "file", "")
            if !byFile.Has(file)
                continue
            m := byFile[file]
            if !m.Has("pics")
                m["pics"] := []
            AddStatePic(m, pages[name], lay, msec, "btn", "btn_off", "btn_on", true)
            AddStatePic(m, pages[name], lay, msec, "pill", "pill_off", "pill_on", false)
        }
    }

    parts := StrSplit(IniRead(lay, "update", "rect"), ",")
    updW := Integer(parts[3])
    updH := Integer(parts[4])
    updateBtn := mainGui.AddPicture("x" parts[1] " y" parts[2] " w" updW " h" updH, UiDir "\upd_idle.png")
    updateBtn.OnEvent("Click", (*) => DoUpdate())

    ShowPage("home")
    mainGui.Show("w" winW " h" winH)
    StyleTitleBar(mainGui, 0x0F0A0A)
}

; Shows one page and hides the others.
ShowPage(name) {
    global pages
    for pageName, ctrls in pages {
        for c in ctrls
            c.Visible := (pageName = name)
    }
}

; A picture that opens another page when clicked (a game card, or the Back button).
AddNavPic(arr, lay, sec, key, imgFile, target) {
    global mainGui, UiDir
    rect := IniRead(lay, sec, key, "")
    if rect = ""
        return
    p := StrSplit(rect, ",")
    ctl := mainGui.AddPicture("x" p[1] " y" p[2] " w" p[3] " h" p[4], UiDir "\" imgFile)
    ctl.OnEvent("Click", (*) => ShowPage(target))
    arr.Push(ctl)
}

; One picture of a macro (its button or its badge) that swaps between two images when the macro starts or stops.
AddStatePic(m, arr, lay, sec, key, offKey, onKey, clickable) {
    global mainGui, UiDir
    rect := IniRead(lay, sec, key, "")
    if rect = ""
        return
    p := StrSplit(rect, ",")
    offFile := UiDir "\" IniRead(lay, sec, offKey)
    onFile := UiDir "\" IniRead(lay, sec, onKey)
    ctl := mainGui.AddPicture("x" p[1] " y" p[2] " w" p[3] " h" p[4], offFile)
    if clickable
        ctl.OnEvent("Click", (*) => Toggle(m))
    arr.Push(ctl)
    m["pics"].Push(Map("ctl", ctl, "off", offFile, "on", onFile, "w", Integer(p[3]), "h", Integer(p[4])))
}

; Dark title bar with a purple border; Windows 11 only, harmless where unsupported.
StyleTitleBar(g, captionBgr) {
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "int", 20, "int*", 1, "int", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "int", 35, "int*", captionBgr, "int", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "int", 36, "int*", 0xFFFFFF, "int", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "int", 34, "int*", 0xFF00BF, "int", 4)
}

SetUpdateAvailable(ver) {
    global updateBtn, artMode, UiDir, updW, updH, Accent
    if artMode {
        updateBtn.Value := UiDir "\upd_new.png"
        updateBtn.Move(, , updW, updH)
    } else {
        updateBtn.Text := "Update to v" ver
        updateBtn.Opt("Background" Accent)
        updateBtn.Redraw()
    }
}

MakeCard(m, x, y) {
    global mainGui, CardW, CardH, CardColor, SubColor, Accent
    g := mainGui
    inner := CardW - 24
    g.AddText("x" x " y" y " w" CardW " h" CardH " Background" CardColor)

    if m.Has("image") {
        g.AddPicture("x" (x + 12) " y" (y + 12) " w" inner " h96", m["image"])
    } else {
        glyph := m["icon"] != "" ? m["icon"] : StrUpper(SubStr(m["name"], 1, 1))
        g.SetFont("s34 bold cFFFFFF", "Segoe UI")
        g.AddText("x" (x + 12) " y" (y + 12) " w" inner " h96 Center +0x200 Background" m["color"], glyph)
    }

    g.SetFont("s13 bold cFFFFFF", "Segoe UI")
    g.AddText("x" (x + 12) " y" (y + 120) " w" inner " h24 Background" CardColor, m["name"])

    g.SetFont("s9 norm c" SubColor, "Segoe UI")
    g.AddText("x" (x + 12) " y" (y + 146) " w" (inner - 80) " h18 Background" CardColor, m["category"])
    m["badge"] := g.AddText("x" (x + 12 + inner - 80) " y" (y + 146) " w80 h18 Right Background" CardColor, "READY")

    g.AddText("x" (x + 12) " y" (y + 172) " w" inner " h52 Background" CardColor, m["desc"])
    g.AddText("x" (x + 12) " y" (y + 228) " w110 h32 +0x200 Background" CardColor, m["version"])

    g.SetFont("s10 bold cFFFFFF", "Segoe UI")
    m["btn"] := g.AddText("x" (x + CardW - 12 - 104) " y" (y + 228) " w104 h32 Center +0x200 Background" Accent, "Open")
    m["btn"].OnEvent("Click", (*) => Toggle(m))
}

Toggle(m) {
    if m["running"]
        StopMacro(m)
    else
        StartMacro(m)
    Refresh()
}

; All macros share the same overlay corner and the same F-keys, so only one runs at a time.
StartMacro(m) {
    global macros, MacroDir, AhkExe
    for other in macros {
        if other["running"]
            StopMacro(other)
    }
    pid := 0
    try {
        Run('"' AhkExe '" "' m["path"] '"', MacroDir, , &pid)
    } catch as err {
        MsgBox "Could not start " m["file"] ":`n`n" err.Message, "Wrench Macros", 0x10
        return
    }
    m["pid"] := pid
}

; Asks the macro to close itself first, so its own cleanup runs (held mouse buttons, overlay windows).
; Only if it is still alive after one second is the process ended.
StopMacro(m) {
    pid := m["pid"]
    if pid && ProcessExist(pid) {
        prev := A_DetectHiddenWindows
        DetectHiddenWindows true
        try PostMessage 0x10, 0, 0, , "ahk_pid " pid " ahk_class AutoHotkey"
        DetectHiddenWindows prev
        if ProcessWaitClose(pid, 1)
            ProcessClose(pid)
    }
    m["pid"] := 0
    SetCardState(m, false)
}

Refresh() {
    global macros
    for m in macros {
        alive := m["pid"] != 0 && ProcessExist(m["pid"]) != 0
        if !alive
            m["pid"] := 0
        if alive != m["running"]
            SetCardState(m, alive)
    }
}

SetCardState(m, alive) {
    global Accent, SubColor
    m["running"] := alive
    if m.Has("pics") {
        for p in m["pics"] {
            p["ctl"].Value := alive ? p["on"] : p["off"]
            p["ctl"].Move(, , p["w"], p["h"])
        }
        return
    }
    m["btn"].Text := alive ? "Close" : "Open"
    m["btn"].Opt("Background" (alive ? "2C2C3A" : Accent))
    m["btn"].Redraw()
    m["badge"].Text := alive ? "LOADED" : "READY"
    m["badge"].SetFont(alive ? "c33FF66" : "c" SubColor)
}

Cleanup(reason, code) {
    global macros
    for m in macros {
        if m["pid"]
            StopMacro(m)
    }
}

; ---- Updating ------------------------------------------------------------------------------

; Reads version.txt: line 1 is the version, line 2 the SHA-256 of WrenchMacros.exe. Throws on any problem.
FetchLatest(&ver, &hash) {
    global UpdateBaseUrl
    tmp := A_Temp "\wrench-version.txt"
    try FileDelete tmp
    Download UpdateBaseUrl "/version.txt", tmp
    lines := StrSplit(Trim(FileRead(tmp), " `t`r`n"), "`n", "`r ")
    try FileDelete tmp
    if lines.Length < 2
        throw Error("version.txt must have the version on line 1 and the SHA-256 on line 2.")
    ver := Trim(lines[1])
    hash := StrLower(Trim(lines[2]))
    if !RegExMatch(ver, "^\d+(\.\d+){0,3}$") || !RegExMatch(hash, "^[0-9a-f]{64}$")
        throw Error("version.txt is not in the expected format.")
}

CheckUpdateQuietly() {
    global updateBtn, UpdateBaseUrl, AppVersion, Accent
    if UpdateBaseUrl = "" || !A_IsCompiled
        return
    try {
        FetchLatest(&ver, &hash)
        if VerCompare(ver, AppVersion) > 0 {
            SetUpdateAvailable(ver)
        }
    }
}

DoUpdate() {
    global UpdateBaseUrl, AppVersion
    if UpdateBaseUrl = "" {
        MsgBox "No update address is set in this build.`n`nThe launcher owner has to fill in UpdateBaseUrl in WrenchLauncher.ahk and rebuild.", "Wrench Macros", 0x30
        return
    }
    if !A_IsCompiled {
        MsgBox "Updating only works in the compiled WrenchMacros.exe, not in the plain script.", "Wrench Macros", 0x30
        return
    }
    try {
        FetchLatest(&ver, &hash)
    } catch as err {
        MsgBox "Could not check for updates:`n`n" err.Message, "Wrench Macros", 0x10
        return
    }
    if VerCompare(ver, AppVersion) <= 0 {
        MsgBox "You already have the newest version (v" AppVersion ").", "Wrench Macros", 0x40
        return
    }
    ask := "Version " ver " is available (you have " AppVersion ").`n`nInstall it now? Running macros will be closed and the launcher restarts."
    if MsgBox(ask, "Wrench Macros", 0x24) != "Yes"
        return

    newExe := A_Temp "\WrenchMacros.update.exe"
    try {
        try FileDelete newExe
        Download UpdateBaseUrl "/WrenchMacros.exe", newExe
        if FileSha256(newExe) != hash
            throw Error("The downloaded file does not match the published checksum, so it was not installed.")
    } catch as err {
        try FileDelete newExe
        MsgBox "Update failed:`n`n" err.Message, "Wrench Macros", 0x10
        return
    }

    ; A running exe cannot overwrite itself: a small batch file waits until this process is gone,
    ; swaps the file, starts the new exe and deletes itself. It gives up after about 40 seconds.
    bat := A_Temp "\wrench-update.bat"
    try FileDelete bat
    f := FileOpen(bat, "w", "UTF-8-RAW")
    nl := "`r`n"
    f.Write("@echo off" nl
        . "chcp 65001 >nul" nl
        . "set n=0" nl
        . ":retry" nl
        . "ping -n 2 127.0.0.1 >nul" nl
        . 'move /y "' newExe '" "' A_ScriptFullPath '" >nul 2>&1' nl
        . "if errorlevel 1 (" nl
        . "  set /a n+=1" nl
        . "  if %n% lss 40 goto retry" nl
        . ")" nl
        . 'start "" "' A_ScriptFullPath '"' nl
        . '(goto) 2>nul & del "%~f0"' nl)
    f.Close()
    Run '"' bat '"', , "Hide"
    ExitApp
}

; SHA-256 through Windows' own certutil, returned as lowercase hex.
FileSha256(path) {
    exec := ComObject("WScript.Shell").Exec(A_ComSpec ' /c certutil -hashfile "' path '" SHA256')
    out := exec.StdOut.ReadAll()
    lines := StrSplit(out, "`n", "`r")
    if lines.Length < 2
        throw Error("certutil did not return a checksum.")
    return StrLower(StrReplace(Trim(lines[2]), " "))
}
