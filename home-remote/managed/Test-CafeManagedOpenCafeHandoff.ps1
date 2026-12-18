
# Windows PowerShell 5.1. Disposable signed fixtures and mocked shim/CMD processes only.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedDesktop.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedOpenCafeHandoff.psm1') -Force -DisableNameChecking
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$name='Cafe-Managed-OpenCafe-'+[guid]::NewGuid().ToString('N')
$root=Join-Path $temp $name
$store=Join-Path $root 'store'
$runtime=Join-Path $store 'runtime'
$relay=Join-Path $runtime 'open-cafe'
$null=[IO.Directory]::CreateDirectory($runtime)
$utf8=[Text.UTF8Encoding]::new($false)
$private=Join-Path $root 'disposable-key.xml'
$public=Join-Path $store 'publisher-key.xml'
$rsa=[Security.Cryptography.RSACng]::new(2048)
try{[IO.File]::WriteAllText($private,$rsa.ToXmlString($true));[IO.File]::WriteAllText($public,$rsa.ToXmlString($false))}
finally{$rsa.Dispose()}
$script:fixtureStore=$store
$script:shimProcesses=0
$script:guiProcesses=0
$script:lastNonce=''
$script:lastShimStatus=''
$script:fixtureCase='ok'
$script:lastChildId=8765
$lease=$null
function Assert-Equal($Actual,$Expected,[string]$Message){
    if($Actual -cne $Expected){throw ($Message+' expected='+$Expected+' actual='+$Actual)}
}
function Invoke-FixtureShim([string]$Nonce,[long]$ChildStarted) {
    Invoke-CafeManagedOpenCafeShim -Root $script:fixtureStore -Nonce $Nonce -ShimPid $script:lastChildId -ShimStartedUtcTicks $ChildStarted -IsParent {
        param($Offer)
        return ($script:fixtureCase -cne 'foreign-parent' -and $Offer.agentPid -eq $PID)
    } -StartVerified {
        param($Command)
        Assert-Equal (Test-CafeManagedDesktopSessionIdle -Root $script:fixtureStore) $false 'Managed session lease was not held during process start.'
        $competing=Enter-CafeManagedActivityFence -Root $script:fixtureStore
        if($competing){$competing.Dispose();throw 'An update acquired the activity fence during startup.'}
        Assert-Equal ($Command.EnvironmentVariables['CAFE_MANAGED_LAUNCH']) '1' 'Bridge did not reuse the Desktop managed launch plan.'
        Assert-Equal ($Command.Arguments.EndsWith('\cafe.bat""')) $true 'Bridge tried a different target.'
        $script:guiProcesses++
        if($script:fixtureCase -ceq 'unknown-start'){throw 'Simulated process start ambiguity.'}
        return [IO.MemoryStream]::new()
    } -WaitForExit {
        param($MockProcess)
        Assert-Equal (Test-CafeManagedDesktopSessionIdle -Root $script:fixtureStore) $false 'Desktop is not protected through its lifetime.'
        return ($script:fixtureCase -cne 'unknown-exit')
    }
}
$start={
    param($Nonce)
    $script:shimProcesses++
    $script:lastNonce=$Nonce
    $stamp=[DateTime]::UtcNow.Ticks
    if($script:fixtureCase -cnotin @('late','wrong-ack')){
        $script:lastShimStatus=Invoke-FixtureShim $Nonce $stamp
    }elseif($script:fixtureCase -ceq 'wrong-ack'){
        $wrong=[ordered]@{schema=1;nonce=$Nonce;version=$script:selectedVersion;shimPid=9999;shimStarted=$stamp;
                           acceptedAt=[DateTime]::UtcNow.Ticks;processAccepted=$true}
        [IO.File]::WriteAllText((Join-Path $script:fixtureStore ('runtime\open-cafe\ack-'+$Nonce+'.json')),
            (ConvertTo-Json -InputObject $wrong -Compress))
    }
    return [pscustomobject]@{Process=[IO.MemoryStream]::new();ProcessId=$script:lastChildId;ProcessStartedUtcTicks=$stamp}
}
try{
    $repo=Join-Path $PSScriptRoot '../..'
    $tokens=$null;$errors=$null
    $agentAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'home-remote/HomeRemote.ps1'),[ref]$tokens,[ref]$errors)
    Assert-Equal $errors.Count 0 'Home Agent did not parse.'
    $null=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Start-CafeManagedOpenCafeHandoff.ps1'),[ref]$tokens,[ref]$errors)
    Assert-Equal $errors.Count 0 'Trusted handoff shim did not parse.'
    foreach($fn in @('Test-HomeManagedSafeItem','Get-HomeManagedFileDigest','Get-HomeManagedBootstrap','Get-HomeManagedOpenCafeBootstrap')){
        $definition=$agentAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $fn},$true)
        if(-not $definition){throw ('Missing agent verifier '+$fn)}
        . ([scriptblock]::Create($definition.Extent.Text))
    }
    $bootstrap=Join-Path $store 'bootstrap'
    $null=[IO.Directory]::CreateDirectory($bootstrap)
    foreach($file in @('CafeManagedCore.psm1','CafeManagedMigration.psm1','CafeManagedSupervisor.psm1','CafeManagedGitHub.psm1',
                        'CafeManagedDesktop.psm1','CafeManagedOpenCafeHandoff.psm1','Start-CafeManagedOpenCafeHandoff.ps1')){
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $bootstrap
    }
    Assert-Equal ([bool](Get-HomeManagedOpenCafeBootstrap $store)) $true 'The exact installed Desktop closure did not verify.'
    [IO.File]::AppendAllText((Join-Path $bootstrap 'Start-CafeManagedOpenCafeHandoff.ps1'),'# substituted')
    Assert-Equal ([bool](Get-HomeManagedOpenCafeBootstrap $store)) $false 'Substituted handoff shim was accepted.'
    Assert-Equal ([bool](Get-HomeManagedBootstrap $store)) $true 'Missing optional bridge should not disable the other trusted actions.'
    $package=Join-Path $root 'release'
    $manifest=& (Join-Path $PSScriptRoot 'Release-Package.ps1') -SourceDirectory $repo -OutputDirectory $package -SigningKeyPath $private -PublicKeyPath $public
    $bundle=@{Root=$store;ManifestPath=(Join-Path $package 'cafe-home-runtime.manifest.json');
             SignaturePath=(Join-Path $package 'cafe-home-runtime.manifest.sig');PackagePath=(Join-Path $package 'cafe-home-runtime.zip')}
    Assert-Equal ((Stage-CafeManagedRelease @bundle).Status) 'Staged' 'Signed fixture rejected.'
    $script:selectedVersion=$manifest.version
    Assert-Equal ((Switch-CafeManagedRelease -Root $store -Version $manifest.version -IdleCheck {$true}).Status) 'Activated' 'Fixture selection failed.'
    Assert-Equal ((Confirm-CafeManagedRelease -Root $store -Version $manifest.version).Status) 'Confirmed' 'Fixture confirmation failed.'
    $key=(Get-FileHash -LiteralPath $public -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText((Join-Path $store 'migration.json'),(ConvertTo-Json -InputObject ([ordered]@{schema=1;publisherKeySha256=$key}) -Compress),$utf8)
    $agentNonce='a'*64
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$agentStarted=$self.StartTime.ToUniversalTime().Ticks}finally{$self.Dispose()}
    [IO.File]::WriteAllText((Join-Path $runtime 'agent-launch.json'),(ConvertTo-Json -InputObject @{
        schema=1;nonce=$agentNonce;pid=$PID;processStartedUtcTicks=$agentStarted;buildVersion=$manifest.version;
        agentSha256=('b'*64)} -Compress),$utf8)
    $lease=Enter-CafeManagedActivityFence -Root $store
    if(-not $lease){throw 'Could not obtain shared activity fence.'}
    $data=@{Root=$store;ActivityFence=$lease;AgentNonce=$agentNonce;StartShim=$start;TimeoutMilliseconds=8000}
    Assert-Equal (Invoke-CafeManagedOpenCafe @data -JobId ('x'*32)) 'LaunchRequested' 'Bound startup acknowledgment rejected.'
    Assert-Equal $script:lastShimStatus 'Closed' 'Known clean exit became uncertain.'
    Assert-Equal $script:guiProcesses 1 'One job should open one GUI.'
    Assert-Equal (Invoke-CafeManagedOpenCafe @data -JobId ('x'*32)) 'DuplicateOrUnavailable' 'Replayed job accepted.'
    Assert-Equal $script:shimProcesses 1 'Duplicate spawned a second shim.'
    Assert-Equal (Test-CafeManagedDesktopSessionIdle -Root $store) $true 'A proven clean exit retained the guard.'

    $script:fixtureCase='late'
    $data.TimeoutMilliseconds=120
    Assert-Equal (Invoke-CafeManagedOpenCafe @data -JobId ('y'*32)) 'Unconfirmed' 'No ack was treated as launch success.'
    Assert-Equal (Invoke-FixtureShim $script:lastNonce ([DateTime]::UtcNow.Ticks)) 'NotReady' 'Late shim could start after cancel.'
    Assert-Equal $script:guiProcesses 1 'Late shim launched a GUI.'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $relay ('canceled-'+$script:lastNonce+'.json'))) $true 'Timeout did not atomically cancel an unclaimed offer.'

    $script:fixtureCase='wrong-ack'
    Assert-Equal (Invoke-CafeManagedOpenCafe @data -JobId ('q'*32)) 'Unconfirmed' 'Foreign PID acknowledgment accepted.'
    $script:fixtureCase='foreign-parent'
    $data.TimeoutMilliseconds=500
    Assert-Equal (Invoke-CafeManagedOpenCafe @data -JobId ('p'*32)) 'Unconfirmed' 'Wrong parent acknowledgment accepted.'
    Assert-Equal $script:guiProcesses 1 'Wrong owner spawned a GUI.'

    $script:fixtureCase='unknown-start'
    $data.TimeoutMilliseconds=1000
    Assert-Equal (Invoke-CafeManagedOpenCafe @data -JobId ('z'*32)) 'Unconfirmed' 'Ambiguous process startup was reported as success.'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $relay ('claimed-'+$script:lastNonce+'.json'))) $true 'Claimed offer was lost after timeout.'
    Assert-Equal (Test-CafeManagedDesktopSessionIdle -Root $store) $false 'Ambiguous claimed process released the durable guard.'
    Assert-Equal (Invoke-CafeManagedOpenCafe @data -JobId ('z'*32)) 'DuplicateOrUnavailable' 'Uncertain claimed job was replayed.'
    $numberOfShims=$script:shimProcesses
    Assert-Equal (Invoke-CafeManagedOpenCafe @data -JobId ('n'*32)) 'NotReady' 'New job ignored an ambiguous prior handoff.'
    Assert-Equal $script:shimProcesses $numberOfShims 'Uncertain desktop caused a second shim to spawn.'
    $lease.Dispose();$lease=$null
    Assert-Equal (Test-CafeManagedDesktopSessionIdle -Root $store) $false 'Updater could pass idle without affirmative process-exit proof.'
    'PASS: same Desktop launch, bound acknowledgment, claim/cancel race, no replay, and durable uncertain-session fence.'
}finally{
    if($lease){$lease.Dispose()}
    $target=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($target -and $target.Name -ceq $name -and $target.Parent.FullName.TrimEnd('\','/') -ieq $temp -and
       ($target.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $target.FullName -Recurse -Force
    }
}
