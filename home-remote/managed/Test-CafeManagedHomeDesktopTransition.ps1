#Requires -Version 5.1
# Native Windows fixture: actually executes only two harmless disposable payloads.
# Does not read pairing or inspect/write the current Desktop, task or user store.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
# A module's private scope may allow shadowing even though a caller's runspace
# marks HOME ReadOnly/AllScope. Do not let either route depend on that variation.
foreach($sourceFile in @('CafeManagedHomeDesktopTransition.psm1','CafeManagedTaskApply.psm1')){
    $tokens=$null;$errors=$null
    $tree=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $sourceFile),[ref]$tokens,[ref]$errors)
    if($errors.Count -gt 0){throw ('Unexpected route syntax errors: '+$sourceFile)}
    $reserved=$tree.Find({
        param($node)
        $node -is [Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left -is [Management.Automation.Language.VariableExpressionAst] -and
        $node.Left.VariablePath.UserPath -ieq 'HOME'
    },$true)
    if($reserved){throw ('Reserved HOME assignment: '+$sourceFile)}
}

$bridge=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopTransition.psm1') -DisableNameChecking -PassThru -Force
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSetup.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking
$taskApply=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskApply.psm1') -DisableNameChecking -PassThru -Force
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeDesktopBridgeFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $name
$store=Join-Path $fixture 'Managed'
$source=Join-Path $fixture 'source'
$null=[IO.Directory]::CreateDirectory($store)
$null=[IO.Directory]::CreateDirectory((Join-Path $source 'home-remote'))
$legacy=Join-Path $fixture 'Cafe (2).bat'
$legacyFlag=Join-Path $fixture 'legacy-result.txt'
$managedFlag=Join-Path $fixture 'managed-result.txt'
$keyPath=Join-Path $store 'publisher-key.xml'
$signatureKey=Join-Path $fixture 'disposable-fixture-private.xml'
$one='2026.12.19.199'
$u=[Text.UTF8Encoding]::new($false)
$nl=[string][char]13+[char]10
function Assert-True($Condition,[string]$Message){if(-not $Condition){throw $Message}}
function ConvertTo-FixtureBytes([string]$Data){[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Data))}
function Invoke-BridgeFixture([scriptblock]$Eligible) {
    return (& $bridge {
        param($r,$old,$digest,$pin,$check)
        Invoke-CafeHomeDesktopBridgeAtRoot $r $old $digest $pin $check
    } $store $legacy $legacyHash $publisher $Eligible)
}
try{
    [IO.File]::WriteAllText($legacy,('@echo off'+$nl+'if not "%CAFE_MANAGED_LAUNCH%"=="1" exit /b 14'+$nl+'echo exact legacy>"'+$legacyFlag+'"'+$nl+'exit /b 0'+$nl),$u)
    $legacyHash=(Get-FileHash -LiteralPath $legacy).Hash.ToLowerInvariant()
    $key=[Security.Cryptography.RSA]::Create(2048)
    try{
        [IO.File]::WriteAllText($keyPath,$key.ToXmlString($false),$u)
        [IO.File]::WriteAllText($signatureKey,$key.ToXmlString($true),$u)
    }finally{$key.Dispose()}
    $publisher=(Get-FileHash -LiteralPath $keyPath).Hash.ToLowerInvariant()
    $agent=Join-Path $source 'home-remote\HomeRemote.ps1'
    [IO.File]::WriteAllText($agent,('# CAFE_MANAGED_AGENT_V1'+[char]10+'# CAFE_MANAGED_STOP_ACK_V1'+[char]10+'throw ''fixture agent must never start'''),$u)
    $agentDigest=(Get-FileHash -LiteralPath $agent).Hash.ToLowerInvariant()
    $body=@('@echo off','exit /b 20','# POWERSHELL_GUI',('# CAFE_RELEASE='+$one),'# CAFE_MANAGED_LAUNCH_V1','# CAFE_HOME_REMOTE_V1',
        'if($env:CAFE_MANAGED_LAUNCH -cne ''1''){exit 15}',
        ('[IO.File]::WriteAllText('''+$managedFlag.Replace("'","''")+''',''exact managed'')'),
        'function Get-CafeHomeRemotePackageHash {',("    return '"+$agentDigest+"'"),'}','') -join $nl
    [IO.File]::WriteAllText((Join-Path $source 'cafe.bat'),$body,$u)
    $out=Join-Path $fixture 'signed'
    $null=& (Join-Path $PSScriptRoot 'Release-Package.ps1') -SourceDirectory $source -OutputDirectory $out -SigningKeyPath $signatureKey -PublicKeyPath $keyPath
    $staged=Stage-CafeManagedRelease -Root $store -ManifestPath (Join-Path $out 'cafe-home-runtime.manifest.json') -SignaturePath (Join-Path $out 'cafe-home-runtime.manifest.sig') -PackagePath (Join-Path $out 'cafe-home-runtime.zip')
    Assert-True ($staged.Status -ceq 'Staged') 'Fixture signed launcher was not staged.'
    $pending=Switch-CafeManagedRelease -Root $store -Version $one -IdleCheck {$true}
    Assert-True ($pending.Status -ceq 'Activated') 'Fixture release was not selected.'
    $routes=@{Desktop=(ConvertTo-FixtureBytes 'old shortcut');SignIn=$null}
    $after=ConvertTo-FixtureBytes 'new transitional shortcut'
    $writer=@{
        ReadRoute={param($n) $routes[$n]}.GetNewClosure()
        PlanRoute={param($n,$old) if($n -ceq 'Desktop'){$after}}.GetNewClosure()
        CompareAndSetRoute={param($n,$expected,$next) if($routes[$n] -cne $expected){return $false};$routes[$n]=$next;return $true}.GetNewClosure()
    }
    $lease=Enter-CafeManagedActivityFence -Root $store
    try{
        Assert-True ((Publish-CafeManagedSetupRoutes -Root $store -Candidate $pending -Adapter $writer -ActivityFence $lease -ExplicitConsent) -ceq 'Prepared') 'Fixture routes could not prepare.'
        $busy=Invoke-BridgeFixture {$true}
        Assert-True ($busy.Status -ceq 'Busy' -and -not [IO.File]::Exists($legacyFlag)) 'Bridge launched while activity fence held.'
    }finally{$lease.Dispose()}
    $denied=Invoke-BridgeFixture {$false}
    Assert-True ($denied.Status -ceq 'NotEligible' -and -not [IO.File]::Exists($legacyFlag)) 'Bridge ignored owner guard.'
    $ran=Invoke-BridgeFixture {$true}
    Assert-True ($ran.Status -ceq 'Closed' -and $ran.Route -ceq 'Legacy' -and [IO.File]::ReadAllText($legacyFlag).Trim() -ceq 'exact legacy') ('Wrong precommit child: '+$ran.Status)
    Assert-True (-not [IO.File]::Exists($managedFlag)) 'Precommit ran the managed candidate.'
    [IO.File]::Delete($legacyFlag)
    $null=Confirm-CafeManagedRelease -Root $store -Version $one
    $marker=Join-Path $store 'migration.json'
    [IO.File]::WriteAllText($marker,('{"schema":1,"publisherKeySha256":"'+$publisher+'"}'),$u)
    $ran=Invoke-BridgeFixture {$true}
    Assert-True ($ran.Status -ceq 'Closed' -and $ran.Route -ceq 'Managed' -and [IO.File]::ReadAllText($managedFlag) -ceq 'exact managed') ('Wrong committed child: '+$ran.Status)
    [IO.File]::Delete($managedFlag)
    Assert-True (-not [IO.File]::Exists($legacyFlag)) 'Committed bridge ran legacy.'
    $homeBefore=$HOME
    $homeOptions=(Get-Variable HOME).Options
    Assert-True (($homeOptions -band [Management.Automation.ScopedItemOptions]::ReadOnly) -or
                 ($homeOptions -band [Management.Automation.ScopedItemOptions]::Constant)) 'Fixture requires the ordinary protected PowerShell HOME variable.'
    # Enter the real public Desktop guard where an ordinary interactive account
    # is available. Replace only route dispatch, before any live paths are read.
    $ownIdentity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $ownProcess=[Diagnostics.Process]::GetCurrentProcess()
    try{
        $ordinary=[Environment]::UserInteractive -and $ownProcess.SessionId -ne 0 -and
                  $ownIdentity.User.Value -cmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -and
                  -not ([Security.Principal.WindowsPrincipal]::new($ownIdentity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if($ordinary -and $env:CAFE_LAUNCHER_TEST_MODE -cne '1'){
            $actual=& $bridge {
                param($fixtureSid,$fixtureBat)
                $saved=(Get-Item Function:Invoke-CafeHomeDesktopBridgeAtRoot).ScriptBlock
                try{
                    function script:Invoke-CafeHomeDesktopBridgeAtRoot($r,$old,$d,$pin,$eligible){
                        # Never call the live eligibility closure or touch Windows routes.
                        return [pscustomobject]@{Status='FixtureReached';Root=$r}
                    }
                    Invoke-CafeManagedHomeDesktopBridge -OwnerSid $fixtureSid -LegacyLauncherPath $fixtureBat -LegacyLauncherSha256 ('a'*64) -PublisherKeySha256 ('b'*64)
                }finally{Set-Item Function:script:Invoke-CafeHomeDesktopBridgeAtRoot -Value $saved}
            } $ownIdentity.User.Value $legacy
            Assert-True ($actual.Status -ceq 'FixtureReached' -and $actual.Root -ieq (Join-Path $env:LOCALAPPDATA 'CafeLauncher\Managed')) 'Public Desktop bridge never reached the derived Cafe profile.'
        }
    }finally{$ownIdentity.Dispose();$ownProcess.Dispose()}

    # Exercise the real scheduled-task evidence reader with the signed scratch
    # release and inert pairing fixture. No registration/Task Scheduler API.
    $remoteProfile=Join-Path $fixture 'HomeRemote'
    $null=[IO.Directory]::CreateDirectory($remoteProfile)
    [IO.File]::WriteAllText((Join-Path $remoteProfile 'Device.json'),'{"fixture":"not credentials"}',$u)
    [IO.File]::WriteAllText((Join-Path $fixture 'DeviceSettings.json'),'{"Environment":"HomePC"}',$u)
    $taskEvidence=& $taskApply {param($r,$pin) Get-CafeManagedTaskEvidence $r $pin} $store $publisher
    Assert-True ($taskEvidence -ceq 'ApprovedHome') ('Signed Home fixture did not reach task eligibility: '+$taskEvidence)
    [IO.File]::WriteAllText((Join-Path $remoteProfile 'UnpairPending'),'pending',$u)
    $taskEvidence=& $taskApply {param($r,$pin) Get-CafeManagedTaskEvidence $r $pin} $store $publisher
    Assert-True ($taskEvidence -ceq 'Disabled') 'Pending unpair was ignored by native task evidence.'
    Assert-True ($HOME -ceq $homeBefore -and (Get-Variable HOME).Options -eq $homeOptions) 'The protected global PowerShell HOME variable changed.'

    [IO.File]::Delete($marker)
    $bad=Invoke-BridgeFixture {$true}
    Assert-True ($bad.Status -ceq 'RecoveryRequired' -and -not [IO.File]::Exists($legacyFlag) -and -not [IO.File]::Exists($managedFlag)) 'Bridge fell back after marker loss.'
    'PASS: native harmless legacy and managed bridge; held-fence, owner and missing-marker refusal. No live Windows routes touched.'
}finally{
    $owned=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($owned -and $owned.Name -ceq $name -and $owned.Parent.FullName.TrimEnd('\') -ieq $temp -and
       ($owned.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $owned.FullName -Recurse -Force
    }
}
