#Requires -Version 5.1
# Home transaction and recovery verifier. Only the authenticated controller supplies authority.
# Trusted local callbacks must never be constructed from journal/network content.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$script:Setup=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSetup.psm1') -DisableNameChecking -PassThru
$script:Migration=Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -PassThru
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:Supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking -PassThru
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Read-HomeFinalizationIntent([byte[]]$Bytes,[byte[]]$Signature,$Policy) {
    if($Bytes.Length -lt 1 -or $Bytes.Length -gt 710000 -or $Signature.Length -notin @(384,512)){throw 'Invalid route approval size.'}
    $raw=$script:Utf8.GetString($Bytes)
    $pins=@('publisherSha256','controllerSha256','bootstrapManifestSha256','launcherSha256','agentSha256')
    $fields=@('schema','scope','ownerSid','version','routes')+$pins
    $counts=@{Name=2;Before=2;After=2}
    foreach($name in $fields){$counts[$name]=1}
    $provision=$script:Provision
    $intent=& $script:Core {
        param($r,$content,$signature,$p,$text,$fields,$counts,$provision)
        Assert-CafeManagedJsonKeys $text $counts
        $keyBytes=Read-CafeManagedBytes (Join-Path $r 'publisher-key.xml') 8192
        if((Get-CafeManagedSHA $keyBytes) -cne $p.Pin){throw 'Unexpected approval publisher.'}
        $key=& $provision {param($keyBytes) Read-PublisherKey $keyBytes $false} $keyBytes
        try{
            if($key.KeySize -lt 3072 -or $signature.Length -ne ($key.KeySize / 8) -or
                -not $key.VerifyData($content,$signature,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){
                throw 'Route approval was not independently authenticated.'
            }
        }finally{$key.Dispose()}
        if(-not $text.TrimStart().StartsWith('{')){throw 'Expected a route approval object.'}
        $approval=$text|ConvertFrom-Json
        if(-not (Test-CafeManagedFields $approval $fields) -or -not (Test-CafeManagedInteger $approval.schema 1 1)){
            throw 'Unexpected route approval fields.'
        }
        $null=Get-CafeManagedVersion $approval.version
        return $approval
    } $Policy.Root $Bytes $Signature $Policy $raw $fields $counts $provision
    if($intent.scope -cne 'CafeHomePostCommitRoutes' -or $intent.ownerSid -cne $Policy.OwnerSid -or
       $intent.publisherSha256 -cne $Policy.Pin -or $intent.controllerSha256 -cne $Policy.Controller -or
       $intent.version -cne $Policy.Version){throw 'Route approval belongs to a different migration.'}
    foreach($name in $pins){
        if($intent.$name -isnot [string] -or $intent.$name -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid route approval pin.'}
    }
    & $script:Setup {param($routes) Assert-SetupRoutes $routes} $intent.routes
    if($null -ne $intent.routes[0].Before){throw 'Reserved Desktop link is create-only.'}
    return $intent
}

function Test-HomeFinalizationVerifiedRelease($Policy,$Intent){
    try{
        if(-not (Test-CafeManagedMigrationEnabled -Root $Policy.Root)){return $false}
        $release=Get-CafeManagedCurrent -Root $Policy.Root
        if($release.Status -cne 'Active' -or -not $release.Confirmed -or $release.Version -cne $Intent.version -or
           $release.LauncherSha256 -cne $Intent.launcherSha256){return $false}
        $source=& $script:Core {
            param($p,$release,$intent)
            $public=Read-CafeManagedBytes (Join-Path $p.Root 'publisher-key.xml') 8192
            if((Get-CafeManagedSHA $public) -cne $p.Pin){throw 'Publisher changed.'}
            $bat=Read-CafeManagedBytes $release.LauncherPath 4MB
            $agent=Read-CafeManagedBytes $release.AgentPath 2MB
            if((Get-CafeManagedSHA $bat) -cne $intent.launcherSha256 -or (Get-CafeManagedSHA $agent) -cne $intent.agentSha256){
                throw 'Exact committed release changed.'
            }
            return @{Public=$public;Bat=$bat;Agent=$agent}
        } $Policy $release $Intent
        return (& $script:Provision {
            param($p,$source,$intent)
            $bundle=Read-BootstrapBundle (Join-Path $p.Root 'bootstrap') $source.Public $p.Pin
            if($bundle.Digest -cne $intent.bootstrapManifestSha256 -or $bundle.Metadata.profile -cnotin @('base','open-cafe')){return $false}
            $hashes=@{}
            foreach($item in $bundle.Metadata.files){$hashes[$item.name]=$item.sha256}
            Assert-SourcePins $source.Bat $source.Agent $hashes $bundle.Metadata.profile
            return $true
        } $Policy $source $Intent)
    }catch{return $false}
}

function Read-HomeFinalizationRoute($Routes,$Item){
    $value=& $Routes.ReadRoute $Item.Name
    if(-not (& $script:Setup {param($v) Test-SetupBytes $v} $value)){return 'Unknown'}
    if($value -ceq $Item.After){return 'After'}
    if($value -ceq $Item.Before){return 'Before'}
    return 'Unknown'
}

function Test-HomeFinalizationGate($Callback,$Policy,[string]$IntentHash,[IO.FileStream]$Fence){
    try{
        $yes=if($Fence){& $Callback $Policy.Root $Policy.OwnerSid $IntentHash $Fence}
        else{& $Callback $Policy.Root $Policy.OwnerSid $IntentHash}
        return ($yes -is [bool] -and $yes)
    }catch{return $false}
}

function Get-HomeWitnessPayload($Policy,[string]$IntentDigest){
    return $script:Utf8.GetBytes((ConvertTo-Json -Compress -InputObject ([ordered]@{
        schema=1;scope='CafeHomePreparedRoutes';ownerSid=$Policy.OwnerSid;publisherSha256=$Policy.Pin
        controllerSha256=$Policy.Controller;version=$Policy.Version;intentSha256=$IntentDigest
    })))
}
function Get-HomeWitnessEntropy([string]$CanonicalRoot){
    return $script:Utf8.GetBytes('Cafe.Home.PreparedRoutes.1|'+$CanonicalRoot.ToUpperInvariant())
}
function Get-HomeWitnessLocation($Policy,[IO.FileStream]$ActivityFence){
    $root=& $script:Migration {param($r) Get-MigrationPath $r -Directory} $Policy.Root
    $lock=& $script:Migration {param($r) Get-MigrationPath (Join-Path $r 'activity.lock')} $root
    if(!$ActivityFence -or $ActivityFence.SafeFileHandle.IsClosed -or -not $ActivityFence.CanWrite -or $ActivityFence.Name -ine $lock){
        throw 'Missing exact activity fence.'
    }
    # As in the migration candidate adapter: verify the held file excludes
    # independent readers, not just that it is writable and has the right name.
    try{
        $open=[IO.FileStream]::new($lock,'Open','Read','ReadWrite')
        $open.Dispose()
        throw 'The activity fence was not exclusive.'
    }catch [IO.IOException]{if(($_.Exception.HResult -band 65535) -ne 32){throw}}
    $file=& $script:Migration {param($r) Get-MigrationPath (Join-Path $r 'home-prepared-routes.bin') -MayBeMissing} $root
    return @{Path=$file;Root=$root}
}
function Write-HomePreparedRouteApproval($Policy,[byte[]]$Intent,[byte[]]$Signature,[IO.FileStream]$ActivityFence){
    $loc=Get-HomeWitnessLocation $Policy $ActivityFence
    if([IO.File]::Exists((Join-Path $loc.Root 'migration.json'))){throw 'Cannot create route approval after commit.'}
    $null=Read-HomeFinalizationIntent $Intent $Signature $Policy
    $body=$script:Utf8.GetBytes((ConvertTo-Json -Compress -InputObject ([ordered]@{
        schema=1;intent=[Convert]::ToBase64String($Intent);signature=[Convert]::ToBase64String($Signature)
    })))
    & $script:Migration {param($p,$b) Write-MigrationNewFile $p $b} (Join-Path $loc.Root 'home-route-approval.json') $body
}

function Read-HomeCommittedRouteApproval([string]$Root){
    $data=& $script:Migration {
        param($r)
        $rootPath=Get-MigrationPath $r -Directory
        $marker=Read-MigrationCommit (Read-MigrationFile (Join-Path $rootPath 'migration.json') 256)
        $payload=Read-MigrationFile (Join-Path $rootPath 'home-route-approval.json') 950000
        return @{Marker=$marker;Payload=$payload}
    } $Root
    $text=$script:Utf8.GetString($data.Payload)
    $null=& $script:Core {param($s) Assert-CafeManagedJsonKeys $s @{schema=1;intent=1;signature=1}} $text
    $body=$text|ConvertFrom-Json
    if($body.schema -isnot [int] -or $body.schema -ne 1 -or $body.intent -isnot [string] -or $body.signature -isnot [string]){throw 'Invalid route approval envelope.'}
    $intent=[Convert]::FromBase64String($body.intent)
    $sig=[Convert]::FromBase64String($body.signature)
    if($intent.Length -lt 1 -or $intent.Length -gt 710000 -or $sig.Length -notin @(384,512)){throw 'Invalid route approval length.'}
    $hash=& $script:Core {param($b) Get-CafeManagedSHA $b} $intent
    if($data.Marker.HomeIntent -cne $hash){throw 'The retained approval differs from the committed intent.'}
    return @{Commit=$data.Marker;Intent=$intent;Signature=$sig;Digest=$hash}
}

function Write-HomePreparedRouteWitness($Policy,[string]$IntentDigest,[IO.FileStream]$ActivityFence){
    # Called only by the confirmed, fenced migration after matching both
    # native plans to the independently authenticated approval. A prepared
    # witness alone confers no authority while the atomic commit is absent.
    $loc=Get-HomeWitnessLocation $Policy $ActivityFence
    if([IO.File]::Exists((Join-Path $loc.Root 'migration.json'))){throw 'Cannot create a witness after commit.'}
    Add-Type -AssemblyName System.Security
    $plain=Get-HomeWitnessPayload $Policy $IntentDigest
    $entropy=Get-HomeWitnessEntropy $loc.Root
    $encrypted=[Security.Cryptography.ProtectedData]::Protect($plain,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    & $script:Migration {param($p,$b) Write-MigrationNewFile $p $b} $loc.Path $encrypted
}
function Test-HomePreparedRouteWitness($Policy,[string]$IntentDigest,[IO.FileStream]$ActivityFence){
    try{
        $loc=Get-HomeWitnessLocation $Policy $ActivityFence
        $encrypted=& $script:Migration {param($p) Read-MigrationFile $p 4096} $loc.Path
        Add-Type -AssemblyName System.Security
        $plain=[Security.Cryptography.ProtectedData]::Unprotect($encrypted,(Get-HomeWitnessEntropy $loc.Root),
            [Security.Cryptography.DataProtectionScope]::CurrentUser)
        $expected=Get-HomeWitnessPayload $Policy $IntentDigest
        return ([Convert]::ToBase64String($plain) -ceq [Convert]::ToBase64String($expected))
    }catch{return $false}
}
function Invoke-HomeFinalizationAtRoot($Policy,[byte[]]$IntentBytes,[byte[]]$IntentSignature,[hashtable]$Routes,[hashtable]$Safety){
    $fence=$null
    $marker=$null
    $publisher=$null
    try{
        $routeKeys=@('ReadRoute','CompareAndSetRoute')
        $safetyKeys=@('ConfirmCommittedIntent','IsIdle','ProveExclusiveOwner','ProveManagedSignInAuthority')
        foreach($pair in @(@{Set=$Routes;Names=$routeKeys},@{Set=$Safety;Names=$safetyKeys})){
            if($pair.Set.Count -ne $pair.Names.Count){return 'NotAuthorized'}
            foreach($name in $pair.Names){
                if($name -cnotin $pair.Set.Keys -or $pair.Set[$name] -isnot [scriptblock]){return 'NotAuthorized'}
            }
        }
        # Do not even enter/create a lock or consult route adapters before real commit.
        if(-not (Test-CafeManagedMigrationEnabled -Root $Policy.Root)){return 'NotCommitted'}
        $fence=Enter-CafeManagedActivityFence -Root $Policy.Root
        if(-not $fence){return 'Busy'}
        $markerPath=& $script:Migration {param($r) Get-MigrationPath (Join-Path $r 'migration.json')} $Policy.Root
        $marker=[IO.FileStream]::new($markerPath,'Open','Read','Read')
        $publisherPath=& $script:Migration {param($r) Get-MigrationPath (Join-Path $r 'publisher-key.xml')} $Policy.Root
        $publisher=[IO.FileStream]::new($publisherPath,'Open','Read','Read')
        $intent=Read-HomeFinalizationIntent $IntentBytes $IntentSignature $Policy
        $intentHash=& $script:Core {param($bytes) Get-CafeManagedSHA $bytes} $IntentBytes
        if($marker.Length -lt 1 -or $marker.Length -gt 256){return 'NotAuthorized'}
        $recordBytes=[byte[]]::new([int]$marker.Length)
        $offset=0
        while($offset -lt $recordBytes.Length){
            $count=$marker.Read($recordBytes,$offset,($recordBytes.Length-$offset))
            if($count -le 0){return 'NotAuthorized'}
            $offset+=$count
        }
        $commit=& $script:Migration {param($b) Read-MigrationCommit $b} $recordBytes
        if($commit.Publisher -cne $Policy.Pin -or $commit.HomeIntent -cne $intentHash){return 'NotAuthorized'}
        if(-not (Test-HomePreparedRouteWitness $Policy $intentHash $fence)){return 'NotAuthorized'}
        $hasSignIn=$null -ne $intent.routes[1].Before
        $sameSnapshot=$intent.routes[1].Before -ceq $intent.routes[1].After
        foreach($item in $intent.routes){
            if(-not (Test-HomeFinalizationVerifiedRelease $Policy $intent) -or
               -not (Test-HomeFinalizationGate $Safety.ConfirmCommittedIntent $Policy $intentHash)){return 'NotAuthorized'}
            if(-not (Test-HomeFinalizationGate $Safety.IsIdle $Policy $intentHash) -or
               -not (Test-HomeFinalizationGate $Safety.ProveExclusiveOwner $Policy $intentHash $fence)){return 'Deferred'}
            if($hasSignIn -and -not $sameSnapshot -and -not (Test-HomeFinalizationGate $Safety.ProveManagedSignInAuthority $Policy $intentHash)){
                return 'SignInNotProven'
            }
            # Check both routes again before every mutation. Never use today's
            # unknown value as a new authorization or undo a completed route.
            foreach($other in $intent.routes){
                if((Read-HomeFinalizationRoute $Routes $other) -ceq 'Unknown'){return 'RouteConflict'}
            }
            $observed=Read-HomeFinalizationRoute $Routes $item
            if($observed -ceq 'After'){continue}
            if($observed -cne 'Before'){return 'RouteConflict'}
            if(-not (Test-HomeFinalizationGate $Safety.IsIdle $Policy $intentHash) -or
               -not (Test-HomeFinalizationGate $Safety.ProveExclusiveOwner $Policy $intentHash $fence)){return 'Deferred'}
            if(-not (Test-HomeFinalizationVerifiedRelease $Policy $intent) -or
               -not (Test-HomeFinalizationGate $Safety.ConfirmCommittedIntent $Policy $intentHash)){return 'NotAuthorized'}
            if($hasSignIn -and -not $sameSnapshot -and -not (Test-HomeFinalizationGate $Safety.ProveManagedSignInAuthority $Policy $intentHash)){
                return 'SignInNotProven'
            }
            try{$changed=& $Routes.CompareAndSetRoute $item.Name $item.Before $item.After}
            catch{return 'NeedsReview'}
            if($changed -isnot [bool] -or -not $changed -or (Read-HomeFinalizationRoute $Routes $item) -cne 'After'){
                return 'NeedsReview'
            }
        }
        foreach($item in $intent.routes){
            if((Read-HomeFinalizationRoute $Routes $item) -cne 'After'){return 'NeedsReview'}
        }
        # This is an observation of exact route state only: no durable
        # finalized worker receipt, no launch, and no release/enable switch.
        return 'RoutesVerified'
    }catch{return 'NeedsReview'}
    finally{if($publisher){$publisher.Dispose()};if($marker){$marker.Dispose()};if($fence){$fence.Dispose()}}
}

function Complete-CafeManagedHomeRoutes {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ExpectedVersion,
        [Parameter(Mandatory)][ValidateCount(1,710000)][byte[]]$ApprovedIntent,
        [Parameter(Mandatory)][ValidateCount(384,512)][byte[]]$ApprovalSignature,
        [Parameter(Mandatory)][hashtable]$Routes,
        [Parameter(Mandatory)][hashtable]$Safety,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotAuthorized'}
    try{
        $id=[Security.Principal.WindowsIdentity]::GetCurrent()
        $proc=[Diagnostics.Process]::GetCurrentProcess()
        try{
            if($id.IsSystem -or $id.User.Value -cne $OwnerSid -or $proc.SessionId -eq 0 -or
               ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'NotAuthorized'}
        }finally{$proc.Dispose();$id.Dispose()}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local){return 'NotAuthorized'}
        if(-not $PSCmdlet.ShouldProcess('Exact committed Home routes','Finish authorized Desktop and Windows sign-in rebinding')){return 'NotAuthorized'}
        $policy=@{Root=(Join-Path $local 'CafeLauncher\Managed');OwnerSid=$OwnerSid;Pin=$IndependentPublisherPin
            Controller=$AuthenticatedControllerSha256;Version=$ExpectedVersion}
        return (Invoke-HomeFinalizationAtRoot $policy ($ApprovedIntent.Clone()) ($ApprovalSignature.Clone()) $Routes $Safety)
    }catch{return 'NotAuthorized'}
}
Export-ModuleMember -Function Complete-CafeManagedHomeRoutes
