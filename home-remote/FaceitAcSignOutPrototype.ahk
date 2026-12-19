#Requires AutoHotkey v2.0 64-bit
#SingleInstance Off
#Warn All, StdOut
#Warn LocalSameAsGlobal, Off
; Run only through the local PowerShell prototype; no network or agent entry.
; Exit codes contain no window text, account data, path or runtime error.

if A_Args.Length != 6 || !RegExMatch(A_Args[1], "^(probe|signout)$")
    ExitApp(25)
mode := A_Args[1]
verifiedPath := A_Args[2]
for arg in [A_Args[3], A_Args[4], A_Args[5], A_Args[6]] {
    if !RegExMatch(arg, "^[0-9]{1,19}$")
        ExitApp(25)
}
pid := Integer(A_Args[3])
hwnd := Integer(A_Args[4])
created := Integer(A_Args[5])
session := Integer(A_Args[6])
try {
    if !SessionAvailable(session) || !VerifyWindow(hwnd, pid, created, verifiedPath, session)
        ExitApp(25)
    window := "ahk_id " hwnd
    if WinGetMinMax(window) = -1 {
        if mode != "signout"
            ExitApp(23) ; A probe never changes the desktop.
        ; Restore only the exact verified window, then verify again before inspecting it.
        WinRestore(window)
        Sleep(200)
    }
    if !SessionAvailable(session) || !VerifyWindow(hwnd, pid, created, verifiedPath, session)
        ExitApp(25)
    uia := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    state := ReadControls(uia, hwnd, pid)
    if state.login && !state.logout
        ExitApp(21)
    if !IsObject(state.logout) || state.login
        ExitApp(23)
    ComCall(16, state.logout, "int", 10000, "ptr*", &pattern := 0)
    if !pattern
        ExitApp(23)
    invoke := ComValue(13, pattern, 1)
    if mode = "probe"
        ExitApp(20)
    if !SessionAvailable(session) || !VerifyWindow(hwnd, pid, created, verifiedPath, session)
        ExitApp(25)
    if !IsEnabledVisibleButton(state.logout, pid, "Logout")
        ExitApp(23)
    try {
        ComCall(3, invoke) ; IUIAutomationInvokePattern::Invoke, once only.
        deadline := A_TickCount + 7000
        while A_TickCount < deadline {
            if !SessionAvailable(session) || !VerifyWindow(hwnd, pid, created, verifiedPath, session)
                ExitApp(24)
            try {
                after := ReadControls(uia, hwnd, pid)
                if IsObject(after.login) && !after.logout
                    ExitApp(22)
            }
            Sleep(250)
        }
    } catch {
        ExitApp(24)
    }
    ExitApp(24)
} catch {
    ExitApp(23)
}

SessionAvailable(session) {
    if session = 0 || ProcessExist("cs2.exe")
        return false
    current := 0
    if !DllCall("ProcessIdToSessionId", "uint", DllCall("GetCurrentProcessId", "uint"), "uint*", &current) || current != session
        return false
    data := 0
    size := 0
    if !DllCall("Wtsapi32\WTSQuerySessionInformationW", "ptr", 0, "uint", session, "int", 8, "ptr*", &data, "uint*", &size) || !data
        return false
    try {
        if size < 4 || NumGet(data, "int") != 0 ; WTSActive
            return false
    } finally DllCall("Wtsapi32\WTSFreeMemory", "ptr", data)
    desktop := DllCall("OpenInputDesktop", "uint", 0, "int", false, "uint", 1, "ptr")
    if !desktop
        return false
    try {
        name := Buffer(256)
        return DllCall("GetUserObjectInformationW", "ptr", desktop, "int", 2, "ptr", name, "uint", name.Size, "uint*", &needed := 0)
            && StrGet(name, "UTF-16") == "Default"
    } finally DllCall("CloseDesktop", "ptr", desktop)
}

VerifyWindow(hwnd, pid, instance, path, session) {
    window := "ahk_id " hwnd
    if !WinExist(window) || WinGetPID(window) != pid || StrLower(WinGetProcessPath(window)) != StrLower(path)
        return false
    if StrLower(WinGetTitle(window)) != "faceit anti-cheat"
        return false
    windows := WinGetList("ahk_pid " pid)
    count := 0
    for candidate in windows {
        if StrLower(WinGetTitle("ahk_id " candidate)) = "faceit anti-cheat"
            count++
    }
    if count != 1
        return false
    actualSession := 0
    if !DllCall("ProcessIdToSessionId", "uint", pid, "uint*", &actualSession) || actualSession != session
        return false
    process := DllCall("OpenProcess", "uint", 0x1000, "int", false, "uint", pid, "ptr") ; query only
    if !process
        return false
    try {
        times := Buffer(32)
        return DllCall("GetProcessTimes", "ptr", process, "ptr", times.Ptr, "ptr", times.Ptr+8, "ptr", times.Ptr+16, "ptr", times.Ptr+24)
            && NumGet(times, "int64") = instance
    } finally DllCall("CloseHandle", "ptr", process)
}

ReadControls(uia, hwnd, pid) {
    ComCall(6, uia, "ptr", hwnd, "ptr*", &rootPtr := 0)
    root := ComValue(13, rootPtr, 1)
    ComCall(20, root, "int*", &rootPid := 0)
    if rootPid != pid
        throw Error("Window changed")
    logout := FindButton(uia, root, pid, "Logout")
    login := FindButton(uia, root, pid, "Login with Faceit")
    ; Presence of duplicates is ambiguous, not evidence of the opposite state.
    if logout = -1 || login = -1
        throw Error("Ambiguous known controls")
    return {logout: logout, login: login}
}

FindButton(uia, root, pid, label) {
    value := Buffer(24, 0)
    name := DllCall("OleAut32\SysAllocString", "wstr", label, "ptr")
    if !name
        throw Error("Could not inspect known controls")
    NumPut("ushort", 8, value)
    NumPut("ptr", name, value, 8)
    try {
        ComCall(24, uia, "int", 30005, "ptr", value, "int", 1, "ptr*", &condition := 0) ; Name, ignore case
    } finally DllCall("OleAut32\SysFreeString", "ptr", name)
    filter := ComValue(13, condition, 1)
    ComCall(6, root, "int", 4, "ptr", filter, "ptr*", &items := 0)
    results := ComValue(13, items, 1)
    ComCall(3, results, "int*", &count := 0)
    if count > 4
        return -1
    match := 0
    Loop count {
        ComCall(4, results, "int", A_Index-1, "ptr*", &item := 0)
        element := ComValue(13, item, 1)
        if !IsEnabledVisibleButton(element, pid, label)
            continue
        if IsObject(match)
            return -1
        match := element
    }
    return match
}

IsEnabledVisibleButton(element, pid, label) {
    ComCall(20, element, "int*", &elementPid := 0)
    ComCall(21, element, "int*", &kind := 0)
    ComCall(28, element, "int*", &enabled := 0)
    ComCall(38, element, "int*", &offscreen := 0)
    if elementPid != pid || kind != 50000 || !enabled || offscreen
        return false
    ComCall(23, element, "ptr*", &name := 0)
    if !name
        return false
    try return StrLower(StrGet(name, "UTF-16")) == StrLower(label)
    finally DllCall("OleAut32\SysFreeString", "ptr", name)
}
