#Requires -Version 5.1
# Offline Home Mode migration coordinator. No production host adapter is installed here.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -ErrorAction Stop

function Get-MigrationPath([string]$Path,[switch]$Directory,[switch]$MayBeMissing) {
    if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"%&!^]+\z'){throw 'Expected a local fixed-drive path.'}
    $full=[IO.Path]::GetFullPath($Path).TrimEnd('\')
    $drive=[IO.Path]::GetPathRoot($full)
    if(-not $drive -or $full -ieq $drive.TrimEnd('\') -or [IO.DriveInfo]::new($drive).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Drive roots and removable/network drives are not supported.'
    }
    for($cursor=$full;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
        $exists=$true
        try{$attributes=[IO.File]::GetAttributes($cursor)}
        catch [IO.FileNotFoundException] {$exists=$false}
        catch [IO.DirectoryNotFoundException] {$exists=$false}
        if($exists){
            if($attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected migration paths are not supported.'}
            if([bool]($attributes -band [IO.FileAttributes]::Directory) -ne ($Directory.IsPresent -or $cursor -ine $full)){
                throw 'Unexpected migration path type.'
            }
        }elseif(-not $MayBeMissing){throw 'Migration path does not exist.'}
    }
    return $full
}

function Read-MigrationFile([string]$Path,[int]$MaxBytes) {
    $safe=Get-MigrationPath $Path
    $file=[IO.FileStream]::new($safe,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if($file.Length -lt 1 -or $file.Length -gt $MaxBytes){throw 'Unexpected migration file size.'}
        $bytes=[byte[]]::new([int]$file.Length)
        $offset=0
        while($offset -lt $bytes.Length){
            $count=$file.Read($bytes,$offset,$bytes.Length-$offset)
            if($count -le 0){throw 'Incomplete migration file.'}
            $offset+=$count
        }
        if($file.ReadByte() -ne -1){throw 'Unexpected migration file size.'}
        return ,$bytes
    }finally{$file.Dispose()}
}

function Get-MigrationHash([byte[]]$Bytes) {
    $hash=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($hash.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$hash.Dispose()}
}

function Get-MigrationLegacyVersion([string]$Path) {
    $safe=Get-MigrationPath $Path
    if([IO.Path]::GetExtension($safe) -ine '.bat' -or [IO.Path]::GetFileName($safe) -match '(?:^|[-_ ])test(?:[-_ .(]|$)'){
        throw 'Choose the paired production launcher, not a test build.'
    }
    $text=[Text.UTF8Encoding]::new($false,$true).GetString((Read-MigrationFile $safe 4MB))
    $header=@(($text -split '\r?\n',33) | Select-Object -First 32)
    $versions=@($header | Where-Object {$_ -cmatch '\A# CAFE_RELEASE=[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'})
    if($header -cnotcontains '@echo off' -or $header -cnotcontains '# POWERSHELL_GUI' -or
       $header -cnotcontains '# CAFE_HOME_REMOTE_V1' -or $versions.Count -ne 1){throw 'The paired launcher is not a compatible production BAT.'}
    $version=$versions[0].Substring(15)
    $null=[datetime]::ParseExact($version.Substring(0,10),'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture)
    return [version]::Parse($version)
}

function Test-MigrationItem([string]$Path) {
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException] {return $false}
    catch [IO.DirectoryNotFoundException] {return $false}
}

function Write-MigrationNewFile([string]$Path,[byte[]]$Bytes) {
    $temp=$Path+'.'+[guid]::NewGuid().ToString('N')
    $created=$false
    try{
        $file=[IO.FileStream]::new($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $created=$true
        try{$file.Write($Bytes,0,$Bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
        [IO.File]::Move($temp,$Path)
        $created=$false
    }finally{if($created){[IO.File]::Delete($temp)}}
}

function Test-MigrationPublicXml([byte[]]$Bytes) {
    # Never copy a private key into the per-user store.
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($Bytes).TrimStart([char]0xfeff).Trim()
    $key=[regex]::Match($text,'\A<RSAKeyValue>\s*<Modulus>([A-Za-z0-9+/=\s]+)</Modulus>\s*<Exponent>AQAB</Exponent>\s*</RSAKeyValue>\z')
    if(-not $key.Success){return $false}
    try{$modulus=[Convert]::FromBase64String($key.Groups[1].Value)}catch{return $false}
    return ($modulus.Length -in @(256,384,512) -and $modulus[0] -ge 128 -and ($modulus[-1] -band 1) -eq 1)
}

function Read-MigrationCommit([byte[]]$Bytes){
    if($null -eq $Bytes -or $Bytes.Length -lt 1 -or $Bytes.Length -gt 256){throw 'Invalid migration commit size.'}
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($Bytes)
    $m=[regex]::Match($text,'\A\{"schema":1,"publisherKeySha256":"([a-f0-9]{64})"\}\z')
    if($m.Success){return [pscustomobject]@{Publisher=$m.Groups[1].Value;HomeIntent=$null}}
    $m=[regex]::Match($text,'\A\{"schema":2,"publisherKeySha256":"([a-f0-9]{64})","homeRouteIntentSha256":"([a-f0-9]{64})"\}\z')
    if(!$m.Success){throw 'Unknown migration commit format.'}
    return [pscustomobject]@{Publisher=$m.Groups[1].Value;HomeIntent=$m.Groups[2].Value}
}

function Read-MigrationCleanEnrollment([string]$Root,[string]$PublisherPin){
    # The clean enrollment commit has a distinct name and scope. It is not
    # a legacy migration marker and does not authorize any route edits.
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{
        if(-not $actor.IsAuthenticated -or $actor.IsSystem){throw 'Invalid clean Home owner.'}
        $sid=$actor.User.Value
    }finally{$actor.Dispose()}
    $canonical=Get-MigrationPath $Root -Directory
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $records=@{}
    Add-Type -AssemblyName System.Security
    foreach($phase in @('Prepared','Committed')){
        $name=if($phase -ceq 'Prepared'){'home-clean-prepared.bin'}else{'home-clean-enrolled.bin'}
        $cipher=Read-MigrationFile (Join-Path $canonical $name) 4096
        $entropy=$utf.GetBytes('Cafe.Home.CleanEnrollment.1|'+$canonical.ToUpperInvariant()+'|'+$phase)
        $plain=[Security.Cryptography.ProtectedData]::Unprotect($cipher,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $record=$utf.GetString($plain)|ConvertFrom-Json
        if($record.schema -isnot [int] -or $record.schema -ne 1 -or $record.scope -cne 'CafeHomeCleanEnrollment' -or
           $record.phase -cne $phase -or $record.ownerSid -cne $sid -or $record.publisherSha256 -cne $PublisherPin -or
           $record.nonce -cnotmatch '\A[a-f0-9]{32}\z' -or
           $record.controllerVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){throw 'Invalid clean Home enrollment record.'}
        foreach($field in @('controllerSha256','controllerManifestSha256','taskPairSha256')){
            if($record.$field -isnot [string] -or $record.$field -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid clean Home enrollment digest.'}
        }
        $expected=$utf.GetBytes((ConvertTo-Json -InputObject ([ordered]@{
            schema=1;scope='CafeHomeCleanEnrollment';phase=$phase;ownerSid=$sid;nonce=$record.nonce
            publisherSha256=$PublisherPin;controllerSha256=$record.controllerSha256;controllerManifestSha256=$record.controllerManifestSha256
            controllerVersion=$record.controllerVersion;taskPairSha256=$record.taskPairSha256
        }) -Compress))
        if([Convert]::ToBase64String($plain) -cne [Convert]::ToBase64String($expected)){throw 'Noncanonical clean Home enrollment record.'}
        $records[$phase]=$record
    }
    foreach($field in @('nonce','controllerSha256','controllerManifestSha256','controllerVersion','taskPairSha256')){
        if($records.Prepared.$field -cne $records.Committed.$field){throw 'Clean Home prepare and commit differ.'}
    }
    if((Get-MigrationHash (Read-MigrationFile (Join-Path $canonical 'publisher-key.xml') 8KB)) -cne $PublisherPin){throw 'Clean Home publisher changed.'}
    return $records.Committed
}

function Test-CafeManagedMigrationEnabled {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)
    try{
        $Root=Get-MigrationPath $Root -Directory
        if(Test-MigrationItem (Join-Path $Root 'home-clean-enrolled.bin')){
            if(Test-MigrationItem (Join-Path $Root 'migration.json')){return $false}
            $null=Read-MigrationCleanEnrollment $Root '150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
            return $true
        }
        $record=Read-MigrationCommit (Read-MigrationFile (Join-Path $Root 'migration.json') 256)
        return ((Get-MigrationHash (Read-MigrationFile (Join-Path $Root 'publisher-key.xml') 8KB)) -ceq $record.Publisher)
    }catch{return $false}
}

function Get-CafeManagedLaunchSelection {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[string]$LegacyLauncherPath,[switch]$RequireManaged)
    # The shared resolver returns a path, never starts it. A post-migration invalid or pending
    # pointer must not silently fall back to another, portable or test, BAT.
    try{
        $Root=Get-MigrationPath $Root -Directory -MayBeMissing
        if((Test-MigrationItem (Join-Path $Root 'migration.json')) -or (Test-MigrationItem (Join-Path $Root 'home-clean-enrolled.bin'))){
            if(-not (Test-CafeManagedMigrationEnabled -Root $Root)){
                return [pscustomobject]@{Status='InvalidMigration';LauncherPath=$null;Version=$null}
            }
            $current=Get-CafeManagedCurrent -Root $Root
            if($current.Status -cne 'Active' -or -not $current.Confirmed){
                return [pscustomobject]@{Status='ManagedUnavailable';LauncherPath=$null;Version=$null}
            }
            return [pscustomobject]@{Status='Managed';LauncherPath=$current.LauncherPath;LauncherSha256=$current.LauncherSha256;Version=$current.Version}
        }
        if($RequireManaged){return [pscustomobject]@{Status='ManagedUnavailable';LauncherPath=$null;Version=$null}}
        $version=Get-MigrationLegacyVersion $LegacyLauncherPath
        return [pscustomobject]@{Status='Legacy';LauncherPath=(Get-MigrationPath $LegacyLauncherPath);Version=[string]$version}
    }catch{return [pscustomobject]@{Status='Unavailable';LauncherPath=$null;Version=$null}}
}

function New-MigrationResult([string]$Status,[string]$Version) {
    return [pscustomobject]@{Status=$Status;Version=$Version}
}

function Invoke-CafeManagedMigration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$LegacyLauncherPath,
        [Parameter(Mandatory)][string]$SourceLauncherPath,
        [Parameter(Mandatory)][string]$PublisherKeyPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][hashtable]$HostAdapter,
        [Parameter(Mandatory)][switch]$ExplicitConsent,
        [ValidateRange(1,60)][int]$HealthTimeoutSeconds=20,
        [switch]$TestBuild,
        [string]$HomeRouteIntentSha256
    )
    if(-not $ExplicitConsent -or $TestBuild -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){
        return (New-MigrationResult 'MigrationNotAllowed')
    }
    if($PSBoundParameters.ContainsKey('HomeRouteIntentSha256') -and $HomeRouteIntentSha256 -cnotmatch '\A[a-f0-9]{64}\z'){
        return (New-MigrationResult 'InvalidHomeIntent')
    }
    $required=@('IsEligible','TryEnterFence','IsIdle','StartCandidate','ReadCandidateHealth','PrepareRoutes','RestoreLegacy')
    if($HostAdapter.Count -ne $required.Count){return (New-MigrationResult 'InvalidHostAdapter')}
    foreach($name in $required){
        if($name -cnotin @($HostAdapter.Keys) -or $HostAdapter[$name] -isnot [scriptblock]){
            return (New-MigrationResult 'InvalidHostAdapter')
        }
    }
    $lease=$null
    $lock=$null
    $candidate=$null
    $started=$false
    $committed=$false
    $status='MigrationFailed'
    $version=$null
    try{
        $Root=Get-MigrationPath $Root -Directory -MayBeMissing
        $old=Get-MigrationPath $LegacyLauncherPath
        $source=Get-MigrationPath $SourceLauncherPath
        if($old -ine $source -or $old.StartsWith(($Root+'\'),[StringComparison]::OrdinalIgnoreCase)){
            return (New-MigrationResult 'MigrationNotAllowed')
        }
        $baseline=Get-MigrationLegacyVersion $old
        $eligible=& $HostAdapter.IsEligible $old
        if($eligible -isnot [bool] -or -not $eligible){return (New-MigrationResult 'MigrationNotAllowed')}
        $pin=$PublisherKeySha256
        $key=Read-MigrationFile $PublisherKeyPath 8KB
        if($pin -cne (Get-MigrationHash $key) -or -not (Test-MigrationPublicXml $key)){
            return (New-MigrationResult 'UntrustedPublisher')
        }
        [void][IO.Directory]::CreateDirectory($Root)
        $Root=Get-MigrationPath $Root -Directory
        $lockPath=Get-MigrationPath (Join-Path $Root 'migration.lock') -MayBeMissing
        try{$lock=[IO.FileStream]::new($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
        catch [IO.IOException] {return (New-MigrationResult 'Busy')}
        $marker=Join-Path $Root 'migration.json'
        if(Test-MigrationItem $marker){
            if(Test-CafeManagedMigrationEnabled -Root $Root){return (New-MigrationResult 'AlreadyMigrated')}
            return (New-MigrationResult 'RecoveryRequired')
        }
        if((Get-CafeManagedCurrent -Root $Root).Status -cne 'NoCurrent'){
            # No prior managed baseline exists. Don't retry a failed first switch automatically.
            return (New-MigrationResult 'RecoveryRequired')
        }
        $keyPath=Get-MigrationPath (Join-Path $Root 'publisher-key.xml') -MayBeMissing
        if(Test-MigrationItem $keyPath){
            if($pin -cne (Get-MigrationHash (Read-MigrationFile $keyPath 8KB))){return (New-MigrationResult 'UntrustedPublisher')}
        }else{Write-MigrationNewFile $keyPath $key}
        $from=Get-MigrationPath $ReleaseDirectory -Directory
        $asset='cafe-home-runtime'
        $stage=@{Root=$Root;ManifestPath=(Join-Path $from ($asset+'.manifest.json'));SignaturePath=(Join-Path $from ($asset+'.manifest.sig'));PackagePath=(Join-Path $from ($asset+'.zip'))}
        $staged=Stage-CafeManagedRelease @stage
        if($staged.Status -cnotin @('Staged','AlreadyStaged')){return (New-MigrationResult $staged.Status)}
        $version=[string]$staged.Version
        if([version]::Parse($version) -lt $baseline){return (New-MigrationResult 'DowngradeRejected' $version)}
        $lease=& $HostAdapter.TryEnterFence $Root
        if($lease -isnot [IDisposable]){return (New-MigrationResult 'DeferredBusy' $version)}
        $idleBlock=$HostAdapter.IsIdle
        $eligibleBlock=$HostAdapter.IsEligible
        $switched=Switch-CafeManagedRelease -Root $Root -Version $version -IdleCheck ({
            $stillEligible=& $eligibleBlock $old
            $idle=& $idleBlock
            return ($stillEligible -is [bool] -and $stillEligible -and $idle -is [bool] -and $idle)
        }.GetNewClosure())
        if($switched.Status -cne 'Activated'){return (New-MigrationResult $switched.Status $version)}

        # The candidate checks in but cannot advertise or claim work while fenced.
        $candidate=[pscustomobject]@{
            Version=$version;LauncherPath=$switched.LauncherPath;AgentPath=$switched.AgentPath
            AgentSha256=(Get-MigrationHash (Read-MigrationFile $switched.AgentPath 2MB))
            Nonce=[guid]::NewGuid().ToString('N')
        }
        $started=$true
        $status='CandidateUnhealthy'
        $deadline=[Diagnostics.Stopwatch]::StartNew()
        $identity=& $HostAdapter.StartCandidate $candidate
        if($identity -is [string] -and $identity -cmatch '\A[0-9a-zA-Z-]{1,80}\z'){
            while($deadline.Elapsed.TotalSeconds -lt $HealthTimeoutSeconds){
                $report=& $HostAdapter.ReadCandidateHealth $candidate $identity
                if($null -eq $report){Start-Sleep -Milliseconds 100;continue}
                if($deadline.Elapsed.TotalSeconds -ge $HealthTimeoutSeconds){break}
                if($report -isnot [hashtable] -or $report.Count -ne 5 -or
                   'ProcessIdentity' -cnotin $report.Keys -or 'Version' -cnotin $report.Keys -or
                   'AgentSha256' -cnotin $report.Keys -or 'Nonce' -cnotin $report.Keys -or 'CheckedIn' -cnotin $report.Keys -or
                   $report.ProcessIdentity -isnot [string] -or $report.Version -isnot [string] -or
                   $report.AgentSha256 -isnot [string] -or $report.Nonce -isnot [string] -or
                   $report.ProcessIdentity -cne $identity -or $report.Version -cne $version -or $report.AgentSha256 -cne $candidate.AgentSha256 -or
                   $report.Nonce -cne $candidate.Nonce -or $report.CheckedIn -isnot [bool] -or -not $report.CheckedIn){break}
                $stillEligible=& $HostAdapter.IsEligible $old
                $idle=& $HostAdapter.IsIdle
                if($stillEligible -isnot [bool] -or -not $stillEligible -or $idle -isnot [bool] -or -not $idle){
                    $status='DeferredBusy';break
                }
                $status='RoutePreparationFailed'
                # Prepared routes both continue to resolve to the legacy launcher until
                # the coordinator publishes the single routing marker below.
                $routes=& $HostAdapter.PrepareRoutes $old $candidate
                if($routes -isnot [bool] -or -not $routes){break}
                $stillEligible=& $HostAdapter.IsEligible $old
                $idle=& $HostAdapter.IsIdle
                if($deadline.Elapsed.TotalSeconds -ge $HealthTimeoutSeconds){$status='CandidateUnhealthy';break}
                if($stillEligible -isnot [bool] -or -not $stillEligible -or $idle -isnot [bool] -or -not $idle){
                    $status='DeferredBusy';break
                }
                $status='ConfirmationFailed'
                $confirmed=Confirm-CafeManagedRelease -Root $Root -Version $version
                if($confirmed.Status -cne 'Confirmed'){break}
                $status='CommitFailed'
                # The authenticated Home transaction supplies the digest of the
                # exact signed intent it checks in PrepareRoutes. Publish it in
                # the same atomic commit as the publisher, never afterward.
                $record=if($HomeRouteIntentSha256){
                    '{"schema":2,"publisherKeySha256":"'+$pin+'","homeRouteIntentSha256":"'+$HomeRouteIntentSha256+'"}'
                }else{'{"schema":1,"publisherKeySha256":"'+$pin+'"}'}
                $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($record)
                Write-MigrationNewFile $marker $bytes
                $committed=$true
                $status='Migrated'
                break
            }
        }
    }catch{
        # Result codes only; never include local exceptions, credentials or paths.
    }finally{
        if($started -and -not $committed){
            try{
                $restored=& $HostAdapter.RestoreLegacy $old $candidate
                if($restored -isnot [bool] -or -not $restored){$status='RestoreRequired'}
            }catch{$status='RestoreRequired'}
        }
        if($lease -is [IDisposable]){$lease.Dispose()}
        if($null -ne $lock){$lock.Dispose()}
    }
    return (New-MigrationResult $status $version)
}

Export-ModuleMember -Function Get-CafeManagedLaunchSelection,Invoke-CafeManagedMigration,Test-CafeManagedMigrationEnabled
