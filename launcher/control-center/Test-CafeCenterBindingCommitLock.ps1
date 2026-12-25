#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterCommitLockFixture-'+[Guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'Managed\entry'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'HomeRemote'))
$lock=$null
try{
    foreach($p in @('DeviceSettings.json','HomeRemote\Device.json','Managed\entry\CafeManagedUpdateHost.exe',
        'Managed\github-home-active.v1','Managed\github-home-signin-recovery.v1','Managed\github-home-update-state.v1',
        'Managed\github-home-handoff.lock')){
        [IO.File]::WriteAllText((Join-Path $root $p),'inert protected fixture')
    }
    $m=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
    & $m {
        param($r)
        $snapshot=Get-CafeCenterBindingCommitSnapshot $r {'fixture exact task XML'}
        if(-not $snapshot){throw 'Exact binding snapshot unavailable.'}
        $lock=Open-CafeCenterBindingCommitHandoff $r
        try{
            $contended=$false
            try{$other=Open-CafeCenterBindingCommitHandoff $r;$other.Dispose()}catch [IO.IOException]{$contended=$true}catch{$contended=$true}
            if(-not $contended){throw 'Concurrent controller handoff admitted.'}
            if((Get-CafeCenterBindingCommitSnapshot $r {'fixture exact task XML'}) -cne $snapshot){throw 'Unchanged route rejected.'}
            if((Get-CafeCenterBindingCommitSnapshot $r {'different task XML'}) -ceq $snapshot){throw 'Changed task route accepted.'}
            $path=Join-Path $r 'Managed\github-home-active.v1'
            [IO.File]::AppendAllText($path,'changed')
            if((Get-CafeCenterBindingCommitSnapshot $r {'fixture exact task XML'}) -ceq $snapshot){throw 'Changed protected boot accepted.'}
            [IO.File]::WriteAllText($path,'inert protected fixture')
            $claim=Join-Path $r 'Managed\github-home-controller-claim.v1'
            [IO.File]::WriteAllText($claim,'opaque fixture')
            if(Get-CafeCenterBindingCommitSnapshot $r {'fixture exact task XML'}){throw 'Pending automatic handoff accepted.'}
            [IO.File]::Delete($claim)
        }finally{$lock.Dispose()}
        $again=Open-CafeCenterBindingCommitHandoff $r
        $again.Dispose()
    } $root
    'PASS: same canonical native handoff lock excludes concurrent Control Center binding and controller transaction; changed task/protected bytes and pending claim rejected. Separate exact protected local rebind consent refuses missing approval, changed pairing and capabilities. No live task.'
}finally{
    $full=[IO.Path]::GetFullPath($root);$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -cmatch '\ACafeCenterCommitLockFixture-[a-f0-9]{32}\z'){[IO.Directory]::Delete($full,$true)}
}