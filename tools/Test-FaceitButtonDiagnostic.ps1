param([string]$RuntimePath,[switch]$DownloadPortableAutoHotkey,[switch]$RunDisposableUia)
$ErrorActionPreference='Stop'
$base=Split-Path -Parent $PSScriptRoot
$raw=[IO.File]::ReadAllText((Join-Path $base 'cafe.bat'))
$source=($raw -split '(?m)^# POWERSHELL_GUI\r?\n',2)[1]
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Launcher PowerShell parse failed.'}
foreach($name in @('Read-FaceitButtonDiagnostic','Write-FaceitButtonDiagnostic','Get-FaceitPortableRuntimePath','Install-FaceitPortableRuntime','Get-FaceitLoginHelperPath')){
    $definition=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$false)
    if(-not $definition){throw ('Missing '+$name)}
    . ([ScriptBlock]::Create($definition.Extent.Text))
}
function Assert-True($Condition,$Message){if(-not $Condition){throw $Message}}
$script:Logs=New-Object 'System.Collections.Generic.List[string]'
function Write-Log {param([string]$Message,[string]$Level) $script:Logs.Add($Message)}
$script:FaceitButtonDiagnostics=New-Object 'System.Collections.Generic.List[object]'
$valid='FACEIT_BUTTON_V1 route=search process=1 selector=1 path=1 origin=1 helper=medium target=high visible=2 enabled=1 invoke=0 legacy=0 attempts=15 elapsed_ms=7000 exception=os code=80070005'
$private='C:\Users\Private\account@example.invalid password SECRET https://example.invalid'
Assert-True ((Read-FaceitButtonDiagnostic ($private+[Environment]::NewLine+$valid)) -ceq $valid) 'Closed safe line not selected.'
foreach($bad in @($valid+' '+$private,$valid+[Environment]::NewLine+$valid,$valid.Replace('target=high','target='+$private),$valid.Replace('visible=2','visible=100'),$valid.Replace('code=80070005','code=123456789'),('x'*4097))){
    Assert-True ($null -eq (Read-FaceitButtonDiagnostic $bad)) 'Malformed/unbounded/duplicate line accepted.'
}
$helper=Join-Path $base 'faceit-helper/FaceitLogin.ahk'
$null=Write-FaceitButtonDiagnostic -Output ($private+[Environment]::NewLine+$valid) -Helper $helper -Purpose anticheat -WebAction -ExitCode 16
$null=Write-FaceitButtonDiagnostic -Output $valid -Helper $helper -Purpose website -ExitCode 0
$null=Write-FaceitButtonDiagnostic -Output $private -Helper $helper -Purpose website -ExitCode 16
Assert-True ($script:FaceitButtonDiagnostics.Count -eq 2) 'Result history exceeds the fixed bound.'
Assert-True ($script:FaceitButtonDiagnostics[0].status -ceq 'FAILED' -and $script:FaceitButtonDiagnostics[1].status -ceq 'SUCCESS') 'Result steps do not distinguish helper outcomes.'
Assert-True (($script:Logs -join ' ') -notmatch 'Private|SECRET|example\.invalid') 'Sensitive raw output was logged.'
Assert-True (($script:Logs -join ' ') -match 'surface=web purpose=anticheat helper_sha256=[a-f0-9]{64} exit=16') 'Safe surface/digest/exit classification missing.'
$canonical=[IO.File]::ReadAllText($helper)
$packed=[regex]::Match($source,'(?m)^    \$packed=''([A-Za-z0-9+/=]+)'' # FACEIT_HELPER_GZIP_V1')
Assert-True $packed.Success 'Packed helper missing.'
$ms=[IO.MemoryStream]::new([Convert]::FromBase64String($packed.Groups[1].Value))
$gz=[IO.Compression.GZipStream]::new($ms,[IO.Compression.CompressionMode]::Decompress)
$r=[IO.StreamReader]::new($gz,[Text.Encoding]::UTF8)
try{Assert-True ($r.ReadToEnd() -ceq $canonical) 'Packed helper differs from reviewed source.'}finally{$r.Dispose();$gz.Dispose();$ms.Dispose()}
Assert-True ((Get-Item -LiteralPath (Join-Path $base 'cafe.bat')).Length -le 999139) 'Portable transition budget exceeded.'
Write-Output 'PASS: strict redaction, bounded diagnostics, surface and result status, exact embedded source and transition budget.'
if(-not $RuntimePath -and -not $DownloadPortableAutoHotkey){return}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeFaceitDiagFixture-'+[guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $root)
$originalLocal=$env:LOCALAPPDATA
try{
    if($DownloadPortableAutoHotkey){
        $env:LOCALAPPDATA=$root
        $script:FaceitRuntimeVersion='2.0.31'
        $script:FaceitRuntimeBaseUrl='https://www.autohotkey.com/download/2.0'
        $RuntimePath=Install-FaceitPortableRuntime
    }
    # Declarations only; no production dispatch or FACEIT/Chrome interaction.
    $marker='WatchWebLogfcHost()'+[Environment]::NewLine+[Environment]::NewLine+'if A_Args.Length'
    $offset=$canonical.IndexOf($marker)
    if($offset -lt 10000){throw 'Could not isolate the exact helper definitions.'}
    $fixture=$canonical.Substring(0,$offset)+@"

fixtureDiagnostic := MakeFaceitButtonDiagnostic()
fixtureDiagnostic.helper := FaceitIntegrity(DllCall("GetCurrentProcessId", "uint"))
if fixtureDiagnostic.helper = "unknown"
    ExitApp(91)
"@
    if($RunDisposableUia){
        $fixture+=@"

; This own window is a disposable harness, no FACEIT and no invocation.
guiFixture := Gui(, "Cafe fixtureDiagnostic fixture")
firstButton := guiFixture.AddButton("x10 y10 w100 h25", "CAFEDIAG")
secondButton := guiFixture.AddButton("x10 y40 w100 h25", "CAFEDIAG")
guiFixture.Show("NA w140 h90")
Sleep(250)
fixtureAutomation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
ComCall(6, fixtureAutomation, "ptr", guiFixture.Hwnd, "ptr*", &fixtureRootPtr := 0)
fixtureRoot := ComValue(13, fixtureRootPtr, 1)
if FindVisibleControl(fixtureRoot, fixtureAutomation, "CAFEDIAG", 50000, true, false, 0, fixtureDiagnostic)
    ExitApp(92)
if fixtureDiagnostic.visible != 2 || fixtureDiagnostic.enabled != 2
    ExitApp(93)
secondButton.Enabled := false
Sleep(250)
fixtureDiagnostic := MakeFaceitButtonDiagnostic()
fixtureDiagnostic.helper := FaceitIntegrity(DllCall("GetCurrentProcessId", "uint"))
fixtureSelectedButton := FindVisibleControl(fixtureRoot, fixtureAutomation, "CAFEDIAG", 50000, true, false, 0, fixtureDiagnostic)
if !fixtureSelectedButton || fixtureDiagnostic.visible != 2 || fixtureDiagnostic.enabled != 1
    ExitApp(94)
ComCall(16, fixtureSelectedButton, "int", 10000, "ptr*", &fixturePattern := 0)
if fixturePattern {
    fixtureDiagnostic.invoke := 1
    ObjRelease(fixturePattern)
}
guiFixture.Destroy()
"@
    }
    $fixture+=@"

EmitFaceitButtonDiagnostic(fixtureDiagnostic, 123)
ExitApp(0)
"@
    $path=Join-Path $root 'fixture.ahk'
    [IO.File]::WriteAllText($path,$fixture,[Text.UTF8Encoding]::new($false))
    $si=[Diagnostics.ProcessStartInfo]::new();$si.FileName=$RuntimePath;$si.Arguments='/ErrorStdOut "'+$path+'"'
    $si.UseShellExecute=$false;$si.CreateNoWindow=$true;$si.RedirectStandardOutput=$true;$si.RedirectStandardError=$true
    $null=$si.EnvironmentVariables.Remove('CAFE_LOGFC_HOST_PID')
    $worker=[Diagnostics.Process]::Start($si)
    try{
        $stdout=$worker.StandardOutput.ReadToEndAsync();$stderr=$worker.StandardError.ReadToEndAsync()
        if(-not $worker.WaitForExit(10000)){$worker.Kill();throw 'Native diagnostic fixture timed out.'}
        if($worker.ExitCode -ne 0 -or $stderr.Result){throw ('Native diagnostic fixture failed with exit '+$worker.ExitCode)}
        $line=Read-FaceitButtonDiagnostic $stdout.Result
        Assert-True ($line -match 'helper=(?:low|medium|high|system)' -and $line -match 'elapsed_ms=123') 'Native diagnostic record did not pass closed parser.'
        if($RunDisposableUia){Assert-True ($line -match 'visible=2 enabled=1') 'Actual disposable UIA count mismatch.'}
        Write-Output 'PASS: native AHK integrity and diagnostic emission; optional disposable UIA fixture.'
    }finally{$worker.Dispose()}
}finally{
    $env:LOCALAPPDATA=$originalLocal
    $resolved=[IO.Path]::GetFullPath($root)
    if($resolved.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()),[StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $resolved)){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
