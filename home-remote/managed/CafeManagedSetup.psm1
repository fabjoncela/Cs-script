#Requires -Version 5.1
# Read-only Settings preflight and offline-testable route journal. No Windows task or shortcut writer.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking -ErrorAction Stop
$script:RouteNames=@('Desktop','SignIn')
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Test-SetupBaseline([string]$Launcher,[string]$Agent) {
    $batHeader=@(Get-Content -LiteralPath $Launcher -TotalCount 32 -ErrorAction Stop)
    $agentHeader=@(Get-Content -LiteralPath $Agent -TotalCount 32 -ErrorAction Stop)
    return ($batHeader -ccontains '# CAFE_MANAGED_LAUNCH_V1' -and $agentHeader -ccontains '# CAFE_MANAGED_AGENT_V1')
}

function Test-CafeManagedSetupReadiness {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$LegacyLauncherPath,
        [Parameter(Mandatory)][string]$SourceLauncherPath,
        [Parameter(Mandatory)][string]$PublisherKeyPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][scriptblock]$IsEligible,
        [Parameter(Mandatory)][switch]$ExplicitConsent,
        [switch]$TestBuild
    )
    $version=$null
    $status='PreflightFailed'
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
    $ticket='CafeManagedPreflight-'+[guid]::NewGuid().ToString('N')
    $disposable=Join-Path $temp $ticket
    try{
        # Reuse pin, signature, non-downgrade, source path and caller consent rules in
        # an isolated store. A test adapter never grants a mutable activity lease.
        $hostFixture=@{
            IsEligible=$IsEligible;TryEnterFence={$null};IsIdle={$false};StartCandidate={throw 'Preflight cannot start a candidate.'}
            ReadCandidateHealth={throw 'Preflight does not probe a live agent.'};PrepareRoutes={throw 'Preflight cannot change a route.'}
            RestoreLegacy={throw 'Preflight cannot touch live startup state.'}
        }
        $parameters=@{Root=$disposable;LegacyLauncherPath=$LegacyLauncherPath;SourceLauncherPath=$SourceLauncherPath
            PublisherKeyPath=$PublisherKeyPath;PublisherKeySha256=$PublisherKeySha256;ReleaseDirectory=$ReleaseDirectory
            HostAdapter=$hostFixture;ExplicitConsent=$ExplicitConsent;TestBuild=$TestBuild}
        $preview=Invoke-CafeManagedMigration @parameters
        $status=$preview.Status
        $version=$preview.Version
        if($status -ceq 'DeferredBusy'){
            $dir=Join-Path (Join-Path $disposable 'versions') $version
            if(Test-SetupBaseline (Join-Path $dir 'cafe.bat') (Join-Path $dir 'HomeRemote.ps1')){
                $status='ReadyToPrepare'
            }else{$status='IncompatibleBaseline'}
        }
    }catch{$status='PreflightFailed'}
    finally{
        $item=Get-Item -LiteralPath $disposable -ErrorAction SilentlyContinue
        if($item -and $item.Name -ceq $ticket -and $item.Parent.FullName.TrimEnd('\','/') -ieq $temp -and
           ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
            try{Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop}
            catch{$status='PreflightCleanupFailed'}
        }
    }
    return [pscustomobject]@{Status=$status;Version=$version;Installed=$false}
}

function Assert-SetupPath([string]$Path,[bool]$Directory,[bool]$MayBeMissing=$false) {
    if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or
       [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Expected a fixed local setup path.'
    }
    $full=[IO.Path]::GetFullPath($Path).TrimEnd('\')
    for($cursor=$full;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
        try{$attributes=[IO.File]::GetAttributes($cursor)}
        catch [IO.FileNotFoundException]{if($MayBeMissing -and $cursor -ceq $full){continue};throw}
        if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($attributes -band [IO.FileAttributes]::Directory) -ne ($Directory -or $cursor -ine $full)){
            throw 'Invalid setup path.'
        }
    }
    return $full
}

function Test-SetupItemPresent([string]$Path) {
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
}

function Enter-SetupRouteLock([string]$Root) {
    $path=Assert-SetupPath (Join-Path $Root 'setup-routes.lock') $false $true
    return [IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
}

function Test-SetupBytes($Value) {
    if($null -eq $Value){return $true}
    if($Value -isnot [string] -or $Value.Length -lt 4 -or $Value.Length -gt 175000 -or
       $Value -cnotmatch '\A[A-Za-z0-9+/]+={0,2}\z'){return $false}
    try{return ([Convert]::ToBase64String([Convert]::FromBase64String($Value)) -ceq $Value)}
    catch{return $false}
}

function Assert-SetupRoutes($Entries) {
    if($Entries -isnot [array] -or $Entries.Count -ne 2){throw 'Invalid setup routes.'}
    for($i=0;$i -lt $script:RouteNames.Count;$i++){
        $entry=$Entries[$i]
        if($entry -isnot [pscustomobject] -or @($entry.PSObject.Properties.Name).Count -ne 3 -or
           'Name' -cnotin $entry.PSObject.Properties.Name -or 'Before' -cnotin $entry.PSObject.Properties.Name -or
           'After' -cnotin $entry.PSObject.Properties.Name -or $entry.Name -cne $script:RouteNames[$i] -or
           -not (Test-SetupBytes $entry.Before) -or -not (Test-SetupBytes $entry.After)){
            throw 'Invalid setup route record.'
        }
        if($entry.Name -ceq 'SignIn' -and (($null -eq $entry.Before) -ne ($null -eq $entry.After))){
            throw 'Setup cannot create or remove sign-in consent.'
        }
        if($entry.Name -ceq 'Desktop' -and $null -eq $entry.After){throw 'Setup must not remove the Cafe shortcut.'}
    }
}

function Write-SetupJournal([string]$Path,[string]$Version,$Entries) {
    $temp=$Path+'.'+[guid]::NewGuid().ToString('N')
    $created=$false
    try{
        $bytes=$script:Utf8.GetBytes((ConvertTo-Json -InputObject @{schema=1;version=$Version;routes=$Entries} -Depth 5 -Compress))
        $file=[IO.FileStream]::new($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $created=$true
        try{$file.Write($bytes,0,$bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
        [IO.File]::Move($temp,$Path)
        $created=$false
    }finally{if($created){[IO.File]::Delete($temp)}}
}

function Read-SetupJournal([string]$Path) {
    $path=Assert-SetupPath $Path $false
    $file=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if($file.Length -lt 1 -or $file.Length -gt 705000){throw 'Invalid setup journal size.'}
        $reader=[IO.StreamReader]::new($file,$script:Utf8,$false)
        try{
            $raw=$reader.ReadToEnd()
            # Snapshot strings are canonical Base64 with no colon; reject duplicate or
            # noncanonical JSON field names before PowerShell could collapse them.
            $expected=@{schema=1;version=1;routes=1;Name=2;Before=2;After=2}
            $seen=@{}
            foreach($field in [regex]::Matches($raw,'"(?:[^"\\]|\\.)*"\s*:')){
                $name=$field.Value.Substring(1,$field.Value.LastIndexOf('"')-1)
                if($name -cnotin $expected.Keys){throw 'Invalid route journal field.'}
                $seen[$name]=[int]$seen[$name]+1
            }
            foreach($name in $expected.Keys){if($seen[$name] -ne $expected[$name]){throw 'Invalid route journal field count.'}}
            $journal=$raw | ConvertFrom-Json -ErrorAction Stop
        }
        finally{$reader.Dispose()}
    }finally{$file.Dispose()}
    if($journal -isnot [pscustomobject] -or @($journal.PSObject.Properties.Name).Count -ne 3 -or
       ($journal.schema -isnot [int] -and $journal.schema -isnot [long]) -or $journal.schema -ne 1 -or $journal.version -isnot [string] -or
       $journal.version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){throw 'Invalid setup journal identifier.'}
    Assert-SetupRoutes $journal.routes
    return $journal
}

function Test-SetupActivityFence([string]$Root,[IO.FileStream]$ActivityFence) {
    try{
        $expected=Join-Path $Root 'activity.lock'
        if(-not $ActivityFence.CanWrite -or $ActivityFence.SafeFileHandle.IsClosed -or $ActivityFence.Name -ine $expected){return $false}
        $probe=Enter-CafeManagedActivityFence -Root $Root
        if($null -eq $probe){return $true}
        $probe.Dispose()
        return $false
    }catch{return $false}
}

function Assert-SetupRouteIO([hashtable]$Adapter) {
    if($Adapter.Count -ne 3){throw 'Invalid local route adapter.'}
    foreach($field in @('ReadRoute','CompareAndSetRoute','PlanRoute')){
        if($field -cnotin $Adapter.Keys -or $Adapter[$field] -isnot [scriptblock]){throw 'Invalid local route adapter.'}
    }
}

function Restore-SetupRoutes($Entries,[hashtable]$Adapter) {
    $ok=$true
    for($i=$Entries.Count-1;$i -ge 0;$i--){
        $item=$Entries[$i]
        if($item.Before -ceq $item.After){continue}
        try{
            $current=& $Adapter.ReadRoute $item.Name
            if(-not (Test-SetupBytes $current)){$ok=$false;continue}
            if($current -ceq $item.Before){continue}
            if($current -cne $item.After){$ok=$false;continue}
            $restored=& $Adapter.CompareAndSetRoute $item.Name $item.After $item.Before
            $observed=& $Adapter.ReadRoute $item.Name
            if($restored -isnot [bool] -or -not $restored -or -not (Test-SetupBytes $observed) -or $observed -cne $item.Before){$ok=$false}
        }catch{$ok=$false}
    }
    return $ok
}

function Publish-CafeManagedSetupRoutes {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][pscustomobject]$Candidate,
        [Parameter(Mandatory)][hashtable]$Adapter,
        [Parameter(Mandatory)][IO.FileStream]$ActivityFence,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    # For the trusted migration PrepareRoutes callback only. It must still hold the shared
    # activity fence, and the prepared bootstrap routes must resolve legacy until commit.
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAllowed'}
    $lock=$null
    $journalWritten=$false
    try{
        Assert-SetupRouteIO $Adapter
        $Root=Assert-SetupPath $Root $true
        if(-not (Test-SetupActivityFence $Root $ActivityFence)){return 'FenceRequired'}
        $lock=Enter-SetupRouteLock $Root
        $path=Assert-SetupPath (Join-Path $Root 'setup-routes.json') $false $true
        if(Test-Path -LiteralPath $path){return 'RecoveryRequired'}
        if(Test-SetupItemPresent (Join-Path $Root 'migration.json')){return 'NotAllowed'}
        $current=Get-CafeManagedCurrent -Root $Root
        if($current.Status -cne 'Active' -or $current.Confirmed -or $current.Version -cne $Candidate.Version -or
           $current.LauncherPath -cne $Candidate.LauncherPath -or $current.AgentPath -cne $Candidate.AgentPath -or
           -not (Test-SetupBaseline $current.LauncherPath $current.AgentPath)){return 'InvalidCandidate'}
        $entries=@(foreach($name in $script:RouteNames){
            $before=& $Adapter.ReadRoute $name
            if(-not (Test-SetupBytes $before)){throw 'Invalid local route snapshot.'}
            # A separate trusted local adapter builds the replacement bootstrap route;
            # signed release metadata, job fields, and browser URLs do not supply the target.
            $after=if($name -ceq 'SignIn' -and $null -eq $before){$null}else{& $Adapter.PlanRoute $name $before}
            [pscustomobject]@{Name=$name;Before=$before;After=$after}
        })
        Assert-SetupRoutes $entries
        Write-SetupJournal $path $current.Version $entries
        $journalWritten=$true
        foreach($item in $entries){
            if($item.Before -ceq $item.After){continue}
            $changed=& $Adapter.CompareAndSetRoute $item.Name $item.Before $item.After
            $observed=& $Adapter.ReadRoute $item.Name
            if($changed -isnot [bool] -or -not $changed -or -not (Test-SetupBytes $observed) -or $observed -cne $item.After){
                throw 'Local route changed during setup.'
            }
        }
        # Don't delete the journal yet: the migration marker has not committed.
        return 'Prepared'
    }catch{
        if($journalWritten){
            if(-not (Restore-SetupRoutes $entries $Adapter)){return 'RecoveryRequired'}
            try{[IO.File]::Delete($path)}catch{return 'RecoveryRequired'}
            return 'Restored'
        }
        return 'PrepareFailed'
    }finally{if($null -ne $lock){$lock.Dispose()}}
}

function Repair-CafeManagedSetupRoutes {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][hashtable]$Adapter,[Parameter(Mandatory)][IO.FileStream]$ActivityFence)
    # Called by RestoreLegacy or the trusted installer on explicit local recovery; no remote jobs.
    $lock=$null
    try{
        Assert-SetupRouteIO $Adapter
        $Root=Assert-SetupPath $Root $true
        if(-not (Test-SetupActivityFence $Root $ActivityFence)){return 'FenceRequired'}
        $lock=Enter-SetupRouteLock $Root
        $path=Assert-SetupPath (Join-Path $Root 'setup-routes.json') $false $true
        if(-not (Test-Path -LiteralPath $path)){return 'NoJournal'}
        $journal=Read-SetupJournal $path
        if(Test-SetupItemPresent (Join-Path $Root 'migration.json')){
            if(-not (Test-CafeManagedMigrationEnabled -Root $Root)){return 'RecoveryRequired'}
            # Never restore old routes over a committed migration. Only retire a
            # successful journal once both prepared route values are still exact.
            foreach($item in $journal.routes){
                $observed=& $Adapter.ReadRoute $item.Name
                if(-not (Test-SetupBytes $observed) -or $observed -cne $item.After){return 'RecoveryRequired'}
            }
            $result='Committed'
        }else{
            if(-not (Restore-SetupRoutes $journal.routes $Adapter)){return 'RecoveryRequired'}
            $result='Restored'
        }
        [IO.File]::Delete($path)
        return $result
    }catch{return 'RecoveryRequired'}
    finally{if($null -ne $lock){$lock.Dispose()}}
}


# Resolve a prepared Desktop route without invoking CMD, COM, a task, or a
# worker. The authenticated controller owns the passed local trust values.
function Get-CafeManagedHomeDesktopTransition {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,
          [Parameter(Mandatory)][string]$LegacyLauncherPath,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$LegacyLauncherSha256,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256,
          [Parameter(Mandatory)][scriptblock]$IsEligible)
    $lease=$null
    $legacy=$null
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return [pscustomobject]@{Status='NotEligible'}}
        $Root=Assert-SetupPath $Root $true
        $lease=Enter-CafeManagedActivityFence -Root $Root
        if(-not $lease){return [pscustomobject]@{Status='Busy'}}
        $authorized=& $IsEligible $Root
        if($authorized -isnot [bool] -or -not $authorized){return [pscustomobject]@{Status='NotEligible'}}
        $keyFile=Assert-SetupPath (Join-Path $Root 'publisher-key.xml') $false
        if((Get-FileHash -LiteralPath $keyFile -Algorithm SHA256).Hash.ToLowerInvariant() -cne $PublisherKeySha256){
            return [pscustomobject]@{Status='RecoveryRequired'}
        }

        $marker=Join-Path $Root 'migration.json'
        if(Test-SetupItemPresent $marker){
            if(-not (Test-CafeManagedMigrationEnabled -Root $Root)){return [pscustomobject]@{Status='RecoveryRequired'}}
            $pick=Get-CafeManagedLaunchSelection -Root $Root -RequireManaged
            if($pick.Status -cne 'Managed'){return [pscustomobject]@{Status='RecoveryRequired'}}
            # Caller must run the already verified native shortcut shim next.
            # It obtains the leases and rechecks exact signed current state.
            # Calling it here would recurse into activity.lock.
            return [pscustomobject]@{Status='ManagedReady';Version=$pick.Version}
        }

        $journalPath=Join-Path $Root 'setup-routes.json'
        if(-not (Test-SetupItemPresent $journalPath)){return [pscustomobject]@{Status='RecoveryRequired'}}
        $journal=Read-SetupJournal $journalPath
        $staged=Get-CafeManagedCurrent -Root $Root
        if($staged.Status -cne 'Active' -or $staged.Confirmed -or $staged.Version -cne $journal.version -or
           (Test-SetupItemPresent (Join-Path $Root 'shared-launch.json'))){
            return [pscustomobject]@{Status='RecoveryRequired'}
        }
        # Precommit only. A fallback to an arbitrary .bat after marker loss
        # would undermine the managed route after it has been selected.
        $path=Assert-SetupPath $LegacyLauncherPath $false
        if($path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>"|%!?*^&]+\\[cC][aA][fF][eE][A-Za-z0-9 ._()-]*\.[bB][aA][tT]\z'){
            return [pscustomobject]@{Status='RecoveryRequired'}
        }
        $legacy=[IO.FileStream]::new($path,'Open','Read','Read')
        if($legacy.Length -lt 1 -or $legacy.Length -gt 4MB){return [pscustomobject]@{Status='RecoveryRequired'}}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($legacy)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($digest -cne $LegacyLauncherSha256){return [pscustomobject]@{Status='RecoveryRequired'}}
        $legacy.Position=0
        # Transfer both handles; the trusted host must retain them for the
        # synchronous legacy launch lifetime and dispose them on every outcome.
        $result=[pscustomobject]@{Status='LegacyReady';LauncherPath=$path;ActivityFence=$lease;LauncherHandle=$legacy}
        $lease=$null
        $legacy=$null
        return $result
    }catch{return [pscustomobject]@{Status='RecoveryRequired'}}
    finally{if($legacy){$legacy.Dispose()};if($lease){$lease.Dispose()}}
}

function Get-CafeManagedProvisionalSignInSnapshots {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ExpectedVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256,
        [Parameter(Mandatory)][IO.FileStream]$ActivityFence
    )
    # Read only. An exact existing activity fence and the signed current
    # candidate are necessary but not enough to launch the legacy startup.
    try{
        $Root=Assert-SetupPath $Root $true
        if(-not (Test-SetupActivityFence $Root $ActivityFence) -or
           (Test-SetupItemPresent (Join-Path $Root 'migration.json'))){return}
        $key=Assert-SetupPath (Join-Path $Root 'publisher-key.xml') $false
        if(([IO.FileInfo]::new($key)).Length -gt 8192 -or
           (Get-FileHash -LiteralPath $key -Algorithm SHA256).Hash.ToLowerInvariant() -cne $PublisherKeySha256){return}
        $journal=Read-SetupJournal (Join-Path $Root 'setup-routes.json')
        $current=Get-CafeManagedCurrent -Root $Root
        if($current.Status -cne 'Active' -or $current.Version -cne $ExpectedVersion -or $journal.version -cne $ExpectedVersion -or
           -not (Test-SetupBaseline $current.LauncherPath $current.AgentPath)){return}
        $signIn=$journal.routes[1]
        if(-not $signIn.Before -or -not $signIn.After -or $signIn.Before -ceq $signIn.After){return}
        return [pscustomobject]@{Before=$signIn.Before;After=$signIn.After}
    }catch{return}
}

Export-ModuleMember -Function Test-CafeManagedSetupReadiness,Publish-CafeManagedSetupRoutes,Repair-CafeManagedSetupRoutes,Get-CafeManagedHomeDesktopTransition,Get-CafeManagedProvisionalSignInSnapshots
