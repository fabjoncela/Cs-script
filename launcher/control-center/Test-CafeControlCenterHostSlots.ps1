#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
function Check($ok,[string]$message){if(-not $ok){throw $message}}
$repo=Join-Path $PSScriptRoot '../..'
$pattern='(?ms)^# BEGIN SHARED CONTROL CENTER HOST.*?^# END SHARED CONTROL CENTER HOST'
$bat=[regex]::Match([IO.File]::ReadAllText((Join-Path $repo 'cafe.bat')),$pattern).Value.Replace("`r`n","`n")
$agent=[regex]::Match([IO.File]::ReadAllText((Join-Path $repo 'home-remote/HomeRemote.ps1')),$pattern).Value
Check ($bat -ceq $agent) 'Shared host copies diverged.'
$old=@'
# BEGIN SHARED CONTROL CENTER HOST
function Open-CafePinnedControlCenter($Actions){
 $p=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'CafeLauncher\ControlCenter\CafeControlCenter.ps1'
 for($a=$p;$a;$a=[IO.Path]::GetDirectoryName($a)){
  if([IO.File]::GetAttributes($a) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected Control Center.'}
 }
 $f=[IO.File]::OpenRead($p)
 try{
  if($f.Length -lt 1 -or $f.Length -gt 128KB){throw 'Invalid Control Center size.'}
  $rd=[IO.StreamReader]::new($f,[Text.UTF8Encoding]::new($false,$true),$false)
  try{$s=$rd.ReadToEnd().Replace(([string][char]13+[char]10),[string][char]10)}finally{$rd.Dispose()}
 }finally{$f.Dispose()}
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$h=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
 if($h -cne 'c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103'){throw 'Unverified Control Center.'}
 & ([scriptblock]::Create($s)) -LocalActions $Actions
}
# END SHARED CONTROL CENTER HOST
'@
# Exact prior .18-compatible host source; only disposable profile and test digest replaced.
$newPin=[regex]::Match($bat,'(?m)^\x24k=''([a-f0-9]{64})''').Groups[1].Value
$oldPin='c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103'
Check ($newPin -cmatch '^[a-f0-9]{64}$' -and $newPin -cne $oldPin) 'Missing exact new host pin.'
$base=[Environment]::GetFolderPath('LocalApplicationData')
$name='CafeCenterHostFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $base $name
$root=Join-Path $fixture 'CafeLauncher'
$programs=Join-Path $fixture 'Programs'
$dir=Join-Path $root 'ControlCenter'
$null=[IO.Directory]::CreateDirectory($root);$null=[IO.Directory]::CreateDirectory($programs)
$m=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$utf=[Text.UTF8Encoding]::new($false)
$oldBytes=$utf.GetBytes("param(`$LocalActions)`nif(-not `$LocalActions.Fixture){throw 'Missing local action'}`n'OldFixtureHost'`n")
$newBytes=$utf.GetBytes("param(`$LocalActions)`nif(-not `$LocalActions.Fixture){throw 'Missing local action'}`n'NewFixtureHost'`n")
$oh=& $m {param($b) Get-CenterInstallDigest $b} $oldBytes
$nh=& $m {param($b) Get-CenterInstallDigest $b} $newBytes
function FixtureHost([string]$Source,[string]$OriginalPin,[string]$FixturePin,[string]$Local){
    $fixed=$Source.Replace("[Environment]::GetFolderPath('LocalApplicationData')",("'"+$Local.Replace("'","''")+"'")).Replace($OriginalPin,$FixturePin)
    return New-Module -ScriptBlock ([scriptblock]::Create($fixed))
}
function Invoke-Host($Module){& $Module {Open-CafePinnedControlCenter @{Fixture=$true}}}
function Assert-Refused($Module,[string]$Label){
    $rejected=$false;try{$null=Invoke-Host $Module}catch{$rejected=$true}
    Check $rejected $Label
}
$older=$null;$newer=$null;$foreign=$null;$junction=$null
try{
    $older=FixtureHost $old $oldPin $oh $fixture
    $newer=FixtureHost $bat $newPin $nh $fixture
    $oldEntry=Join-Path $dir 'CafeControlCenter.ps1'
    $slot=Join-Path $dir ("Slots\$nh\CafeControlCenter.ps1")
    Check ((& $m {param($r,$p,$b,$h) Install-CenterAt $r $p $b $h} $root $programs $oldBytes $oh) -ceq 'Installed') 'Fixture base not installed.'
    Check ((Invoke-Host $older) -ceq 'OldFixtureHost') 'Old host failed against exact base.'
    Assert-Refused $newer 'New host accepted incompatible old base.'
    Check ((& $m {param($r,$p,$b,$h,$o,$q) Switch-CenterAt $r $p $b $h $o $q} $root $programs $newBytes $nh $oldBytes $oh) -ceq 'Selected') 'Native slot/shortcut selection failed.'
    Check ((Invoke-Host $newer) -ceq 'NewFixtureHost') 'New host failed exact versioned slot.'
    Check ((Invoke-Host $older) -ceq 'OldFixtureHost' -and (Get-FileHash -LiteralPath $oldEntry).Hash.ToLowerInvariant() -ceq $oh) 'Old host/base lost following new selection.'
    Check ((& $m {param($r,$p,$b,$h,$o,$q) Switch-CenterAt $r $p $b $h $o $q} $root $programs $oldBytes $oh $newBytes $nh) -ceq 'Selected') 'Native standalone rollback failed.'
    Check ((Invoke-Host $older) -ceq 'OldFixtureHost' -and (Invoke-Host $newer) -ceq 'NewFixtureHost') 'Old embedded host rollback or new slot failed after standalone selection.'
    [IO.File]::WriteAllBytes($oldEntry,$newBytes)
    [IO.File]::AppendAllText($slot,'# tampered')
    Assert-Refused $newer 'Tampered present slot fell back to exact base.'
    [IO.File]::Delete($slot)
    Check ((Invoke-Host $newer) -ceq 'NewFixtureHost') 'Exact raw fallback failed with slot absent.'
    [IO.File]::WriteAllBytes($oldEntry,$utf.GetBytes($utf.GetString($newBytes).Replace("`n","`r`n")))
    Assert-Refused $newer 'CRLF-modified base accepted.'
    [IO.File]::WriteAllBytes($oldEntry,$newBytes)
    $slotDir=[IO.Path]::GetDirectoryName($slot)
    [IO.Directory]::Delete($slotDir,$false)
    $redirect=Join-Path $fixture 'RedirectFixture'
    $null=[IO.Directory]::CreateDirectory($redirect)
    $junction=$slotDir
    $null=New-Item -ItemType Junction -Path $junction -Target $redirect
    Assert-Refused $newer 'Redirected missing slot fell back to exact base.'
    [IO.Directory]::Delete($junction,$false);$junction=$null
    $foreign=FixtureHost $bat $newPin $nh ([IO.Path]::GetPathRoot($fixture))
    Assert-Refused $foreign 'Foreign profile path allowed.'
    'PASS: exact slot/raw fallback, frozen old host base after native selection/rollback, tamper and reparse refusal; no real UI or installed path touched.'
}finally{
    foreach($mod in @($older,$newer,$foreign)){if($mod){Remove-Module -ModuleInfo $mod -ErrorAction SilentlyContinue}}
    if($junction -and (Test-Path -LiteralPath $junction)){[IO.Directory]::Delete($junction,$false)}
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName -ieq $base -and $item.Name -ceq $name -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $fixture -Recurse -Force}
}
