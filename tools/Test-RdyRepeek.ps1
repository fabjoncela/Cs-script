# Portable source and launcher-result contracts; not a live Chrome/UIA test.
$ErrorActionPreference='Stop'
$base=Split-Path -Parent $PSScriptRoot
$full=[IO.File]::ReadAllText((Join-Path $base 'cafe.bat'))
$source=($full -split '(?m)^# POWERSHELL_GUI\r?\n',2)[1]
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors -join "`n")}
$function=$ast.Find({param($n)
    $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Invoke-CafeWebRdyRepeek'
},$false)
if(-not $function){throw 'Missing Repeek web action.'}
. ([ScriptBlock]::Create($function.Extent.Text))
function Assert-True($Condition,[string]$Message){if(-not $Condition){throw $Message}}

$packed=[regex]::Match($source,"(?m)^    \`$packed='([A-Za-z0-9+/=]+)' # FACEIT_HELPER_GZIP_V1")
if(-not $packed.Success){throw 'Missing exact packed FACEIT helper.'}
$ms=[IO.MemoryStream]::new([Convert]::FromBase64String($packed.Groups[1].Value))
$gz=[IO.Compression.GZipStream]::new($ms,[IO.Compression.CompressionMode]::Decompress)
$reader=[IO.StreamReader]::new($gz,[Text.Encoding]::UTF8)
try{$ahk=$reader.ReadToEnd()}finally{$reader.Dispose();$gz.Dispose();$ms.Dispose()}
Assert-True ($ahk -ceq [IO.File]::ReadAllText((Join-Path $base 'faceit-helper/FaceitLogin.ahk'))) 'Packed helper source must equal reviewed canonical source.'
$install=([regex]::Match($ahk,'(?ms)^WaitForRepeekInstallation\(.*?(?=^OpenRepeekSettingsTab\()')).Value
$configure=([regex]::Match($ahk,'(?ms)^ConfigureRepeek\(.*?(?=^WatchWebLogfcHost\(\)\s*$)')).Value
$close=([regex]::Match($ahk,'(?ms)^CloseVerifiedRepeekSettingsTab\(.*?(?=^ConfigureRepeek\()')).Value
Assert-True ($install.Contains('"Remove from Chrome"')) 'Installation must be independently verified.'
Assert-True ($install -notmatch 'Send\("\{(?:Right|Enter)\}"\)') 'Install consent must be left to Chrome and the user.'
Assert-True ($configure -match 'enabled = 31\s*\{\s*installed := WaitForRepeekInstallation') 'Only the missing-extension branch should wait for installation.'
Assert-True ($configure -match 'return installed\s*\} else if enabled != 0\s*\{\s*return enabled\s*\}\s*openedSettings := OpenRepeekSettingsTab') 'A confirmed install must proceed to settings in the same run.'
Assert-True ($configure -notmatch 'Sleep\((?:350|700)\)') 'Toolbar and popup opens must not use the old fixed sleeps.'
Assert-True ($close -match '(?s)OwnsSelectedRepeekTab.+SameRepeekElement.+Send\("\^w"\).+RepeekTabStillPresent') 'Require owned tab/document before close and verify disappearance afterwards.'
Assert-True ($configure -match 'if openedSettings\s+return CloseVerifiedRepeekSettingsTab') 'Do not close a popup or a preexisting settings tab.'

$script:Stages=[Collections.Generic.List[string]]::new()
$script:Artefact=$PSCommandPath
function Test-FaceitAutomationEnabled {return $true}
function Get-ChromePath {return 'chrome.exe'}
function Get-FaceitPortableRuntimePath {return $script:Artefact}
function Get-FaceitLoginHelperPath {return 'FaceitLogin.ahk'}
function Start-CafeWebProgressStage {param($Name,$Detail);$script:Stages.Add($Detail)}
function Write-CafeWebProgress {param($Name,$Status,$Detail);$script:Stages.Add($Detail)}
function Complete-CafeWebProgressStage {param($Name,$Status,$Detail)}
function New-CafeWebProfileActionEnvelope {param($State,$Summary,$Steps);return @{State=$State;Summary=$Summary;Steps=$Steps}}
function Start-Process {
    param($FilePath,$ArgumentList,$WindowStyle,[switch]$PassThru)
    $stage=[regex]::Match($ArgumentList,'"([^"]+\.stage)"$').Groups[1].Value
    Assert-True ([bool]$stage) 'Expected one bounded helper and an install progress path.'
    $script:StagePath=$stage
    if($script:MockWait){[IO.File]::WriteAllText($stage,'waiting_for_chrome_approval')}
    $p=[pscustomobject]@{HasExited=$false;ExitCode=$script:MockCode;Polls=0;Wait=$script:MockWait}
    $p | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value {
        param($period)
        $this.Polls++
        $this.HasExited= -not $this.Wait -or $this.Polls -gt 1
        return $this.HasExited
    }
    $p | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
    return $p
}
foreach($test in @(
    @{Code=0;Wait=$false;State='COMPLETED';Text='No separate settings tab'},
    @{Code=41;Wait=$true;State='COMPLETED';Text='was closed'},
    @{Code=40;Wait=$false;State='COMPLETED';Text='could not be verified'},
    @{Code=37;Wait=$true;State='SKIPPED';Text='before the wait expired'}
)){
    $script:MockCode=$test.Code;$script:MockWait=$test.Wait;$script:Stages.Clear()
    $result=Invoke-CafeWebRdyRepeek
    Assert-True ($result.State -ceq $test.State -and $result.Summary.Contains($test.Text)) ('Incorrect web result: '+$result.Summary)
    Assert-True ($script:Stages.Count -eq $(if($test.Wait){2}else{1})) 'Report install progress only during install wait.'
    Assert-True (-not (Test-Path -LiteralPath $script:StagePath)) 'Remove temporary helper status on completion.'
}
'Repeek source and web result checks passed.'
