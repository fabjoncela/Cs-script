#Requires -Version 5.1
# Trusted receiver source only. No scheduler writes, process launch, network or consent record.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:Pilot='15da56539c9d655946ed15b59358b16017a1b7678c3ae91330e3122a84594a9f'
$script:Legacy='ff7955a2e2564c3410a7734835abb4183b65dded5108cafd93675e7391012c24'
$script:Publisher='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
$script:Boot=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
$script:Routes=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedHomeSignInTaskRoute.psm1') -PassThru -DisableNameChecking
$script:Package=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterPilotPackage.psm1') -PassThru -DisableNameChecking
$script:Approval=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerApproval.psm1') -PassThru -DisableNameChecking
$script:Settings=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterSettingsNative.psm1') -PassThru -DisableNameChecking
$script:NativeDelete=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedHomeDesktopShortcutRoute.psm1') -PassThru -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterNative.psm1') -DisableNameChecking

function Resolve-CafeDormantItem([string]$Path,[bool]$Directory,[bool]$MayBeMissing=$false){
    return (& $script:Boot {param($p,$d,$m) Resolve-Artifact $p $d $m} $Path $Directory $MayBeMissing)
}
function Test-CafeDormantPresence([string]$Path){
    return (& $script:Boot {param($p) Test-ArtifactExists $p} $Path)
}
function Read-CafeDormantBytes([string]$Path,[int]$Limit){
    return ,(& $script:Boot {param($p,$n) return ,(Read-Artifact $p $n)} $Path $Limit)
}
function Get-CafeDormantSha([byte[]]$Bytes){
    return (& $script:Boot {param($x) Get-ArtifactHash $x} $Bytes)
}
function Write-CafeDormantNew([string]$Path,[byte[]]$Bytes){
    $null=Resolve-CafeDormantItem ([IO.Path]::GetDirectoryName($Path)) $true
    $p=Resolve-CafeDormantItem $Path $false $true
    $f=[IO.FileStream]::new($p,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)
    try{$f.Write($Bytes,0,$Bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
}
function Get-CafeDormantInventory([string]$PackageRoot,$Plan){
    $pkg=Resolve-CafeDormantItem $PackageRoot $true
    $agentName='HomeRemote-'+$script:Pilot+'.ps1'
    $agent=Read-CafeDormantBytes (Join-Path $pkg $agentName) 1MB
    $layout=& $script:Package {param($data,$pin) Get-PilotAgentLayout $data $pin} $agent $script:Pilot
    $names=& $script:Package {param($l,$pin) Get-PilotNames $l $pin $true} $layout $script:Pilot
    & $script:Package {param($p,$n) Assert-PilotClosedTree $p $n} $pkg $names
    $inventory=[ordered]@{}
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        foreach($entry in $names.GetEnumerator()){
            $path=Resolve-CafeDormantItem (Join-Path $pkg $entry.Key) $false
            $held.Add([IO.FileStream]::new($path,'Open','Read','Read'))
            $bytes=Read-CafeDormantBytes $path $entry.Value
            $inventory[$entry.Key]=@{Bytes=$bytes;Digest=(Get-CafeDormantSha $bytes);Limit=$entry.Value}
        }
        & $script:Package {param($p,$n) Assert-PilotClosedTree $p $n} $pkg $names
        if($inventory[$agentName].Digest -cne $script:Pilot -or $inventory['StartBroker\CafeHomeStartBroker.exe'].Digest -cne $Plan.ExePin -or
           $inventory['StartBroker\starter-publisher.xml'].Digest -cne $Plan.Publisher){throw 'Unexpected exact pilot artifact bytes.'}
        foreach($entry in $layout.GetEnumerator()){
            if($inventory[('StartBroker\'+$entry.Key)].Digest -cne $entry.Value){throw 'Dormant bundle dependency has changed.'}
        }
        $broker=Join-Path $pkg 'StartBroker'
        $approval=& $script:Approval {param($r,$pin,$v) Open-CafeHomeStartBrokerApproval $r $pin $v} $broker $Plan.Publisher $Plan.Version
        try{
            $policy=& $script:Settings {param($r,$pin,$o,$a) Read-CafeStarterSettingsPolicy $r $pin $o $a} $broker $Plan.Publisher $Plan.Owner $script:Pilot
            if($policy.version -cne $Plan.Version -or $policy.pairTag -cne $Plan.PairTag -or $policy.origin -cne $Plan.Origin -or
               $policy.starterSha256 -cne $Plan.ExePin){throw 'Dormant bundle policy does not match receiving authority.'}
            # Bind the captured inventory to the held verified directory.
            foreach($entry in $inventory.GetEnumerator()){
                $again=Read-CafeDormantBytes (Join-Path $pkg $entry.Key) $entry.Value.Limit
                if((Get-CafeDormantSha $again) -cne $entry.Value.Digest){throw 'Dormant source changed during verification.'}
            }
        }finally{$approval.Lease.Dispose()}
        return $inventory
    }finally{foreach($file in $held){$file.Dispose()}}
}
function Test-CafeDormantPair([IO.FileStream]$File,[string]$Root,$Plan){
    if(Test-CafeDormantPresence (Join-Path $Root 'UnpairPending')){return $false}
    if(-not [CafeBootstrapIdentity]::SingleRegular($File.SafeFileHandle) -or $File.Length -lt 1 -or $File.Length -gt 16384){return $false}
    # Lock the whole existing Device.json (not only token or mutable fields)
    # for the transaction; do not decrypt it, emit it, or update it.
    $null=& $script:Settings {
        param($f,$tag,$origin) Get-CafeStarterSettingsPairConfig $f $tag $origin
    } $File $Plan.PairTag $Plan.Origin
    return $true
}
function Test-CafeDormantPreflight([string]$Root,$Plan,[scriptblock]$Probe){
    if([IO.Path]::GetFileName($Root) -cne 'HomeRemote'){return $false}
    if((Test-CafeDormantPresence (Join-Path $Root 'UnpairPending')) -or
       (Test-CafeDormantPresence (Join-Path $Root 'StartBroker')) -or
       (Test-CafeDormantPresence (Join-Path $Root ('HomeRemote-'+$script:Pilot+'.ps1'))) -or
       (Test-CafeDormantPresence (Join-Path $Root 'starter-pilot-provision.json'))){return $false}
    $result=& $Probe
    return ($result -is [string] -and $result -ceq 'ApprovedIdleExactTask')
}
function Remove-CafeDormantStage([string]$Root,[string]$Stage,$Inventory){
    # Never remove a foreign file, walk a directory tree, or follow redirects.
    if([IO.Path]::GetDirectoryName($Stage) -cne $Root -or [IO.Path]::GetFileName($Stage) -cnotmatch '\A\.starter-pilot-stage-[a-f0-9]{32}\z'){return}
    $dirs=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($row in $Inventory.GetEnumerator()){
        $file=Join-Path $Stage $row.Key
        for($p=[IO.Path]::GetDirectoryName($file);$p -and $p.StartsWith(($Stage+'\'),[StringComparison]::Ordinal);$p=[IO.Path]::GetDirectoryName($p)){$null=$dirs.Add($p)}
        if(Test-CafeDormantPresence $file){
            $actual=Read-CafeDormantBytes $file $row.Value.Limit
            if((Get-CafeDormantSha $actual) -cne $row.Value.Digest){throw 'Unknown dormant staging bytes left for review.'}
            [IO.File]::Delete($file)
        }
    }
    $null=$dirs.Add((Join-Path $Stage 'StartBroker\UsedRequests'))
    foreach($dir in ($dirs|Sort-Object Length -Descending)){
        if([IO.Directory]::Exists($dir)){[IO.Directory]::Delete((Resolve-CafeDormantItem $dir $true),$false)}
    }
    [IO.Directory]::Delete((Resolve-CafeDormantItem $Stage $true),$false)
}

function Publish-CafeDormantPilotAtRoot([string]$Root,[string]$VerifiedOfflineStage,$Plan,[scriptblock]$Probe){
    $pair=$null;$legacy=$null;$stage=$null;$inventory=$null;$intent=$false
    $movedAgent=$false;$movedBroker=$false
    try{
        $Root=Resolve-CafeDormantItem $Root $true
        if(-not (Test-CafeDormantPreflight $Root $Plan $Probe)){return 'NotEligibleOrOccupied'}
        $legacyPath=Resolve-CafeDormantItem (Join-Path $Root ('HomeRemote-'+$script:Legacy+'.ps1')) $false
        # Read the trusted prior version through its own retained handle. Never
        # replace, synthesize, or use a mutable flat file as fallback.
        $legacy=[IO.FileStream]::new($legacyPath,'Open','Read','Read')
        $prior=Read-CafeDormantBytes $legacyPath 1MB
        if((Get-CafeDormantSha $prior) -cne $script:Legacy){return 'PriorFallbackUnverified'}
        $pairPath=Resolve-CafeDormantItem (Join-Path $Root 'Device.json') $false
        $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        if(-not (Test-CafeDormantPair $pair $Root $Plan)){return 'PairingChanged'}
        $inventory=Get-CafeDormantInventory $VerifiedOfflineStage $Plan
        if(-not (Test-CafeDormantPreflight $Root $Plan $Probe) -or -not (Test-CafeDormantPair $pair $Root $Plan)){return 'NotEligibleOrOccupied'}

        $stage=Join-Path $Root ('.starter-pilot-stage-'+[guid]::NewGuid().ToString('N'))
        if(Test-CafeDormantPresence $stage){return 'NotEligibleOrOccupied'}
        $null=[IO.Directory]::CreateDirectory($stage)
        foreach($row in $inventory.GetEnumerator()){
            $dest=Join-Path $stage $row.Key
            $dir=[IO.Path]::GetDirectoryName($dest)
            $null=[IO.Directory]::CreateDirectory($dir)
            Write-CafeDormantNew $dest $row.Value.Bytes
        }
        $null=[IO.Directory]::CreateDirectory((Join-Path $stage 'StartBroker\UsedRequests'))
        $staged=Get-CafeDormantInventory $stage $Plan
        foreach($row in $inventory.GetEnumerator()){
            if($staged[$row.Key].Digest -cne $row.Value.Digest){throw 'Dormant receiving staging readback mismatch.'}
        }
        if(-not (Test-CafeDormantPreflight $Root $Plan $Probe) -or -not (Test-CafeDormantPair $pair $Root $Plan)){return 'NotEligibleOrOccupied'}
        $files=[ordered]@{}
        foreach($row in $inventory.GetEnumerator()){$files[$row.Key]=$row.Value.Digest}
        $record=[ordered]@{schema=1;mode='DormantOnly';pairTag=$Plan.PairTag;taskSha256=$Plan.TaskPin;
            legacySha256=$script:Legacy;agentSha256=$script:Pilot;fileSha256=$files}
        Write-CafeDormantNew (Join-Path $Root 'starter-pilot-provision.json') ($script:Utf8.GetBytes(($record|ConvertTo-Json -Depth 4 -Compress)))
        $intent=$true
        $check=& $Probe
        if($check -isnot [string] -or $check -cne 'ApprovedIdleExactTask' -or -not (Test-CafeDormantPair $pair $Root $Plan)){return 'RecoveryRequiredNoTaskChange'}
        $agentName='HomeRemote-'+$script:Pilot+'.ps1'
        # Create-only, never replace. The candidate agent by itself is dormant:
        # the ordinary old task/launcher still points at the exact old version.
        [IO.File]::Move((Join-Path $stage $agentName),(Join-Path $Root $agentName))
        $movedAgent=$true
        $check=& $Probe
        if($check -isnot [string] -or $check -cne 'ApprovedIdleExactTask' -or -not (Test-CafeDormantPair $pair $Root $Plan)){return 'RecoveryRequiredNoTaskChange'}
        # Publish the entire verified broker subtree last. On uncertain write
        # retain the receipt and exact side-by-side files; never remove a
        # broker subtree that could have gained a new consent or ledger record.
        [IO.Directory]::Move((Join-Path $stage 'StartBroker'),(Join-Path $Root 'StartBroker'))
        $movedBroker=$true
        foreach($row in $inventory.GetEnumerator()){
            if((Get-CafeDormantSha (Read-CafeDormantBytes (Join-Path $Root $row.Key) $row.Value.Limit)) -cne $row.Value.Digest){
                return 'RecoveryRequiredNoTaskChange'
            }
        }
        $broker=Join-Path $Root 'StartBroker'
        foreach($name in @('starter-consent.bin','starter-scoped.json','starter-lifecycle.bin','StarterOff')){
            if(Test-CafeDormantPresence (Join-Path $broker $name)){return 'RecoveryRequiredNoTaskChange'}
        }
        $ledger=Resolve-CafeDormantItem (Join-Path $broker 'UsedRequests') $true
        if([IO.Directory]::EnumerateFileSystemEntries($ledger)|Select-Object -First 1){return 'RecoveryRequiredNoTaskChange'}
        $check=& $Probe
        if($check -isnot [string] -or $check -cne 'ApprovedIdleExactTask' -or -not (Test-CafeDormantPair $pair $Root $Plan)){return 'RecoveryRequiredNoTaskChange'}
        return 'ProvisionedDormantNoTaskChange'
    }catch{
        if($intent){return 'RecoveryRequiredNoTaskChange'}
        return 'RefusedNoTaskChange'
    }finally{
        if($movedAgent -and -not $movedBroker){
            try{
                # Conditional deletion by the validated *file handle*, not
                # by name. Never undo an active/externally staged broker.
                if(-not (Test-CafeDormantPresence (Join-Path $Root 'StartBroker'))){
                    $name='HomeRemote-'+$script:Pilot+'.ps1'
                    $null=& $script:NativeDelete {
                        param($p,$b) Remove-CafeExactHomeDesktopShortcut $p $b
                    } (Join-Path $Root $name) $inventory[$name].Bytes
                }
            }catch{}
        }
        if($stage -and $inventory -and [IO.Directory]::Exists($stage)){
            try{Remove-CafeDormantStage $Root $stage $inventory}catch{}
        }
        if($pair){$pair.Dispose()};if($legacy){$legacy.Dispose()}
    }
}

function Read-CafeDormantLegacyTaskView([string]$RawSnapshot,$Policy,$NativePrincipal){
    # Some Windows registrations omit the default RunLevel in IRegisteredTask.Xml
    # even though ITaskDefinition.Principal reports LeastPrivilege (0). Validate
    # an isolated view; the original task XML/DACL snapshot remains authoritative.
    if($RawSnapshot.Length -lt 4 -or $RawSnapshot.Length -gt 175000){throw 'Invalid legacy task snapshot.'}
    $decoded=$script:Utf8.GetString([Convert]::FromBase64String($RawSnapshot))
    $sep=$decoded.IndexOf("`n",[StringComparison]::Ordinal)
    if($sep -lt 1){throw 'Missing legacy task security.'}
    $security=$decoded.Substring(0,$sep)
    $xml=$decoded.Substring($sep+1)
    $user=$NativePrincipal.UserId
    $logon=$NativePrincipal.LogonType
    $level=$NativePrincipal.RunLevel
    $validated=& $script:Routes {
        param($snapshot,$xml,$security,$policy,$nativeUser,$nativeLogon,$nativeLevel)
        if($nativeUser -isnot [string] -or -not (Test-CafeRouteSid $nativeUser $policy.OwnerSid) -or
           $nativeLogon -isnot [int] -or $nativeLogon -ne 3 -or $nativeLevel -isnot [int] -or $nativeLevel -ne 0){
            throw 'Native legacy task principal is not the exact ordinary interactive owner.'
        }
        $doc=ConvertFrom-CafeRouteXml $xml
        if((ConvertTo-CafeRouteSnapshot $doc.DocumentElement.OuterXml $security) -cne $snapshot){
            throw 'Noncanonical legacy task snapshot.'
        }
        $ns=[Xml.XmlNamespaceManager]::new($doc.NameTable)
        $ns.AddNamespace('t',$script:XmlNs)
        $root=$doc.DocumentElement
        $principals=$root.SelectNodes('t:Principals/*',$ns)
        if($root.SelectNodes('t:Principals',$ns).Count -ne 1 -or $principals.Count -ne 1 -or
           $principals[0].LocalName -cne 'Principal' -or $principals[0].NamespaceURI -cne $script:XmlNs){
            throw 'Unknown legacy task principal shape.'
        }
        $principal=$principals[0]
        $allLevels=$root.SelectNodes('.//*[translate(local-name(),"RUNLEVEL","runlevel")="runlevel"]')
        if($allLevels.Count -eq 0){
            $inserted=$doc.CreateElement('RunLevel',$script:XmlNs)
            $inserted.InnerText='LeastPrivilege'
            $null=$principal.AppendChild($inserted)
            $snapshot=ConvertTo-CafeRouteSnapshot $doc.DocumentElement.OuterXml $security
        }elseif($allLevels.Count -ne 1 -or $allLevels[0].LocalName -cne 'RunLevel' -or $allLevels[0].ParentNode -ne $principal -or
                 $allLevels[0].NamespaceURI -cne $script:XmlNs -or $allLevels[0].InnerText -cne 'LeastPrivilege'){
            throw 'Unexpected explicit legacy task RunLevel.'
        }
        $value=Read-CafeRouteSnapshot $snapshot $policy
        if($value.Mode -cne 'Legacy'){throw 'Expected the exact legacy sign-in action.'}
        return $value.Arguments.InnerText
    } $RawSnapshot $xml $security $Policy $user $logon $level
    return @{Snapshot=$RawSnapshot;Arguments=$validated}
}

function Get-CafeDormantNativeTaskDigest([string]$Root,$Plan){
    $service=New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder=$service.GetFolder('\')
    $read=& $script:Routes {
        param($folder)
        $entry=Get-CafeNativeSignInTask $folder
        if(-not $entry -or [int]$entry.State -notin @(1,3)){throw 'Legacy sign-in task is missing, active or unknown.'}
        $snapshot=ConvertTo-CafeRouteSnapshot ([string]$entry.Xml) ([string]$entry.GetSecurityDescriptor(7))
        return @{Entry=$entry;Snapshot=$snapshot}
    } $folder
    $p=@{OwnerSid=$Plan.Owner;LegacyArgumentsSha256=$Plan.LegacyActionPin;ControllerPath=''
        PowerShellPath=(Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe')}
    $record=Read-CafeDormantLegacyTaskView $read.Snapshot $p $read.Entry.Definition.Principal
    $stillExact=& $script:Routes {
        param($folder,$expected)
        $entry=Get-CafeNativeSignInTask $folder
        return ($entry -and [int]$entry.State -in @(1,3) -and
            (ConvertTo-CafeRouteSnapshot ([string]$entry.Xml) ([string]$entry.GetSecurityDescriptor(7))) -ceq $expected)
    } $folder $record.Snapshot
    if(-not $stillExact){throw 'Legacy sign-in task changed during verification.'}
    $legacy=Read-CafeDormantBytes (Join-Path $Root ('HomeRemote-'+$script:Legacy+'.ps1')) 1MB
    if((Get-CafeDormantSha $legacy) -cne $script:Legacy){throw 'Prior Home version is unavailable.'}
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($script:Utf8.GetString($legacy),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Prior verified Home version failed parsing.'}
    foreach($name in @('Get-HomeStagedAgentArguments','Get-HomeAgentArguments','Get-HomeAgentTaskIdentity')){
        $fn=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$false))
        if($fn.Count -ne 1){throw 'Prior verified Home task format is unavailable.'}
        . ([scriptblock]::Create($fn[0].Extent.Text))
    }
    $task=Get-HomeAgentTaskIdentity $record.Arguments
    # Keep only the exact prior versioned route. A flat or another task
    # generation needs a separate review, not a silent task conversion.
    if(-not $task -or -not $task.Staged -or $task.Digest -cne $script:Legacy){throw 'Prior logon route does not use the exact versioned Home add-on.'}
    return Get-CafeDormantSha ($script:Utf8.GetBytes($record.Snapshot))
}
function Test-CafeDormantNativeGates([string]$Root,$Actor,$Plan){
    try{
        $now=Get-CafeStarterCurrentIdentity
        if($now.Owner -cne $Actor.Owner -or $now.Logon -cne $Actor.Logon -or $now.Session -ne $Actor.Session -or
           -not (Test-CafeStarterDesktop $now.Session) -or -not (Test-CafeStarterNoCS2)){return 'Blocked'}
        $paths=@((Join-Path $Root 'UnpairPending'))
        $profile=[IO.Path]::GetDirectoryName($Root)
        # This receiver is only for the existing portable paired Home lane.
        # Any managed store (including incomplete/reparse state) is outside
        # its scope; never inspect, repair, or provision alongside it.
        $paths+=@(Join-Path $profile 'Managed')
        foreach($p in $paths){if(Test-CafeDormantPresence $p){return 'Blocked'}}
        $settings=$script:Utf8.GetString((Read-CafeDormantBytes (Join-Path $profile 'DeviceSettings.json') 1MB))|ConvertFrom-Json
        if($settings.Environment -isnot [string] -or $settings.Environment -cne 'HomePC' -or
           (Get-CafeDormantNativeTaskDigest $Root $Plan) -cne $Plan.TaskPin){return 'Blocked'}
        return 'ApprovedIdleExactTask'
    }catch{return 'Blocked'}
}

function Install-CafeHomeStarterDormantPilot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SignedOfflinePackage,
        [Parameter(Mandatory)][string]$NewOfflineVerificationDirectory,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentExecutableSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$Version,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedOwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedPairTag,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedLegacyActionSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedEntireTaskSnapshotSha256,
        [Parameter(Mandatory)][string]$IndependentlyVerifiedPrivateServeOrigin,
        [Parameter(Mandatory)][switch]$ExplicitlyApprovedDormantInstall
    )
    if(-not $ExplicitlyApprovedDormantInstall -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
       $env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return 'NotEligible'}
    $worker=$null;$reservation=$null;$workerOwned=$false;$reservationOwned=$false
    try{
        $actor=Get-CafeStarterCurrentIdentity
        if($actor.Owner -cne $ExpectedOwnerSid){return 'NotEligible'}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'NotEligible'}
        $root=Resolve-CafeDormantItem (Join-Path $local 'CafeLauncher\HomeRemote') $true
        $p=@{Owner=$actor.Owner;PairTag=$ExpectedPairTag;Publisher=$script:Publisher;Origin=$IndependentlyVerifiedPrivateServeOrigin
            ExePin=$IndependentExecutableSha256;Version=$Version;LegacyActionPin=$ApprovedLegacyActionSha256;TaskPin=$ApprovedEntireTaskSnapshotSha256}
        # These are object reservations, not on-disk writes. A pre-existing
        # worker mutex is conservatively refused even if currently unowned.
        $reservation=[Threading.Mutex]::new($true,('Local\CafeHomeStarterDormant-'+$actor.Owner),[ref]$reservationOwned)
        if(-not $reservationOwned){return 'NotEligible'}
        $worker=[Threading.Mutex]::new($true,('Local\CafeHomeRemote-'+$actor.Owner),[ref]$workerOwned)
        if(-not $workerOwned){return 'NotEligible'}
        $check={Test-CafeDormantNativeGates $root $actor $p}
        if(-not (Test-CafeDormantPreflight $root $p $check)){return 'NotEligible'}
        $receipt=Confirm-CafeHomeStarterPilotPackage -SignedOfflinePackage $SignedOfflinePackage -IndependentAgentSha256 $script:Pilot `
            -IndependentExecutableSha256 $IndependentExecutableSha256 -Version $Version -ExpectedInteractiveOwnerSid $ExpectedOwnerSid `
            -ExpectedPairTag $ExpectedPairTag -IndependentlyVerifiedPrivateServeOrigin $IndependentlyVerifiedPrivateServeOrigin `
            -OutputDirectory $NewOfflineVerificationDirectory -IndependentlyReviewed
        if($receipt.Status -cne 'VerifiedStagedNotInstalled'){return 'RefusedNoTaskChange'}
        return (Publish-CafeDormantPilotAtRoot $root $receipt.Directory $p $check)
    }catch{return 'RefusedNoTaskChange'}
    finally{
        if($worker){if($workerOwned){$worker.ReleaseMutex()};$worker.Dispose()}
        if($reservation){if($reservationOwned){$reservation.ReleaseMutex()};$reservation.Dispose()}
    }
}

Export-ModuleMember -Function Install-CafeHomeStarterDormantPilot
