; Shared by the Wrench macros: the status overlay and the hotkey settings.
; Not a macro itself (it lives in the "lib" folder, which the launcher does not list).
;
; A macro includes this file and calls Overlay_Init once with its title, the window that must be active for its keys
; to work, and its actions:
;   Overlay_Init("Hypixel Mining", "ahk_exe javaw.exe", [
;       Map("id", "start", "label", "Start", "default", "F9", "fn", Start, "show", true), ...])
; "show" decides if the action gets a row in the overlay. The keys can be changed by the user (Ctrl+Alt+K, or the
; tray icon) and are saved in %AppData%\WrenchMacros\hotkeys.ini, one section per macro title.
; The macro then calls SetStatus(true/false), SetState("text") and Note("text").

ov_title := ""
ov_win := ""
ov_actions := []
ov_ini := ""
ov_capturing := false
ov_card := ""
ov_pill := ""
ov_stateCtl := ""
ov_settingsGui := ""
ov_on := false
ov_stateText := ""

Overlay_Init(title, winMatch, actions) {
    global ov_title, ov_win, ov_actions, ov_ini
    ov_title := title
    ov_win := winMatch
    ov_actions := actions
    DirCreate A_AppData "\WrenchMacros"
    ov_ini := A_AppData "\WrenchMacros\hotkeys.ini"
    for a in actions {
        a["key"] := IniRead(ov_ini, title, a["id"], a["default"])
        a["cb"] := Overlay_MakeCb(a["fn"])
        a["bound"] := ""
        if !Overlay_Bind(a) && a["key"] != a["default"] {
            a["key"] := a["default"]
            Overlay_Bind(a)
        }
    }
    try A_TrayMenu.Add("Change hotkeys...", (*) => Overlay_Settings())
    Hotkey "^!k", (*) => Overlay_Settings()
    OnMessage 0x201, Overlay_Drag
    Overlay_Build()
    SetTimer Overlay_KeepOnTop, 300
}

Overlay_MakeCb(fn) {
    return (*) => fn()
}

; The keys only react while the game window is active, so a key like R or 4 still works everywhere else.
Overlay_GameActive(*) => !ov_capturing && (WinActive(ov_win) || (IsObject(ov_card) && WinActive("ahk_id " ov_card.Hwnd)))

Overlay_Bind(a) {
    if a["key"] = ""
        return false
    try {
        HotIf Overlay_GameActive
        Hotkey a["key"], a["cb"], "On"
        HotIf
        a["bound"] := a["key"]
        return true
    } catch {
        try HotIf
        a["bound"] := ""
        return false
    }
}

Overlay_Unbind(a) {
    if a["bound"] = ""
        return
    try {
        HotIf Overlay_GameActive
        Hotkey a["bound"], "Off"
        HotIf
    } catch {
        try HotIf
    }
    a["bound"] := ""
}

; The current key of an action, as text, for messages: Overlay_KeyOf("stop") gives "F10" or whatever the user chose.
Overlay_KeyOf(id) {
    for a in ov_actions {
        if a["id"] = id
            return Overlay_KeyLabel(a["key"])
    }
    return ""
}

Overlay_KeyLabel(key) {
    out := ""
    mods := Map("^", "Ctrl+", "!", "Alt+", "+", "Shift+", "#", "Win+")
    while StrLen(key) > 1 && mods.Has(SubStr(key, 1, 1)) {
        out .= mods[SubStr(key, 1, 1)]
        key := SubStr(key, 2)
    }
    return out (StrLen(key) = 1 ? StrUpper(key) : key)
}

; ---- The overlay: a small card in the top-right corner -----------------------------------------
; Drag it by any empty spot. Click a key box, then press the key you want for that action (Esc cancels).

Overlay_Build() {
    global ov_card, ov_pill, ov_stateCtl, ov_capturing
    if IsObject(ov_card)
        try ov_card.Destroy()
    ov_capturing := false
    cw := 264
    ov_card := Gui("+AlwaysOnTop -Caption +ToolWindow", "Wrench Macros overlay")
    ov_card.BackColor := "12121A"
    ov_card.MarginX := 16
    ov_card.MarginY := 14
    inner := cw - 32
    ov_card.SetFont("s8 bold c9D7BFF", "Segoe UI")
    ov_card.AddText("w" inner " Background12121A", "W R E N C H    M A C R O S")
    ov_card.SetFont("s14 bold cFFFFFF", "Segoe UI")
    ov_card.AddText("xm y+4 w" (inner - 84) " h30 +0x200 Background12121A", ov_title)
    ov_card.SetFont("s9 bold cFF6B7A", "Segoe UI")
    ov_pill := ov_card.AddText("x+8 yp+3 w76 h24 Center +0x200 Background3F1D24", "OFF")
    ov_card.SetFont("s9 norm cA9A3C9", "Segoe UI")
    ov_stateCtl := ov_card.AddText("xm y+6 w" inner " h18 Background12121A", ov_stateText = "" ? "Idle" : ov_stateText)
    for a in ov_actions {
        if !a["show"]
            continue
        ov_card.AddText("xm y+8 w" inner " h1 Background26223A")
        ov_card.SetFont("s10 norm cE8E8F0", "Segoe UI")
        ov_card.AddText("xm y+8 w" (inner - 96) " h34 +0x200 Background12121A", a["label"])
        ov_card.SetFont("s10 bold c4ADE80", "Segoe UI")
        a["ctl"] := ov_card.AddText("x+8 yp w88 h34 Center +0x200 Background1E2A24", Overlay_KeyLabel(a["key"]))
        a["ctl"].OnEvent("Click", Overlay_CaptureCb(a))
    }
    ov_card.AddText("xm y+10 w" inner " h1 Background26223A")
    ov_card.SetFont("s8 norm c6E6890", "Segoe UI")
    more := ov_card.AddText("xm y+8 w" inner " h16 Background12121A", "Click a key box to change it.   More keys...")
    more.OnEvent("Click", (*) => Overlay_Settings())

    ov_card.Show("NoActivate Hide AutoSize")
    ov_card.GetPos(, , &width, &height)
    ov_card.Show("NoActivate x" (A_ScreenWidth - width - 17) " y16")
    WinSetRegion("0-0 W" width " H" height " R22-22", "ahk_id " ov_card.Hwnd)
    Overlay_ApplyStatus()
}

Overlay_CaptureCb(a) {
    return (*) => Overlay_Capture(a)
}

; Waits for one key (with Ctrl/Alt/Shift/Win if held) and gives it to the action. The keys of the macro are off
; while waiting, so pressing the old key does not start anything.
Overlay_Capture(a) {
    global ov_capturing
    if ov_capturing
        return
    ov_capturing := true
    a["ctl"].Text := "press a key"
    a["ctl"].SetFont("cFFD166")
    ih := InputHook("T10")
    ih.KeyOpt("{All}", "E")
    ih.KeyOpt("{LCtrl}{RCtrl}{LAlt}{RAlt}{LShift}{RShift}{LWin}{RWin}", "-E")
    ih.Start()
    ih.Wait()
    key := ""
    if ih.EndReason = "EndKey" && ih.EndKey != "Escape" {
        mods := ih.EndMods
        key := (InStr(mods, "^") ? "^" : "") (InStr(mods, "!") ? "!" : "") (InStr(mods, "+") ? "+" : "") (InStr(mods, "#") ? "#" : "") ih.EndKey
    }
    ov_capturing := false
    if key != "" {
        for other in ov_actions {
            if other != a && StrLower(other["key"]) = StrLower(key) {
                Note(Overlay_KeyLabel(key) " is already used for " other["label"])
                key := ""
                break
            }
        }
    }
    if key != "" {
        old := a["key"]
        Overlay_Unbind(a)
        a["key"] := key
        if !Overlay_Bind(a) {
            a["key"] := old
            Overlay_Bind(a)
            Note("that key can not be used")
        } else
            IniWrite key, ov_ini, ov_title, a["id"]
    }
    a["ctl"].Text := Overlay_KeyLabel(a["key"])
    a["ctl"].SetFont("c4ADE80")
    try WinActivate ov_win
}

Overlay_Drag(wParam, lParam, msg, hwnd) {
    if IsObject(ov_card) && hwnd = ov_card.Hwnd
        PostMessage 0xA1, 2, , , "ahk_id " hwnd
}

Overlay_ApplyStatus() {
    ov_pill.Text := ov_on ? "ON" : "OFF"
    ov_pill.Opt("Background" (ov_on ? "163D2A" : "3F1D24"))
    ov_pill.SetFont(ov_on ? "c4ADE80" : "cFF6B7A")
    ov_pill.Redraw()
}

SetStatus(on) {
    global ov_on
    ov_on := on
    if IsObject(ov_pill)
        Overlay_ApplyStatus()
}

SetState(text) {
    global ov_stateText
    if text = ov_stateText
        return
    ov_stateText := text
    if IsObject(ov_stateCtl)
        ov_stateCtl.Text := text = "" ? "Idle" : text
}

Note(text) {
    ToolTip text
    SetTimer () => ToolTip(), -3000
}

; Windows can push a window that is "always on top" below a newly opened game window.
Overlay_KeepOnTop() {
    if IsObject(ov_card)
        try WinSetAlwaysOnTop true, "ahk_id " ov_card.Hwnd
}

; ---- Hotkey settings window ---------------------------------------------------------------------

Overlay_Settings() {
    global ov_settingsGui
    if IsObject(ov_settingsGui) {
        try ov_settingsGui.Show()
        return
    }
    g := Gui("+AlwaysOnTop", "Wrench Macros: hotkeys")
    ov_settingsGui := g
    g.BackColor := "0F0F16"
    g.MarginX := 24
    g.MarginY := 20
    g.SetFont("s14 bold cFFFFFF", "Segoe UI")
    g.AddText("w400", ov_title)
    g.SetFont("s9 norm c9A96B8", "Segoe UI")
    g.AddText("xm y+2 w400", "Click a box, then press the key you want (a single key like R or 4, or a combination like Ctrl+F9). The keys work while the game window is active.")
    g.SetFont("s10 norm cE8E8F0", "Segoe UI")
    ctls := Map()
    for a in ov_actions {
        g.AddText("xm y+12 w210 h26 +0x200", a["label"])
        ctls[a["id"]] := g.AddHotkey("x+10 yp w170", a["key"])
    }
    save := g.AddButton("xm y+22 w110 Default", "Save")
    defaults := g.AddButton("x+10 yp w130", "Default keys")
    cancel := g.AddButton("x+10 yp w100", "Cancel")
    save.OnEvent("Click", (*) => Overlay_SaveHotkeys(g, ctls))
    defaults.OnEvent("Click", (*) => Overlay_FillDefaults(ctls))
    cancel.OnEvent("Click", (*) => Overlay_CloseSettings(g))
    g.OnEvent("Close", (*) => Overlay_CloseSettings(g))
    g.Show()
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "int", 20, "int*", 1, "int", 4)
}

Overlay_CloseSettings(g) {
    global ov_settingsGui
    ov_settingsGui := ""
    g.Destroy()
}

Overlay_FillDefaults(ctls) {
    for a in ov_actions
        ctls[a["id"]].Value := a["default"]
}

Overlay_SaveHotkeys(g, ctls) {
    keys := Map()
    seen := Map()
    for a in ov_actions {
        k := ctls[a["id"]].Value
        if k = "" {
            MsgBox "Pick a key for: " a["label"], "Wrench Macros", 0x30
            return
        }
        if seen.Has(StrLower(k)) {
            MsgBox "The key " Overlay_KeyLabel(k) " is used twice. Every action needs its own key.", "Wrench Macros", 0x30
            return
        }
        seen[StrLower(k)] := true
        keys[a["id"]] := k
    }
    for a in ov_actions
        Overlay_Unbind(a)
    problems := ""
    for a in ov_actions {
        a["key"] := keys[a["id"]]
        if !Overlay_Bind(a) {
            problems .= "`n" a["label"] " (" Overlay_KeyLabel(a["key"]) ")"
            a["key"] := a["default"]
            Overlay_Bind(a)
        }
        IniWrite a["key"], ov_ini, ov_title, a["id"]
    }
    Overlay_Build()
    Overlay_CloseSettings(g)
    if problems != ""
        MsgBox "These keys could not be used, so their default keys were put back:" problems, "Wrench Macros", 0x30
}
