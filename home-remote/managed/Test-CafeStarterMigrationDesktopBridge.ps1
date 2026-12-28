#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeStarterBridge-'+[guid]::NewGuid().ToString('N'))
$managed=Join-Path $root 'Managed';$entry=Join-Path $managed 'entry';$null=[IO.Directory]::CreateDirectory($entry)
$launcher=Join-Path $managed 'cafe.bat';$lease=Join-Path $managed 'desktop-session.lock';$controller=Join-Path $entry 'CafeManagedUpdateHost.exe'
$h=$null;$desktop=$null
try{
    [IO.File]::WriteAllText($launcher,'inert launcher; never executed')
    [IO.File]::WriteAllText($controller,'inert controller; never executed')
    $digest=(Get-FileHash -LiteralPath $controller).Hash.ToLowerInvariant()
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;$pair='c'*64
    $h=[IO.FileStream]::new($launcher,'Open','Read','Read');$desktop=[IO.FileStream]::new($lease,'CreateNew','ReadWrite','None')
    $payload={
        $ErrorActionPreference='Stop'
        if(-not(Test-CafeGitHubHomeSettingsLaunch)){throw 'Fixture desktop gate unavailable.'}
        $bridge=Open-CafeGitHubHomeStarterMigrationController
        if(-not $bridge){throw 'Exact held migration controller unavailable.'}
        try{
            if($bridge.Controller -cne $global:CafeVerifiedDesktopContext.MigrationControllerDigest -or $bridge.PairTag -cne ('c'*64) -or -not $bridge.Held.CanRead -or $bridge.Held.CanWrite){throw 'Controller bridge mismatch.'}
            $blocked=$false;try{$other=[IO.FileStream]::new($bridge.Held.Name,'Open','ReadWrite','None');$other.Dispose()}catch [IO.IOException]{$blocked=$true};if(-not $blocked){throw 'Controller not held against replacement.'}
        }finally{$bridge.Held.Dispose()}
    }.ToString()
    $result=& $module {param($p,$h,$l,$d,$f,$o,$c,$pair) Invoke-CafeVerifiedDesktopRunspace $p $h $l $d $f @{PairTag=$pair;Origin='inert'} -UpdateOwner $o -MigrationControllerDigest $c} $payload $h $launcher $desktop $lease $owner $digest $pair
    if($result -cne 'Closed'){throw 'Exact fixture bridge did not close.'}
    $deny='if(Open-CafeGitHubHomeStarterMigrationController){throw ''Unexpected migration controller.''}'
    foreach($wrong in @(('0'*64),'')){
        $result=& $module {param($p,$h,$l,$d,$f,$o,$c,$pair) Invoke-CafeVerifiedDesktopRunspace $p $h $l $d $f @{PairTag=$pair;Origin='inert'} -UpdateOwner $o -MigrationControllerDigest $c} $deny $h $launcher $desktop $lease $owner $wrong $pair
        if($result -cne 'Closed'){throw 'Invalid bridge refusal failed.'}
    }
    'PASS: exact real isolated STA desktop callback held current controller digest; changed or absent identity refused; no GUI or live setup.'
}finally{if($desktop){$desktop.Dispose()};if($h){$h.Dispose()};foreach($p in @($controller,$launcher,$lease)){[IO.File]::Delete($p)};foreach($d in @($entry,$managed,$root)){[IO.Directory]::Delete($d,$false)};Remove-Module $module -Force}
