#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopShortcutRoute.psm1') -PassThru -Force

& $module {
    function Assert-Route([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
    function Assert-RouteRefused([scriptblock]$Check,[string]$Message){
        $refused=$false
        try{$null=& $Check}catch{$refused=$true}
        Assert-Route $refused $Message
    }
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $fixtureName='CafeHomeDesktopRoute-'+[guid]::NewGuid().ToString('N')
    $base=Join-Path $temp $fixtureName
    $desktop=Join-Path $base 'Desktop fixture'
    $entry=Join-Path $base ('Home '+[char]0x03BB+'\Management\entry')
    $link=Join-Path $desktop 'Cafe.lnk'
    $target=Join-Path $entry 'CafeManagedUpdateHost.exe'
    try{
        $null=[IO.Directory]::CreateDirectory($desktop)
        $null=[IO.Directory]::CreateDirectory($entry)
        # Harmless stub bytes are never executed. Windows only decodes the link.
        [IO.File]::WriteAllBytes($target,[byte[]](10,20,30))
        $policy=@{Target=$target;Link=$link;Root=$base;ControllerSha256=(Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant()}
        $read={Invoke-CafeHomeDesktopShortcutOperation $policy Read $null $null}
        $plan={param($before) Invoke-CafeHomeDesktopShortcutOperation $policy Plan $before $null}
        $change={param($from,$to) Invoke-CafeHomeDesktopShortcutOperation $policy Change $from $to}
        Assert-Route ($null -eq (& $read)) 'Absent Desktop entry stays absent during reads.'
        $snapshot=& $plan $null
        Assert-Route ($snapshot -ceq (& $plan $null) -and $null -eq (& $read)) 'Planning is deterministic and does not create the link.'
        Assert-Route (& $change $null $snapshot) 'Publish the exact planned shortcut.'
        Assert-Route ((& $read) -ceq $snapshot) 'Native read-back must match the plan exactly.'
        Assert-Route ([CafeLauncher.ManagedHome.DesktopLinkFile]::Matches($link,$target)) (
            'Windows Shell did not decode exact Unicode target, cwd, switch and description.')

        $held=[IO.FileStream]::new($link,'Open','Read','Read')
        try{Assert-Route (-not (& $change $snapshot $null)) 'An outside read lease that denies delete must defer rollback.'}
        finally{$held.Dispose()}
        Assert-Route ((& $read) -ceq $snapshot) 'Deferred rollback cannot alter the shortcut.'
        Assert-Route (-not (& $change $null $snapshot)) 'Cannot replace even a matching existing shortcut.'
        Assert-RouteRefused {& $plan $snapshot} 'Preexisting shortcut is not owned by this transaction.'
        [IO.File]::WriteAllBytes($target,[byte[]](50,40))
        Assert-Route (& $change $snapshot $null) 'Exact rollback removes only the published shortcut, even with damaged controller.'
        Assert-Route ($null -eq (& $read)) 'Rollback verifies absence.'
        Assert-Route (-not (& $change $null $snapshot)) 'Tampered controller cannot publish.'
        Assert-RouteRefused {& $plan $null} 'A bad controller pin also blocks planning.'

        [IO.File]::WriteAllBytes($target,[byte[]](10,20,30))
        $foreign=[byte[]](4,5,6)
        [IO.File]::WriteAllBytes($link,$foreign)
        $arbitrary=[Convert]::ToBase64String($foreign)
        Assert-RouteRefused {& $plan $arbitrary} 'Another Cafe.lnk blocks planning, not overwritten.'
        Assert-Route (-not (& $change $null $snapshot)) 'Race from absent to existing refuses creation.'
        Assert-Route (-not (& $change $snapshot $null)) 'Rollback refuses another file under the same name.'
        Assert-Route (-not (& $change $arbitrary $null)) 'Forged journal does not authorize deleting an unrelated file.'
        Assert-Route ((& $read) -ceq $arbitrary) 'Foreign bytes are still exactly unchanged.'
        [IO.File]::Delete($link)
        Assert-Route (-not (& $change $null $arbitrary)) 'Forged journal does not authorize arbitrary shortcut bytes.'

        $proof=Get-CafeHomeDesktopProofPath $policy
        $proofBytes=[IO.File]::ReadAllBytes($proof)
        Assert-Route (& $change $null $snapshot) 'Can recover from an interrupted setup attempt and reuse the exact native route.'
        [IO.File]::WriteAllBytes($proof,[byte[]](65,66,67))
        Assert-Route (-not (& $change $snapshot $null)) 'A damaged local proof cannot authorize deletion.'
        Assert-Route ((& $read) -ceq $snapshot) 'Damaged proof leaves the user Desktop untouched.'
        [IO.File]::WriteAllBytes($proof,$proofBytes)
        Assert-Route (& $change $snapshot $null) 'Restore the matching proof to repair the interrupted setup.'

        # A hard link to otherwise exact bytes is not ours to remove.
        $other=Join-Path $base 'standalone-fixture.lnk'
        [IO.File]::WriteAllBytes($other,[Convert]::FromBase64String($snapshot))
        $null=New-Item -ItemType HardLink -Path $link -Target $other -ErrorAction Stop
        Assert-Route (-not (& $change $snapshot $null)) 'Do not delete an exact file with a second link.'
        Assert-Route ((& $read) -ceq $snapshot) 'The separate hard link remains intact.'
        [IO.File]::Delete($link)

        $junk=Join-Path $base 'unrelated'
        $null=[IO.Directory]::CreateDirectory($junk)
        $junction=Join-Path $base 'Redirected'
        $null=New-Item -ItemType Junction -Path $junction -Target $junk -ErrorAction Stop
        $redirect=@{Target=$target;Link=(Join-Path $junction 'Cafe.lnk');Root=$base;ControllerSha256=$policy.ControllerSha256}
        Assert-RouteRefused {Invoke-CafeHomeDesktopShortcutOperation $redirect Read $null $null} 'Redirected Desktop parent rejected.'
        Assert-Route (-not (Invoke-CafeHomeDesktopShortcutOperation $redirect Change $null $snapshot)) 'Redirect cannot publish.'
        Assert-Route (-not [IO.File]::Exists((Join-Path $junk 'Cafe.lnk'))) 'No file created through redirected Desktop.'
        [IO.Directory]::Delete($junction)
        Assert-Route (-not (Get-ChildItem -LiteralPath $desktop -Force)) 'No temporary shortcut was left behind.'
        Assert-Route (-not (Get-ChildItem -LiteralPath $base -Force -Filter '.setup-desktop-*')) 'No native proof staging files left behind.'
        Write-Output 'Home Desktop route: Windows Shell decode, exact publish/rollback, collision, pin and redirect fixtures passed.'
    }finally{
        $folder=Get-Item -LiteralPath $base -ErrorAction SilentlyContinue
        if($folder -and $folder.Parent.FullName.TrimEnd('\') -ieq $temp -and $folder.Name -ceq $fixtureName -and
           -not ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)){
            $junction=Join-Path $base 'Redirected'
            if([IO.Directory]::Exists($junction)){[IO.Directory]::Delete($junction)}
            Remove-Item -LiteralPath $folder.FullName -Recurse -Force
        }
    }
}

$testMode=$env:CAFE_LAUNCHER_TEST_MODE
try{
    $env:CAFE_LAUNCHER_TEST_MODE='1'
    $adapter=New-CafeManagedHomeDesktopShortcutRoute -PairedUserSid 'S-1-5-21-1-2-3-1001' -AuthenticatedControllerSha256 ('1'*64) -ExplicitConsent
    $blocked=$false
    try{$null=& $adapter.ReadRoute Desktop}catch{$blocked=$_.Exception.Message -like '*cannot access the real Home Desktop*'}
    if(-not $blocked){throw 'Test mode must block before accessing a Desktop shortcut.'}
}finally{$env:CAFE_LAUNCHER_TEST_MODE=$testMode}
