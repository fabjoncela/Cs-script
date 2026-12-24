#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$source=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$errors)
if($errors){throw 'HomeRemote syntax error'}
foreach($name in @('Test-HomeManagedEnrollmentGuard','Test-HomeLegacyCleanupTask','Test-HomeSettingsManagedLifecycle','Get-HomeManagedLifecycleGuidance','Start-HomeAgent','Disable-HomeRemote')){
    $def=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $def){throw "Missing $name"}
    . ([scriptblock]::Create($def.Extent.Text))
}
$rootFixture=Join-Path ([IO.Path]::GetTempPath()) ('CafeLifecycleFence-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($rootFixture)
try{
    if(Test-HomeManagedEnrollmentGuard $rootFixture){throw 'Empty portable root classified managed'}
    foreach($leaf in @('github-home-active.v1','github-home-signin-recovery.v1','github-home-handoff.pending',
        'github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','migration.json','home-clean-enrolled.bin')){
        $path=Join-Path $rootFixture $leaf
        [IO.File]::WriteAllText($path,'opaque fixture marker')
        if(-not(Test-HomeManagedEnrollmentGuard $rootFixture)){throw ('Marker ignored: '+$leaf)}
        [IO.File]::Delete($path)
    }
    # No actual machine paths, registry, task or pairing operations below.
    $script:fixtureManaged=$true;$script:registryCalls=0;$script:taskCalls=0;$script:modeCalls=0;$script:queryCalls=0;$script:fixtureNative=$false
    function Test-HomeManagedEnrollmentGuard {return $script:fixtureManaged}
    function Test-HomeMode {$script:modeCalls++;return $false}
    function Remove-ItemProperty {$script:registryCalls++}
    function Unregister-ScheduledTask {$script:taskCalls++}
    function Get-ScheduledTask {$script:queryCalls++;if($script:fixtureNative){return @{Actions=@(@{Execute='fixture-native'})}};return @{Actions=@(@{Execute=$psExe;Arguments='fixture-exact'});Principal=@{UserId='fixture-owner'}}}
    function Get-HomeStartupAccount {return @{Name='fixture-owner'}}
    function Test-HomeStartupTaskOwner($o,$a){return ($o -ceq $a.Name)}
    function Get-HomeAgentTaskIdentity($a){if($a -ceq 'fixture-exact'){return @{Digest=('a'*64)}}}
    function Test-Path {return $false}
    $runKey='fixture';$runName='fixture';$configPath='fixture';$revokePending='fixture';$psExe='fixture-powershell'
    if((Start-HomeAgent -EnableSignIn) -cne 'managed_requires_verified_start'){throw 'Managed Start reached legacy route'}
    if(Disable-HomeRemote -or $script:registryCalls -or $script:taskCalls -or $script:modeCalls){throw 'Managed disable/start reached legacy side effects'}
    if(-not(Test-HomeSettingsManagedLifecycle $null) -or
       (Get-HomeManagedLifecycleGuidance Start) -notmatch 'Control Center' -or
       (Get-HomeManagedLifecycleGuidance Unpair) -notmatch 'Nothing was changed'){throw 'Managed status not truthful'}
    $script:fixtureManaged=$false
    if(Test-HomeSettingsManagedLifecycle $null){throw 'Legacy Settings route unexpectedly blocked'}
    $script:fixtureNative=$true
    if(Disable-HomeRemote -or $script:taskCalls -or $script:registryCalls){throw 'Unrecognized native task deleted without receipt'}
    $script:fixtureNative=$false
    $threw=$false
    try{$null=Start-HomeAgent -EnableSignIn}catch{if($_.Exception.Message -eq 'Home PC has not been paired.'){$threw=$true}else{throw}}
    if(-not $threw -or $script:modeCalls -ne 1){throw 'Ordinary legacy Start preflight changed'}
    if(-not(Disable-HomeRemote) -or $script:registryCalls -ne 1 -or $script:taskCalls -ne 1){throw 'Ordinary legacy cleanup unexpectedly blocked'}
    'PASS: exact managed/recovery markers and guarded Start/Disable avoid legacy registry/task/pairing operations; ordinary legacy preflight and orphan cleanup remain available. No live calls.'
}finally{
    $full=[IO.Path]::GetFullPath($rootFixture);$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -cmatch '\ACafeLifecycleFence-[a-f0-9]{32}\z'){[IO.Directory]::Delete($full,$true)}
}