#Requires -Version 5.1
# Runs a detached fake-status fixture. It never opens a Cafe or FACEIT window.
param([Parameter(Mandatory=$true)][string]$AutoHotkeyPath)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$bat=[IO.File]::ReadAllText((Join-Path $root 'cafe.bat'))
$pattern='(?ms)^WaitForAntiCheatConnection\(.*?^\}(?=\r?$)'
$wait=[regex]::Match($bat,$pattern)
if(-not $wait.Success){throw 'Could not extract the Anti-Cheat wait.'}
if(([regex]::Matches($bat,'session = 23 \|\| session = 24')).Count -ne 2){
    throw 'Both already-open Anti-Cheat paths must allow the exact account to finish loading.'
}
$body=$wait.Value.Replace('A_TickCount','fixtureTick').Replace('Sleep(350)','FixtureSleep(350)')
$globalDeclaration='$1' + [Environment]::NewLine + '    global fixtureTick'
$body=$body -replace '(?m)(^WaitForAntiCheatConnection[^\r\n]+\{)',$globalDeclaration
$fixture=@'
#Requires AutoHotkey v2.0
global fixtureTick := 0
global fixtureStates := []
global fixtureRead := 0

ReadAntiCheatSession(path, username) {
    global fixtureRead, fixtureStates
    if !(username == "FixtureExpected")
        throw Error("expected account was lost")
    fixtureRead += 1
    index := Min(fixtureRead, fixtureStates.Length)
    return fixtureStates[index]
}
FixtureSleep(ms) {
    global fixtureTick
    fixtureTick += ms
}
CheckCase(states, start, result, waits) {
    global fixtureTick, fixtureStates, fixtureRead
    fixtureTick := 0
    fixtureRead := 0
    fixtureStates := states
    observed := WaitForAntiCheatConnection("fixture", "FixtureExpected", start)
    if observed != result || fixtureTick != waits * 350
        throw Error("unexpected wait/result: " observed "/" fixtureTick)
}
CheckCase([23, 24, 22], 24, 22, 2)
CheckCase([23], 23, 23, 43)
CheckCase([24], 23, 24, 43)
CheckCase([16], 23, 23, 43)
CheckCase([22], 24, 22, 0)
ExitApp(0)
'@
$exe=(Resolve-Path -LiteralPath $AutoHotkeyPath).ProviderPath
$test=Join-Path ([IO.Path]::GetTempPath()) ('cafe-faceit-wait-' + [Guid]::NewGuid().ToString('n') + '.ahk')
try{
    [IO.File]::WriteAllText($test, $fixture + [Environment]::NewLine + $body)
    $proc=Start-Process -FilePath $exe -ArgumentList @('/ErrorStdOut', ('"'+$test+'"')) -WindowStyle Hidden -PassThru
    try{
        if(-not $proc.WaitForExit(10000)){ $proc.Kill(); throw 'Detached Anti-Cheat fixture timed out.' }
        if($proc.ExitCode -ne 0){throw ('Detached Anti-Cheat fixture failed: '+$proc.ExitCode)}
    }finally{ $proc.Dispose() }
}finally{ Remove-Item -LiteralPath $test -Force -ErrorAction SilentlyContinue }
'PASS: delayed expected account, permanent unverified account, missing controls, and Connected.'
