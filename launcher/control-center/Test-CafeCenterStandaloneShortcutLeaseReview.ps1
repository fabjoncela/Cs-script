#Requires -Version 5.1
# Real COM shortcut + exact native file identity handoff, disposable only.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $parent ('CafeCenterShortcutLeaseReview-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $root){throw 'Fresh fixture root required.'}
$null=[IO.Directory]::CreateDirectory($root)
if([IO.File]::GetAttributes($root) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected fixture root.'}
$holds=[Collections.Generic.List[IDisposable]]::new()
$shell=$null;$lnk=$null;$install=$null
function Check([bool]$ok,[string]$why){if(-not $ok){throw $why}}
try{
    $assembly=Add-Type -Path (Join-Path $PSScriptRoot 'native/StandaloneRemovalCore.cs') -ReferencedAssemblies System.Security.dll -PassThru
    $lease=@($assembly|Where-Object FullName -ceq 'CafeLauncher.CenterStandalone.ExactFileLease')
    Check ($lease.Count -eq 1) 'Exact shared lease type missing.'
    $flags=[Reflection.BindingFlags]'Static,NonPublic'
    $instance=[Reflection.BindingFlags]'Instance,NonPublic'
    function DirectoryLease([string]$p){$lease[0].GetMethod('Directory',$flags).Invoke($null,@($p))}
    function ReadLease([string]$p,[string]$sha){$lease[0].GetMethod('ReadProof',$flags).Invoke($null,@($p,$sha,[int]65536))}
    function DeleteLease([string]$p,[string]$id,[string]$sha){$lease[0].GetMethod('DeleteOriginalLink',$flags).Invoke($null,@($p,$id,$sha))}
    function Identity($f){$lease[0].GetProperty('Identity',$instance).GetValue($f,$null)}
    function Sha([string]$p){(Get-FileHash -LiteralPath $p).Hash.ToLowerInvariant()}
    # Full fixed native ancestor chain, held read-only/no-delete. The fixture
    # uses TEMP, never actual Programs or Center roots.
    $ancestors=@()
    for($d=$root;$d;$d=[IO.Path]::GetDirectoryName($d)){$ancestors+=@($d)}
    [Array]::Reverse($ancestors)
    foreach($d in $ancestors){$holds.Add((DirectoryLease $d))}
    $center=Join-Path $root 'ControlCenter';$programs=Join-Path $root 'Programs'
    $null=[IO.Directory]::CreateDirectory($center);$null=[IO.Directory]::CreateDirectory($programs)
    $holds.Add((DirectoryLease $center));$holds.Add((DirectoryLease $programs))
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes('# inert fixture; never executed')
    $hash=[Security.Cryptography.SHA256]::Create();try{$digest=[BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose()}
    $install=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
    $slot=& $install {param($d,$h) Get-CenterVersionTarget $d $h} $center $digest
    $slotDir=[IO.Path]::GetDirectoryName($slot)
    $null=[IO.Directory]::CreateDirectory($slotDir)
    $holds.Add((DirectoryLease (Join-Path $center 'Slots')));$holds.Add((DirectoryLease $slotDir))
    [IO.File]::WriteAllBytes($slot,$bytes);$holds.Add((ReadLease $slot $digest))
    $base=Join-Path $center 'CafeControlCenter.ps1'
    [IO.File]::WriteAllText($base,'shared base sentinel');$baseSha=Sha $base;$holds.Add((ReadLease $base $baseSha))
    $link=Join-Path $programs 'Cafe Control Center.lnk';$saved=Join-Path $programs 'OriginalHeldFixture.lnk'
    $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $argsText=& $install {param($p,$sha) New-CenterShortcutArguments $p $sha} $slot $digest
    $shell=New-Object -ComObject WScript.Shell
    $lnk=$shell.CreateShortcut($link)
    $lnk.TargetPath=$exe;$lnk.Arguments=$argsText;$lnk.WorkingDirectory=$center
    $lnk.Description='Cafe Control Center (verified)';$lnk.WindowStyle=1;$lnk.Hotkey='';$lnk.Save()
    [void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk);$lnk=$null
    function Metadata([string]$expected){& $install {param($s,$p,$t,$a,$d) Test-CenterShortcut $s $p $t $a $d} $shell $link $exe $expected $center}
    $linkSha=Sha $link
    $read=ReadLease $link $linkSha
    try{
        $id=Identity $read
        Check (Metadata $argsText) 'Real COM shortcut metadata rejected under native exact read lease.'
        Check (-not (Metadata ($argsText+' unexpected'))) 'Wrong shortcut metadata accepted.'
        $blocked=$false;try{[IO.File]::Move($link,$saved)}catch [IO.IOException]{$blocked=$true}catch [UnauthorizedAccessException]{$blocked=$true}
        Check $blocked 'Held original shortcut permitted name replacement.'
    }finally{$read.Dispose()}
    # Model the gap between COM/read and DELETE lease. Same bytes at the same
    # name are insufficient; the original volume/object identity is required.
    [IO.File]::Move($link,$saved);[IO.File]::Copy($saved,$link,$false)
    Check ((Sha $link) -ceq $linkSha) 'Fixture replacement differs in bytes.'
    $replacement=ReadLease $link $linkSha
    try{$replacementId=Identity $replacement;Check ($replacementId -cne $id) 'Fixture replacement reused original identity.'}finally{$replacement.Dispose()}
    $rejected=$false
    try{$delete=DeleteLease $link $id $linkSha;try{throw 'Same-byte foreign replacement admitted.'}finally{$delete.Dispose()}}
    catch {$e=$_.Exception;while($e -and $e -isnot [IO.InvalidDataException]){$e=$e.InnerException};if($e){$rejected=$true}else{throw}}
    Check ($rejected -and [IO.File]::Exists($link) -and [IO.File]::Exists($saved)) 'Original link identity fence failed.'
    # Only fixture-created replacement is removed here; then reselect its exact
    # original fixture object. No production shortcut or registry ever touched.
    $fixtureDelete=DeleteLease $link $replacementId $linkSha
    try{Check ([bool]$lease[0].GetMethod('MarkHeldDelete',$instance).Invoke($fixtureDelete,@())) 'Fixture replacement cleanup refused.'}finally{$fixtureDelete.Dispose()}
    [IO.File]::Move($saved,$link)
    $delete=DeleteLease $link $id $linkSha
    try{
        Check ([bool]$lease[0].GetMethod('MarkHeldDelete',$instance).Invoke($delete,@())) 'Exact original native link delete refused.'
        Check (-not [bool]$lease[0].GetMethod('MarkHeldDelete',$instance).Invoke($delete,@())) 'Repeated native delete admitted.'
    }finally{$delete.Dispose()}
    Check (-not [IO.File]::Exists($link)) 'Exact fixture shortcut not absent.'
    Check ((Sha $slot) -ceq $digest -and (Sha $base) -ceq $baseSha) 'Shared fixture slot/base changed.'
    'PASS: actual COM metadata held read, wrong args refused, same-byte replacement rejected, original native handle removed; shared bytes intact.'
}finally{
    if($lnk -and [Runtime.InteropServices.Marshal]::IsComObject($lnk)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk)}
    if($shell -and [Runtime.InteropServices.Marshal]::IsComObject($shell)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
    if($install){Remove-Module $install -ErrorAction SilentlyContinue}
    foreach($f in $holds){$f.Dispose()}
    # Retain random fixture-only scratch for runner cleanup; never recursive
    # delete by name after releasing ancestor handles.
}
