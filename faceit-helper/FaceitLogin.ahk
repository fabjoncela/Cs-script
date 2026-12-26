#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn
FindVisibleControl(root, automation, label, controlType, requireEnabled := true, substring := false, accept := 0, diagnostic := 0) {
    ; UI Automation NameProperty (30005), with a VT_BSTR condition.
    variant := Buffer(24, 0)
    name := 0
    propertyId := 30005
    if label = "" {
        propertyId := 30003 ; ControlTypeProperty, VT_I4
        NumPut("ushort", 3, variant)
        NumPut("int", controlType, variant, 8)
    } else {
        name := DllCall("OleAut32\SysAllocString", "wstr", label, "ptr")
        NumPut("ushort", 8, variant)
        NumPut("ptr", name, variant, 8)
    }
    try {
        if substring
            ComCall(24, automation, "int", 30005, "ptr", variant, "int", 2, "ptr*", &condition := 0)
        else
            ComCall(23, automation, "int", propertyId, "ptr", variant, "ptr*", &condition := 0)
    }
    finally DllCall("OleAut32\SysFreeString", "ptr", name)
    filter := ComValue(13, condition, 1)
    ComCall(6, root, "int", 4, "ptr", filter, "ptr*", &results := 0) ; FindAll descendants
    elements := ComValue(13, results, 1)
    ComCall(3, elements, "int*", &count := 0)
    match := 0
    visibleCount := 0, enabledCount := 0
    Loop count {
        ComCall(4, elements, "int", A_Index - 1, "ptr*", &item := 0)
        element := ComValue(13, item, 1)
        ComCall(21, element, "int*", &kind := 0)
        ComCall(28, element, "int*", &enabled := 0)
        ComCall(38, element, "int*", &offscreen := 0)
        if diagnostic && kind = controlType && !offscreen {
            visibleCount += 1
            if enabled
                enabledCount += 1
            diagnostic.visible := Max(diagnostic.visible, Min(99, visibleCount))
            diagnostic.enabled := Max(diagnostic.enabled, Min(99, enabledCount))
        }
        if kind = controlType && (enabled || !requireEnabled) && !offscreen {
            if accept && !accept.Call(element)
                continue
            if match
                return 0
            match := element
        }
    }
    return match
}

ReadSidebarAccount(root, automation) {
    documentRect := Buffer(16, 0)
    ComCall(43, root, "ptr", documentRect)
    left := NumGet(documentRect, 0, "int")
    bottom := NumGet(documentRect, 12, "int")
    for presenceText in ["Online", "Offline", "Away", "Do not disturb", "Invisible"] {
        control := FindVisibleControl(root, automation, "", 50000, true, false,
            IsSidebarAccountControl.Bind(left, bottom, presenceText))
        if !control
            continue
        ComCall(23, control, "ptr*", &namePtr := 0)
        if !namePtr
            continue
        try label := StrGet(namePtr, "UTF-16")
        finally DllCall("OleAut32\SysFreeString", "ptr", namePtr)
        if RegExMatch(label, "^([A-Za-z0-9_-]{1,32}) " presenceText "$", &account)
            return account[1]
    }
    return ""
}

IsSidebarAccountControl(left, bottom, presence, element) {
    rect := Buffer(16, 0)
    ComCall(43, element, "ptr", rect)
    x := NumGet(rect, 0, "int")
    y := NumGet(rect, 12, "int")
    if x < left || x > left + 240 || y < bottom - 120 || y > bottom
        return false
    ComCall(23, element, "ptr*", &namePtr := 0)
    if !namePtr
        return false
    try return RegExMatch(StrGet(namePtr, "UTF-16"), "^[A-Za-z0-9_-]{1,32} " presence "$") > 0
    finally DllCall("OleAut32\SysFreeString", "ptr", namePtr)
}

WaitForWebsiteAccount(chromePath, excluded, username, waitMs, existing := false) {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    deadline := A_TickCount + waitMs
    while A_TickCount < deadline {
        matched := false
        for windowId in WinGetList("ahk_exe chrome.exe") {
            if InStr("," excluded ",", "," windowId ",") || StrLower(WinGetProcessPath(windowId)) != StrLower(chromePath)
                continue
            try {
                ComCall(6, automation, "ptr", windowId, "ptr*", &rootPtr := 0)
                root := ComValue(13, rootPtr, 1)
                address := ReadAddress(root, automation)
                if !RegExMatch(address, "i)^(?:https://)?(?:www\.)?faceit\.com(?:/|$)")
                    continue
                account := ReadSidebarAccount(root, automation)
                if account != "" && ReadAddress(root, automation) == address {
                    if !existing || account != username
                        return account == username ? 0 : 21
                    matched := true
                }
            } catch {
                ; The browser may be replacing its accessibility tree.
            }
        }
        if matched
            return 0
        Sleep(250)
    }
    return 20
}

ReadAddress(root, automation) {
    address := FindVisibleControl(root, automation, "Address and search bar", 50004)
    if !address
        return ""
    ComCall(16, address, "int", 10002, "ptr*", &valuePattern := 0)
    if !valuePattern
        return ""
    pattern := ComValue(13, valuePattern, 1)
    ComCall(4, pattern, "ptr*", &value := 0)
    if !value
        return ""
    try return StrGet(value, "UTF-16")
    finally DllCall("OleAut32\SysFreeString", "ptr", value)
}

SetFormValue(field, value) {
    ComCall(16, field, "int", 10002, "ptr*", &pattern := 0)
    if !pattern
        throw Error("The form field cannot be set.")
    ComCall(3, ComValue(13, pattern, 1), "wstr", value)
}

SubmitWebsiteForm(targetPath, existingWindows, login, password) {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    deadline := A_TickCount + 8500
    origin := "i)^(?:https://)?accounts\.faceit\.com/login(?:[?#]|$)"
    while A_TickCount < deadline {
        matches := []
        for hwnd in WinGetList("FACEIT Connect ahk_exe chrome.exe") {
            if InStr("," existingWindows ",", "," hwnd ",") || StrLower(WinGetProcessPath(hwnd)) != StrLower(targetPath)
                continue
            ComCall(6, automation, "ptr", hwnd, "ptr*", &rootPtr := 0)
            root := ComValue(13, rootPtr, 1)
            if RegExMatch(ReadAddress(root, automation), origin)
                matches.Push({hwnd: hwnd, root: root})
        }
        if matches.Length = 1 {
            window := matches[1]
            form := FindVisibleControl(window.root, automation, "FACEIT Connect", 50030)
            if form {
                email := FindVisibleControl(form, automation, "Email address", 50004)
                secret := FindVisibleControl(form, automation, "Password", 50004)
                button := FindVisibleControl(form, automation, "LOG IN", 50000, false)
                if email && secret && button {
                    ComCall(35, secret, "int*", &isPassword := 0)
                    if !isPassword
                        return 18
                    WinActivate(window.hwnd)
                    if !RegExMatch(ReadAddress(window.root, automation), origin)
                        return 18
                    SetFormValue(email, login)
                    SetFormValue(secret, password)
                    Loop 10 {
                        if !RegExMatch(ReadAddress(window.root, automation), origin)
                            return 19
                        button := FindVisibleControl(form, automation, "LOG IN", 50000)
                        if button {
                            ComCall(16, button, "int", 10000, "ptr*", &invoke := 0)
                            if !invoke
                                return 19
                            ComCall(3, ComValue(13, invoke, 1))
                            return 0
                        }
                        Sleep(100)
                    }
                    return 19
                }
            }
        }
        Sleep(250)
    }
    return 18
}

 ; Diagnostic token reads are optional, read-only and never used to select a target.
; No PID, window name, executable path or UIA property text is emitted.
FaceitIntegrity(pid) {
    process := 0, token := 0
    try {
        process := DllCall("OpenProcess", "uint", 0x1000, "int", 0, "uint", pid, "ptr")
        if !process || !DllCall("Advapi32\OpenProcessToken", "ptr", process, "uint", 8, "ptr*", &token, "int")
            return "unknown"
        DllCall("Advapi32\GetTokenInformation", "ptr", token, "int", 25, "ptr", 0, "uint", 0, "uint*", &needed := 0, "int")
        if needed < A_PtrSize || needed > 4096
            return "unknown"
        info := Buffer(needed, 0)
        if !DllCall("Advapi32\GetTokenInformation", "ptr", token, "int", 25, "ptr", info, "uint", needed, "uint*", &needed, "int")
            return "unknown"
        sid := NumGet(info, 0, "ptr")
        if !sid || !DllCall("Advapi32\IsValidSid", "ptr", sid, "int")
            return "unknown"
        countPtr := DllCall("Advapi32\GetSidSubAuthorityCount", "ptr", sid, "ptr")
        if !countPtr || !NumGet(countPtr, 0, "uchar")
            return "unknown"
        ridPtr := DllCall("Advapi32\GetSidSubAuthority", "ptr", sid, "uint", NumGet(countPtr, 0, "uchar") - 1, "ptr")
        if !ridPtr
            return "unknown"
        rid := NumGet(ridPtr, 0, "uint")
        return rid < 0x2000 ? "low" : rid < 0x3000 ? "medium" : rid < 0x4000 ? "high" : "system"
    } catch {
        return "unknown"
    } finally {
        if token
            DllCall("CloseHandle", "ptr", token)
        if process
            DllCall("CloseHandle", "ptr", process)
    }
}

MakeFaceitButtonDiagnostic() {
    return {route: "search", process: 0, selector: 0, path: 0, origin: 0, targetRead: false, visible: 0, enabled: 0, invoke: 0, legacy: 0,
        retries: 0, category: "none", code: "00000000", helper: "unknown", target: "unknown"}
}

RecordFaceitButtonException(diagnostic, caughtError) {
    try {
        diagnostic.category := caughtError is OSError ? "os" : "other"
        diagnostic.code := caughtError is OSError ? Format("{:08X}", caughtError.Number & 0xffffffff) : "00000000"
    }
}

EmitFaceitButtonDiagnostic(diagnostic, elapsed) {
    try {
        ; Only fixed categories and bounded numeric counters enter this line.
        text := "FACEIT_BUTTON_V1 route=" diagnostic.route " process=" diagnostic.process " selector=" diagnostic.selector " path=" diagnostic.path " origin=" diagnostic.origin
            . " helper=" diagnostic.helper " target=" diagnostic.target " visible=" diagnostic.visible " enabled=" diagnostic.enabled
            . " invoke=" diagnostic.invoke " legacy=" diagnostic.legacy " attempts=" Min(999, diagnostic.retries)
            . " elapsed_ms=" Min(99999, Max(0, elapsed)) " exception=" diagnostic.category " code=" diagnostic.code
        FileAppend(text Chr(10), "*", "UTF-8")
    }
}

OpenOfficialSignIn(purpose, targetPath, probe := false, existingWindows := "") {
    began := A_TickCount
    diagnostic := MakeFaceitButtonDiagnostic()
    try diagnostic.helper := FaceitIntegrity(DllCall("GetCurrentProcessId", "uint"))
    try {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    deadline := A_TickCount + 7000
    selector := purpose = "website" ? "ahk_exe chrome.exe" : "FACEIT Anti-cheat ahk_exe faceitclient.exe"
    label := purpose = "website" ? "Log in" : "Login with Faceit"
    while A_TickCount < deadline {
        diagnostic.retries += 1
        for hwnd in WinGetList(selector) {
            diagnostic.process := 1
            diagnostic.selector := 1
            try {
                if InStr("," existingWindows ",", "," hwnd ",")
                    continue
                if StrLower(WinGetProcessPath(hwnd)) != StrLower(targetPath)
                    continue
                diagnostic.path := 1
                if !diagnostic.targetRead {
                    diagnostic.targetRead := true
                    try diagnostic.target := FaceitIntegrity(WinGetPID(hwnd))
                }
                ComCall(6, automation, "ptr", hwnd, "ptr*", &rootPtr := 0)
                root := ComValue(13, rootPtr, 1)
                if purpose = "website" && !RegExMatch(ReadAddress(root, automation), "i)^(?:https://)?(?:www\.)?faceit\.com/en/?$")
                    continue
                diagnostic.origin := 1
                button := FindVisibleControl(root, automation, label, 50000, true, false, 0, diagnostic)
                if !button && purpose = "website"
                    button := FindVisibleControl(root, automation, "LOG IN", 50000, true, false, 0, diagnostic)
                if !button
                    continue
                ComCall(16, button, "int", 10000, "ptr*", &invoke := 0)
                if invoke {
                    diagnostic.invoke := 1
                    if !probe
                        ComCall(3, ComValue(13, invoke, 1))
                    else
                        ObjRelease(invoke)
                    return true
                }
                ComCall(16, button, "int", 10018, "ptr*", &legacy := 0)
                if legacy {
                    diagnostic.legacy := 1
                    if !probe
                        ComCall(4, ComValue(13, legacy, 1))
                    else
                        ObjRelease(legacy)
                    return true
                }
            } catch as caughtError {
                RecordFaceitButtonException(diagnostic, caughtError)
                ; The window can close or rerender while the control is loading.
            }
        }
        Sleep(250)
    }
    return false
    } catch as caughtError {
        RecordFaceitButtonException(diagnostic, caughtError)
        throw caughtError
    } finally {
        ; When the actual selector found no usable path, observe the fixed
        ; executable's window list once *after* the decision. Never invoke it.
        if !diagnostic.path {
            try {
                for hwnd in WinGetList(purpose = "website" ? "ahk_exe chrome.exe" : "ahk_exe faceitclient.exe") {
                    diagnostic.process := 1
                    if StrLower(WinGetProcessPath(hwnd)) = StrLower(targetPath) {
                        diagnostic.path := 1
                        try diagnostic.target := FaceitIntegrity(WinGetPID(hwnd))
                        break
                    }
                }
            }
        }
        EmitFaceitButtonDiagnostic(diagnostic, A_TickCount - began)
    }
}

ReadAntiCheatSession(clientPath, username) {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    for clientWindow in WinGetList("FACEIT Anti-cheat ahk_exe faceitclient.exe") {
        try {
            if StrLower(WinGetProcessPath(clientWindow)) != StrLower(clientPath)
                continue
            ComCall(6, automation, "ptr", clientWindow, "ptr*", &rootPtr := 0)
            root := ComValue(13, rootPtr, 1)
            if FindVisibleControl(root, automation, "Logout", 50000, false) {
                if !FindVisibleControl(root, automation, username, 50020, false)
                    return 23
                return FindVisibleControl(root, automation, "Connected", 50020, false) ? 22 : 24
            }
        } catch {
            ; The app may be opening or rebuilding its controls.
        }
    }
    return 16
}

WaitForAntiCheatConnection(clientPath, username, initialState := 24) {
    deadline := A_TickCount + 15000
    blocker := initialState
    while A_TickCount < deadline {
        state := ReadAntiCheatSession(clientPath, username)
        if state = 22
            return 22
        ; Logout can be visible before the exact account name has rendered.
        ; Wait for the verified window to expose all three controls together.
        if state = 23 || state = 24
            blocker := state
        Sleep(350)
    }
    return blocker
}

ContinueAntiCheat(clientPath, chromePath, username) {
    session := ReadAntiCheatSession(clientPath, username)
    if session != 16 {
        diagnostic := MakeFaceitButtonDiagnostic()
        diagnostic.route := "existing"
        try diagnostic.helper := FaceitIntegrity(DllCall("GetCurrentProcessId", "uint"))
        EmitFaceitButtonDiagnostic(diagnostic, 0)
        if session = 23 || session = 24
            return WaitForAntiCheatConnection(clientPath, username, session)
        return session
    }
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    oldPages := Map()
    for windowId in WinGetList("ahk_exe chrome.exe") {
        if StrLower(WinGetProcessPath(windowId)) != StrLower(chromePath)
            continue
        ComCall(6, automation, "ptr", windowId, "ptr*", &rootPtr := 0)
        oldPages[windowId] := ReadAddress(ComValue(13, rootPtr, 1), automation)
    }
    if !OpenOfficialSignIn("anticheat", clientPath) {
        session := ReadAntiCheatSession(clientPath, username)
        return (session = 23 || session = 24) ? WaitForAntiCheatConnection(clientPath, username, session) : session
    }
    deadline := A_TickCount + 8500
    while A_TickCount < deadline {
        matches := []
        for windowId in WinGetList("FACEIT Connect ahk_exe chrome.exe") {
            if StrLower(WinGetProcessPath(windowId)) != StrLower(chromePath)
                continue
            ComCall(6, automation, "ptr", windowId, "ptr*", &rootPtr := 0)
            root := ComValue(13, rootPtr, 1)
            address := ReadAddress(root, automation)
            if !RegExMatch(address, "iD)^(?:https://)?accounts\.faceit\.com/(?:accounts|login)\?[^#]+$")
                continue
            ; Accept only the official Anti-Cheat OAuth client and a fresh page.
            if !RegExMatch(address, "i)[?&]client_id=9f08f5e5-1b73-45d5-87ef-b1749ce0ee4f(?:&|$)")
                continue
            if oldPages.Has(windowId) && oldPages[windowId] == address
                continue
            matches.Push({root: root, address: address})
        }
        if matches.Length = 1 {
            match := matches[1]
            if !(ReadAddress(match.root, automation) == match.address)
                return 20
            form := FindVisibleControl(match.root, automation, "FACEIT Connect", 50030)
            if form {
                button := FindVisibleControl(form, automation, "Continue as " username, 50000)
                if button {
                    ComCall(16, button, "int", 10000, "ptr*", &invoke := 0)
                    if !invoke
                        return 20
                    ComCall(3, ComValue(13, invoke, 1))
                    return WaitForAntiCheatConnection(clientPath, username)
                }
                ; UIA's substring condition narrows the search. Check the prefix
                ; explicitly before reporting a different account.
                choice := FindVisibleControl(form, automation, "Continue as ", 50000, true, true)
                if choice {
                    ComCall(23, choice, "ptr*", &namePtr := 0)
                    if namePtr {
                        try label := StrGet(namePtr, "UTF-16")
                        finally DllCall("OleAut32\SysFreeString", "ptr", namePtr)
                        if RegExMatch(label, "^Continue as .+$") && !(label == "Continue as " username)
                            return 21
                    }
                }
            }
        }
        Sleep(250)
    }
    return 20
}

WatchWebLogfcHost() {
    parentPid := EnvGet("CAFE_LOGFC_HOST_PID")
    if !RegExMatch(parentPid, "^[1-9][0-9]*$")
        return
    handle := DllCall("OpenProcess", "uint", 0x100000, "int", false, "uint", Integer(parentPid), "ptr")
    if !handle
        ExitApp(25)
    SetTimer(() => CheckWebLogfcHost(handle), 200)
    OnExit((*) => CloseWebLogfcHostHandle(handle))
}

CheckWebLogfcHost(handle) {
    if DllCall("WaitForSingleObject", "ptr", handle, "uint", 0, "uint") != 258
        ExitApp(25)
}

CloseWebLogfcHostHandle(handle) {
    DllCall("CloseHandle", "ptr", handle)
}

InvokeRepeekControl(control) {
    if !control
        return false
    ComCall(16, control, "int", 10000, "ptr*", &pattern := 0)
    if !pattern
        return false
    ComCall(3, ComValue(13, pattern, 1))
    return true
}

RepeekDocumentUrl(element) {
    ComCall(16, element, "int", 10002, "ptr*", &pattern := 0)
    if !pattern
        return ""
    ComCall(4, ComValue(13, pattern, 1), "ptr*", &url := 0)
    if !url
        return ""
    try return StrGet(url, "UTF-16")
    finally DllCall("OleAut32\SysFreeString", "ptr", url)
}

IsRepeekDocument(element) {
    return RegExMatch(RepeekDocumentUrl(element), "^chrome-extension://mokknliiomknodkdmpcellamkopbdmao/popup/index\.html(?:[?#].*)?$") > 0
}

IsRepeekFaceitLauncher(pageRect, element) {
    bounds := Buffer(16, 0)
    ComCall(43, element, "ptr", bounds)
    rightGap := NumGet(pageRect, 8, "int") - NumGet(bounds, 8, "int")
    bottomGap := NumGet(pageRect, 12, "int") - NumGet(bounds, 12, "int")
    width := NumGet(bounds, 8, "int") - NumGet(bounds, 0, "int")
    height := NumGet(bounds, 12, "int") - NumGet(bounds, 4, "int")
    ComCall(23, element, "ptr*", &label := 0)
    try name := label ? StrGet(label, "UTF-16") : ""
    finally DllCall("OleAut32\SysFreeString", "ptr", label)
    return name = "" && width >= 35 && width <= 70 && Abs(width - height) <= 2
        && rightGap >= 0 && rightGap <= 24 && bottomGap >= 0 && bottomGap <= 24
}

ReadRepeekToggle(control) {
    if !control
        return -1
    ComCall(16, control, "int", 10015, "ptr*", &pattern := 0)
    if !pattern
        return -1
    ComCall(4, ComValue(13, pattern, 1), "int*", &toggleState := 0)
    return toggleState
}

TurnOnRepeekToggle(control) {
    if ReadRepeekToggle(control) != 0
        return false
    ComCall(16, control, "int", 10015, "ptr*", &pattern := 0)
    if !pattern
        return false
    ComCall(3, ComValue(13, pattern, 1))
    return true
}

GetRepeekPopup(target, automation) {
    return FindVisibleControl(target.root, automation, "Repeek (formerly FACEIT Enhancer)", 50030, false, false, IsRepeekDocument)
}

WaitForRepeekPopup(target, automation, budget, requireGeneral := false) {
    deadline := A_TickCount + budget
    loop {
        if !WinActive(target.id)
            return 0
        try {
            popup := GetRepeekPopup(target, automation)
            if popup && (!requireGeneral || FindVisibleControl(popup, automation, "General", 50000))
                return popup
        }
        if A_TickCount >= deadline
            return 0
        Sleep(90)
    }
}

SameRepeekElement(automation, first, second) {
    if !first || !second
        return false
    try {
        ComCall(3, automation, "ptr", first, "ptr", second, "int*", &same := 0)
        return !!same
    } catch {
        return false
    }
}

IsSelectedRepeekBrowserTab(rootTop, element) {
    bounds := Buffer(16, 0)
    ComCall(43, element, "ptr", bounds)
    if NumGet(bounds, 4, "int") < rootTop || NumGet(bounds, 4, "int") - rootTop > 85
        return false
    ComCall(16, element, "int", 10010, "ptr*", &selection := 0)
    if !selection
        return false
    ComCall(6, ComValue(13, selection, 1), "int*", &selected := 0)
    return !!selected
}

SelectedRepeekBrowserTab(target, automation) {
    if !WinActive(target.id)
        return 0
    try {
        bounds := Buffer(16, 0)
        ComCall(43, target.root, "ptr", bounds)
        return FindVisibleControl(target.root, automation, "", 50019, false, false,
            IsSelectedRepeekBrowserTab.Bind(NumGet(bounds, 4, "int")))
    } catch {
        return 0
    }
}

OwnsSelectedRepeekTab(target, automation, tab) {
    return SameRepeekElement(automation, tab, SelectedRepeekBrowserTab(target, automation))
}

OpenRepeekWorkTab(target, automation) {
    oldTab := SelectedRepeekBrowserTab(target, automation)
    if !oldTab
        return 0
    Send("^t")
    deadline := A_TickCount + 850
    while A_TickCount < deadline {
        if !WinActive(target.id)
            return 0
        tab := SelectedRepeekBrowserTab(target, automation)
        if tab && !SameRepeekElement(automation, oldTab, tab) {
            address := ReadAddress(target.root, automation)
            if address = "" || address == "chrome://newtab" || address == "chrome://newtab/"
                return tab
            return 0
        }
        Sleep(70)
    }
    return 0
}

NavigateRepeekWorkTab(target, automation, tab, url) {
    if !OwnsSelectedRepeekTab(target, automation, tab)
        return false
    Send("^l")
    if !OwnsSelectedRepeekTab(target, automation, tab)
        return false
    SendText(url)
    Send("{Enter}")
    return true
}

EnsureRepeekSection(target, automation, section, description, readOnly) {
    popup := GetRepeekPopup(target, automation)
    if !popup || !WinActive(target.id)
        return 0
    if !FindVisibleControl(popup, automation, description, 50020, false) {
        if !InvokeRepeekControl(FindVisibleControl(popup, automation, section, 50000))
            return 0
    }
    changed := false
    deadline := A_TickCount + 2200
    loop {
        if !WinActive(target.id)
            return 0
        try {
            popup := GetRepeekPopup(target, automation)
            if popup && FindVisibleControl(popup, automation, description, 50020, false) {
                control := FindVisibleControl(popup, automation, "Enabled", 50000)
                state := ReadRepeekToggle(control)
                if state = 1
                    return changed ? 2 : 1
                if state = 0 && readOnly
                    return 3
                if state = 0 && !changed {
                    if !TurnOnRepeekToggle(control)
                        return 0
                    changed := true
                }
            }
        }
        if A_TickCount >= deadline
            return 0
        Sleep(90)
    }
}

IsRepeekEnableSwitch(element) {
    ComCall(29, element, "ptr*", &propertyText := 0) ; CurrentAutomationId
    if !propertyText
        return false
    try return StrGet(propertyText, "UTF-16") == "enableToggle"
    finally DllCall("OleAut32\SysFreeString", "ptr", propertyText)
}

EnableRepeekInChrome(target, automation, tab) {
    detailUrl := "chrome://extensions/?id=mokknliiomknodkdmpcellamkopbdmao"
    if !NavigateRepeekWorkTab(target, automation, tab, detailUrl)
        return 36
    changed := false
    deadline := A_TickCount + 3600
    loop {
        if !OwnsSelectedRepeekTab(target, automation, tab)
            return 36
        try {
            address := ReadAddress(target.root, automation)
            if address == "chrome://extensions" || address == "chrome://extensions/" {
                ; The exact details URL redirects here when the extension is absent.
                if !changed && FindVisibleControl(target.root, automation, "Extensions", 50020, false)
                    return 31
            }
            if address == detailUrl && FindVisibleControl(target.root, automation, "Repeek (formerly FACEIT Enhancer)", 50020, false) {
                control := FindVisibleControl(target.root, automation, "", 50000, true, false, IsRepeekEnableSwitch)
                state := ReadRepeekToggle(control)
                if state = 1
                    return 0
                if state = 0 && !changed {
                    if !TurnOnRepeekToggle(control)
                        return 36
                    changed := true
                }
            }
        }
        if A_TickCount >= deadline
            return changed ? 36 : 31
        Sleep(110)
    }
}

WaitForRepeekInstallation(target, automation, tab, stageFile) {
    storePath := "chromewebstore.google.com/detail/repeek-formerly-faceit-en/mokknliiomknodkdmpcellamkopbdmao"
    if !NavigateRepeekWorkTab(target, automation, tab, "https://" storePath)
        return 38
    if stageFile != ""
        try FileAppend("waiting_for_chrome_approval", stageFile, "UTF-8-RAW")
    ; Installation approval is manual. No simulated clicks or keystrokes at the
    ; browser permission prompt, and no settings changes merely because it vanished.
    deadline := A_TickCount + 55000
    clicked := false
    listingSeen := false
    while A_TickCount < deadline {
        try {
            if OwnsSelectedRepeekTab(target, automation, tab) {
                address := ReadAddress(target.root, automation)
                if address == storePath || address == "https://" storePath {
                    listingSeen := true
                    if FindVisibleControl(target.root, automation, "Remove from Chrome", 50000, false)
                        return 0
                    if !clicked {
                        add := FindVisibleControl(target.root, automation, "Add to Chrome", 50000)
                        if add && ReadAddress(target.root, automation) == address && OwnsSelectedRepeekTab(target, automation, tab)
                            clicked := InvokeRepeekControl(add)
                    }
                }
            }
        } catch {
            ; Chrome can briefly replace its accessibility tree during installation.
        }
        Sleep(220)
    }
    return listingSeen ? 37 : 38
}

OpenRepeekSettingsTab(target, automation, tab, budget := 2400) {
    settingsUrl := "chrome-extension://mokknliiomknodkdmpcellamkopbdmao/popup/index.html"
    if !NavigateRepeekWorkTab(target, automation, tab, settingsUrl)
        return 0
    popup := WaitForRepeekPopup(target, automation, budget, true)
    return popup && OwnsSelectedRepeekTab(target, automation, tab)
        && ReadAddress(target.root, automation) == settingsUrl ? popup : 0
}

RepeekTabStillPresent(target, automation, tab) {
    ; After Ctrl+W, verify that the original tab item is gone, not just unselected.
    ; Use all tab items, including those scrolled off the tab strip.
    conditionValue := Buffer(24, 0)
    NumPut("ushort", 3, conditionValue)
    NumPut("int", 50019, conditionValue, 8)
    ComCall(23, automation, "int", 30003, "ptr", conditionValue, "ptr*", &condition := 0)
    ComCall(6, target.root, "int", 4, "ptr", ComValue(13, condition, 1), "ptr*", &matches := 0)
    elements := ComValue(13, matches, 1)
    ComCall(3, elements, "int*", &count := 0)
    if count = 0
        return true
    Loop count {
        ComCall(4, elements, "int", A_Index - 1, "ptr*", &candidate := 0)
        if SameRepeekElement(automation, tab, ComValue(13, candidate, 1))
            return true
    }
    return false
}

CloseVerifiedRepeekSettingsTab(target, automation, tab, document) {
    url := "chrome-extension://mokknliiomknodkdmpcellamkopbdmao/popup/index.html"
    try {
        if !OwnsSelectedRepeekTab(target, automation, tab) || ReadAddress(target.root, automation) != url
            return false
        if !SameRepeekElement(automation, document, GetRepeekPopup(target, automation))
            return false
        if !OwnsSelectedRepeekTab(target, automation, tab) || ReadAddress(target.root, automation) != url
            return false
        Send("^w")
        deadline := A_TickCount + 950
        while A_TickCount < deadline {
            if !WinActive(target.id)
                return false
            selected := SelectedRepeekBrowserTab(target, automation)
            if selected && !SameRepeekElement(automation, tab, selected) && ReadAddress(target.root, automation) != url
                && !RepeekTabStillPresent(target, automation, tab)
                return true
            Sleep(90)
        }
    }
    return false
}

ConfigureRepeek(chromePath, probe := false, stageFile := "") {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    deadline := A_TickCount + 9500
    openedFaceit := false
    while A_TickCount < deadline {
        candidates := []
        chromeWindows := []
        for windowId in WinGetList("ahk_exe chrome.exe") {
            if StrLower(WinGetProcessPath(windowId)) != StrLower(chromePath)
                continue
            ComCall(6, automation, "ptr", windowId, "ptr*", &rootPtr := 0)
            root := ComValue(13, rootPtr, 1)
            chromeWindows.Push({id: windowId, root: root})
            if RegExMatch(ReadAddress(root, automation), "i)^(?:https://)?(?:www\.)?faceit\.com(?:/|$)")
                candidates.Push({id: windowId, root: root})
        }
        if candidates.Length > 1
            return 35
        if candidates.Length = 1
            break
        if chromeWindows.Length = 1 && !probe {
            candidates := chromeWindows
            break
        }
        if chromeWindows.Length > 1
            return 35
        if !openedFaceit && !probe {
            Run('"' chromePath '" "https://www.faceit.com/en/matchmaking"')
            openedFaceit := true
        }
        Sleep(250)
    }
    if candidates.Length != 1
        return 35
    target := candidates[1]
    WinActivate(target.id)
    if !WinWaitActive(target.id,, 2)
        return 35
    root := target.root
    popupName := "Repeek (formerly FACEIT Enhancer)"
    openedSettings := 0
    workTab := 0
    verifiedPopup := GetRepeekPopup(target, automation)
    if !verifiedPopup {
        launcher := FindVisibleControl(root, automation, popupName, 50000, true, true)
        if !launcher && InvokeRepeekControl(FindVisibleControl(root, automation, "Extensions", 50000)) {
            menuDeadline := A_TickCount + 420
            while !launcher && WinActive(target.id) && A_TickCount < menuDeadline {
                launcher := FindVisibleControl(root, automation, popupName, 50000, true, true)
                if !launcher
                    Sleep(75)
            }
        }
        if launcher && InvokeRepeekControl(launcher)
            verifiedPopup := WaitForRepeekPopup(target, automation, 1050)
    }
    if !verifiedPopup && RegExMatch(ReadAddress(root, automation), "i)^(?:https://)?(?:www\.)?faceit\.com(?:/|$)") {
        pageRect := Buffer(16, 0)
        ComCall(43, root, "ptr", pageRect)
        if InvokeRepeekControl(FindVisibleControl(root, automation, "", 50000, true, false, IsRepeekFaceitLauncher.Bind(pageRect)))
            verifiedPopup := WaitForRepeekPopup(target, automation, 1050)
    }
    if !verifiedPopup {
        if probe
            return 31
        workTab := OpenRepeekWorkTab(target, automation)
        if !workTab
            return 36
        openedSettings := OpenRepeekSettingsTab(target, automation, workTab)
        if !openedSettings {
            enabled := EnableRepeekInChrome(target, automation, workTab)
            if enabled = 31 {
                installed := WaitForRepeekInstallation(target, automation, workTab, stageFile)
                if installed != 0
                    return installed
            } else if enabled != 0 {
                return enabled
            }
            openedSettings := OpenRepeekSettingsTab(target, automation, workTab, 5000)
            if !openedSettings
                return 39
        }
    }
    general := EnsureRepeekSection(target, automation, "General", "Enable or disable the extension.", probe)
    if !general
        return 32
    matchReady := EnsureRepeekSection(target, automation, "Match Ready", "Automatically accept match ready dialogs.", probe)
    if !matchReady
        return 33
    if !probe && (general = 2 || matchReady = 2) {
        ; If a write occurred, read both back without toggling anything again.
        if EnsureRepeekSection(target, automation, "General", "Enable or disable the extension.", true) != 1
            return 32
        if EnsureRepeekSection(target, automation, "Match Ready", "Automatically accept match ready dialogs.", true) != 1
            return 33
    }
    if openedSettings
        return CloseVerifiedRepeekSettingsTab(target, automation, workTab, openedSettings) ? 41 : 40
    return 0
}

WatchWebLogfcHost()

if A_Args.Length >= 2 && A_Args[1] = "rdyrepeek" {
    try ExitApp(ConfigureRepeek(A_Args[2], A_Args.Length = 3 && A_Args[3] = "probe", A_Args.Length = 3 && A_Args[3] != "probe" ? A_Args[3] : ""))
    catch
        ExitApp(34)
}

if A_Args.Length = 3 && A_Args[1] = "verify_anticheat" {
    try ExitApp(ReadAntiCheatSession(A_Args[2], A_Args[3]))
    catch
        ExitApp(17)
}

if A_Args.Length = 5 && (A_Args[1] = "verify_website" || A_Args[1] = "verify_existing_website") {
    try ExitApp(WaitForWebsiteAccount(A_Args[2], A_Args[3], A_Args[4], Integer(A_Args[5]), A_Args[1] = "verify_existing_website"))
    catch
        ExitApp(17)
}

if A_Args.Length = 4 && A_Args[1] = "continue_anticheat" {
    try ExitApp(ContinueAntiCheat(A_Args[2], A_Args[3], A_Args[4]))
    catch
        ExitApp(17)
}

if A_Args.Length >= 3 && (A_Args[1] = "open" || A_Args[1] = "probe") {
    try ExitApp(OpenOfficialSignIn(A_Args[2], A_Args[3], A_Args[1] = "probe") ? 0 : 16)
    catch
        ExitApp(17)
}

stage := "read_input"
try {
    input := FileOpen("*", "r", "UTF-8")
    if !IsObject(input)
        ExitApp(10)
    login := RTrim(input.ReadLine(), "`r`n")
    password := RTrim(input.ReadLine(), "`r`n")
    input.Close()
    if (login = "" || password = "")
        ExitApp(11)
    if A_Args.Length = 3 && A_Args[1] = "submit_website" {
        stage := "submit_website"
        excluded := A_Args[3]
        for existingLoginWindow in WinGetList("FACEIT Connect ahk_exe chrome.exe")
            excluded .= "," existingLoginWindow
        if !OpenOfficialSignIn("website", A_Args[2], false, excluded)
            ExitApp(16)
        ExitApp(SubmitWebsiteForm(A_Args[2], excluded, login, password))
    }
    stage := "wait_for_faceit_window"
    if !WinWaitActive("FACEIT",, 20)
        ExitApp(12)
    title := WinGetTitle("A")
    if !InStr(title, "FACEIT", false)
        ExitApp(13)
    Sleep(300)
    stage := "type_login"
    Send("^a")
    SendText(login)
    Send("{Tab}")
    Sleep(120)
    Send("^a")
    SendText(password)
    Sleep(120)
    stage := "submit_login"
    Send("{Enter}")
    login := ""
    password := ""
    ExitApp(0)
} catch {
    try {
        status := FileOpen("*", "w", "UTF-8")
        if IsObject(status) {
            status.Write(stage)
            status.Close()
        }
    }
    ExitApp(14)
}