#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$dir=Join-Path $base ('CafeStarterFirstUseAuthority-'+[guid]::NewGuid().ToString('N'))
$held=[Collections.Generic.List[IO.FileStream]]::new()
function Assert([bool]$Ok,[string]$Label){if(-not $Ok){throw $Label}}
try{
    $managed=Join-Path $dir 'Managed';$remote=Join-Path $dir 'HomeRemote';$slot=Join-Path $dir 'slot'
    foreach($p in @($managed,$remote,$slot)){$null=[IO.Directory]::CreateDirectory($p)}
    [IO.File]::WriteAllText((Join-Path $dir 'DeviceSettings.json'),'{"Environment":"HomePC"}')
    [IO.File]::WriteAllText((Join-Path $remote 'Device.json'),'inert opaque fixture')
    $agent=Join-Path $slot 'HomeRemote.ps1';$launcher=Join-Path $slot 'cafe.bat'
    foreach($p in @($agent,$launcher)){[IO.File]::WriteAllText($p,'inert fixture');$held.Add([IO.FileStream]::new($p,'Open','Read','Read'))}
    $handoff=[IO.FileStream]::new((Join-Path $managed 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $record=@{owner=$owner;controller=('a'*64)}
    $state=@{Route=$true}
    $boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';HandoffLock=$handoff;Record=$record;StillOwnsRoute={$state.Route}.GetNewClosure()
        Slot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Home';AgentPath=$agent;LauncherPath=$launcher;Handles=$held.AsReadOnly()}}
    $sign=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
    # Exercise the actual frozen-style local entry's early refusal. Test mode
    # forbids live diagnostic writes; capture only bounded information records.
    $previousTest=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        $out=@(& $sign {Invoke-CafeManagedStarterFirstUseSettings $null $null -PreparePilot} 6>&1)
        Assert (@($out|Where-Object {$_ -is [string] -and $_ -ceq 'NotAuthorized'}).Count -eq 1) 'Early first-use refusal changed.'
        Assert (@($out|Where-Object {$_ -is [Management.Automation.InformationRecord] -and $_.MessageData -match 'StarterPreparePilot BootGate NotAuthorized$'}).Count -eq 1) 'Early refusal missing fixed diagnostic.'
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$previousTest}
    # Capture before nested imports, as production does. Do not show any native dialog.
    $startup=& $sign {$ExecutionContext.InvokeCommand.GetCommand('Get-CafeHomeStartupPreferenceFromBoot',[Management.Automation.CommandTypes]::Function)}
    $stage=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
    $activation=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterActivation.psm1') -PassThru -DisableNameChecking
    $diagnostic=@{Reason='NotChecked';Failure=$null}
    $gate=& $sign {param($s,$m,$b,$c,$r,$p,$d) New-CafeStarterFirstUseAuthorityGate $s $m $b $c $r $p $d} $startup $stage $boot @{Root=$managed} $record (Join-Path $managed 'HomeStarter') $diagnostic
    # An actual native guard may refuse if CI shell is elevated or gaming.
    # Compare the same held authority called directly, require no false positive.
    $reference=& $stage {param($b,$c,$r) Test-CafeStarterSeedAuthority $b $c $r} $boot @{Root=$managed} $record
    $got=& $gate
    Assert ($got -is [bool] -and $got -eq $reference) 'Captured authority closure differs from direct native guard.'
    if($reference){Assert ($diagnostic.Reason -ceq 'Ready') 'Ready reason absent.'}
    else{Assert ($diagnostic.Reason -cin @('BootLeaseRejected','HeldRuntimeRejected','OwnerRejected','DesktopNotIdle','HomeModeRejected','SeedNotVacantOrBound')) 'Native refusal was swallowed or converted into error.'}
    $state.Route=$false
    Assert ((& $gate) -eq $false -and $diagnostic.Reason -ceq 'StartupPreferenceChanged') 'Lost owner route did not close the captured gate.'
    $state.Route=$true
    [IO.File]::WriteAllText((Join-Path $remote 'UnpairPending'),'inert unpair blocker')
    Assert ((& $gate) -eq $false -and (-not $reference -or $diagnostic.Reason -ceq 'SeedNotVacantOrBound')) 'Unpair marker did not block authority.'
    # A bad closure cannot make a true-looking nonboolean result pass.
    $bad=New-Module -ScriptBlock {function Test-CafeStarterSeedAuthority {return @($false,$true)}}
    $badGate=& $sign {param($s,$m,$b,$c,$r,$p,$d) New-CafeStarterFirstUseAuthorityGate $s $m $b $c $r $p $d} $startup $bad $boot @{Root=$managed} $record (Join-Path $managed 'HomeStarter') $diagnostic
    Assert ((& $badGate) -eq $false -and $diagnostic.Reason -ceq 'SeedAuthorityRejected') 'Nonboolean closure result authorized.'
    'PASS: native first-use authority captured across actual nested module imports; direct guard agreed (ready='+$reference+'); lost route/unpair/nonboolean refused. No modal, startup or pairing changed.'
}finally{
    foreach($file in $held){$file.Dispose()}
    if(Get-Variable handoff -ErrorAction SilentlyContinue){if($handoff){$handoff.Dispose()}}
    if([IO.Directory]::Exists($dir) -and [IO.Path]::GetDirectoryName($dir) -ieq $base -and [IO.Path]::GetFileName($dir) -cmatch '\ACafeStarterFirstUseAuthority-[a-f0-9]{32}\z'){
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
}
