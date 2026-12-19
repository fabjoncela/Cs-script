#Requires -Version 5.1
# This module validates generic rollout eligibility and creates protected local
# receipt bytes. It intentionally does not write a receipt or activate routes.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:approval=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerApproval.psm1') -DisableNameChecking -PassThru

function Read-CafeGenericHomeRolloutAtRoot {
    param([string]$Root,[string]$PublisherPin,[string]$AuthenticatedControllerSha256,
          [Collections.Generic.List[IO.FileStream]]$Handles)
    $read=& $script:approval {Get-Item Function:Get-CafeControllerFile}
    $digest=& $script:approval {Get-Item Function:Get-CafeControllerDigest}
    $fields=& $script:approval {Get-Item Function:Assert-CafeHomeApprovalFields}
    $hex=& $script:approval {Get-Item Function:Test-CafeControllerHex}
    $inputRoot=Join-Path $Root 'home-setup-input'
    $public=& $read (Join-Path $Root 'entry\home-setup-publisher.xml') 8192 $Handles
    if((& $digest $public) -cne $PublisherPin){throw 'Unexpected rollout publisher.'}
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $xml=$utf.GetString($public).TrimStart([char]0xfeff).Trim()
    if($xml -cnotmatch '\A<RSAKeyValue>\s*<Modulus>[A-Za-z0-9+/=\s]+</Modulus>\s*<Exponent>AQAB</Exponent>\s*</RSAKeyValue>\z'){
        throw 'Generic rollout requires public-only RSA XML.'
    }
    $raw=& $read (Join-Path $inputRoot 'home-setup-rollout-policy.json') 32768 $Handles
    $signature=& $read (Join-Path $inputRoot 'home-setup-rollout-policy.sig') 512 $Handles
    $rsa=[Security.Cryptography.RSACng]::new()
    try{
        $rsa.FromXmlString($xml)
        if($rsa.KeySize -lt 3072 -or $signature.Length -ne ($rsa.KeySize / 8) -or
           -not $rsa.VerifyData($raw,$signature,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){
            throw 'Generic rollout signature mismatch.'
        }
    }finally{$rsa.Dispose()}
    $v=$utf.GetString($raw)|ConvertFrom-Json -ErrorAction Stop
    & $fields $v @('schema','scope','controllerSha256','runtimeVersion','runtimeManifestSha256','homeBootstrapManifestSha256','legacy')
    if($v.schema -isnot [int] -or $v.schema -ne 1 -or $v.scope -cne 'CafeHomeGenericRolloutApproval' -or
       $v.controllerSha256 -isnot [string] -or $v.controllerSha256 -cne $AuthenticatedControllerSha256 -or
       $v.runtimeVersion -isnot [string] -or $v.runtimeVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       -not (& $hex $v.runtimeManifestSha256) -or -not (& $hex $v.homeBootstrapManifestSha256) -or
       $v.legacy -isnot [array] -or $v.legacy.Count -lt 1 -or $v.legacy.Count -gt 24){
        throw 'Unexpected generic rollout approval.'
    }
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($release in $v.legacy){
        & $fields $release @('launcherSha256','signInArgumentsSha256')
        if(-not (& $hex $release.launcherSha256) -or -not (& $hex $release.signInArgumentsSha256) -or
           -not $seen.Add($release.launcherSha256+':'+$release.signInArgumentsSha256)){
            throw 'Invalid or repeated legacy rollout rule.'
        }
    }
    $releaseDirectory=Join-Path $inputRoot 'release'
    $bootstrapDirectory=Join-Path $inputRoot 'bootstrap'
    $runtimeManifest=& $read (Join-Path $releaseDirectory 'cafe-home-runtime.manifest.json') 65536 $Handles
    $bootstrapManifest=& $read (Join-Path $bootstrapDirectory 'cafe-bootstrap.manifest.json') 65536 $Handles
    if((& $digest $runtimeManifest) -cne $v.runtimeManifestSha256 -or
       (& $digest $bootstrapManifest) -cne $v.homeBootstrapManifestSha256){
        throw 'The approved Home artifact manifests do not match the local inputs.'
    }
    return [pscustomobject]@{Root=$Root;ControllerSha256=$AuthenticatedControllerSha256;RolloutSha256=(& $digest $raw)
        RuntimeVersion=$v.runtimeVersion;RuntimeManifestSha256=$v.runtimeManifestSha256;BootstrapManifestSha256=$v.homeBootstrapManifestSha256
        ReleaseDirectory=$releaseDirectory;BootstrapDirectory=$bootstrapDirectory;Legacy=$v.legacy}
}

function Read-CafeGenericHomeRollout {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][AllowEmptyCollection()][Collections.Generic.List[IO.FileStream]]$Handles
    )
    # Only the installed native controller may originate this identity. There is
    # no launch argument that sets it. Both the rollout and host are authenticated.
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){throw 'Unexpected local profile.'}
    return (Read-CafeGenericHomeRolloutAtRoot (Join-Path $local 'CafeLauncher\Managed') '150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba' $AuthenticatedControllerSha256 $Handles)
}

function Get-CafeGenericHomeConsentRecord {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$AuthenticatedRollout,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][string]$VerifiedPairedLauncherPath,
        [Parameter(Mandatory)][AllowEmptyCollection()][Collections.Generic.List[IO.FileStream]]$Handles,
        [Parameter(Mandatory)][bool]$OwnedTaskPresent,
        [AllowEmptyString()][string]$ObservedLegacyArguments=''
    )
    if($VerifiedPairedLauncherPath -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>"|%!?*^&]+\\[cC][aA][fF][eE][A-Za-z0-9 ._()-]*\.[bB][aA][tT]\z' -or
       $VerifiedPairedLauncherPath.StartsWith(($AuthenticatedRollout.Root+'\'),[StringComparison]::OrdinalIgnoreCase)){
        throw 'Unexpected legacy Cafe launcher path.'
    }
    $read=& $script:approval {Get-Item Function:Get-CafeControllerFile}
    $digest=& $script:approval {Get-Item Function:Get-CafeControllerDigest}
    $launcher=& $read $VerifiedPairedLauncherPath 4MB $Handles
    $launcherSha=& $digest $launcher
    $trusted=@($AuthenticatedRollout.Legacy|Where-Object {$_.launcherSha256 -ceq $launcherSha})
    if(-not $trusted.Count){throw 'The local launcher is not in the signed rollout allowlist.'}
    if($OwnedTaskPresent){
        if(-not $ObservedLegacyArguments -or $ObservedLegacyArguments.Length -gt 12000){throw 'Existing sign-in task is not recognized.'}
        $observed=& $digest ([Text.UTF8Encoding]::new($false,$true).GetBytes($ObservedLegacyArguments))
        $trusted=@($trusted|Where-Object {$_.signInArgumentsSha256 -ceq $observed})
        if($trusted.Count -ne 1){throw 'Existing sign-in task does not match an independently approved action.'}
    }elseif($ObservedLegacyArguments){throw 'An absent task must not provide arguments.'}
    # The observed task can only select a member of the publisher-signed list.
    # A later route adapter must independently verify native task ownership and
    # fixed executable/trigger/settings; absence is retained, never authorized to create.
    $approvedArguments=$trusted[0].signInArgumentsSha256
    $receipt=[ordered]@{schema=1;scope='CafeHomeLocalEnrollment';ownerSid=$OwnerSid;rolloutSha256=$AuthenticatedRollout.RolloutSha256
        controllerSha256=$AuthenticatedRollout.ControllerSha256;legacyLauncherPath=$VerifiedPairedLauncherPath
        legacyLauncherSha256=$launcherSha;legacySignInArgumentsSha256=$approvedArguments;ownedTaskPresent=$OwnedTaskPresent}
    return $receipt
}

function Protect-CafeGenericHomeConsentRecord($Record) {
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $entropy=$utf.GetBytes(('CafeLauncher.HomeLocalEnrollment.v1:'+$Record.rolloutSha256))
    Add-Type -AssemblyName System.Security
    [byte[]]$plain=$utf.GetBytes((ConvertTo-Json -InputObject $Record -Compress))
    return ,([Security.Cryptography.ProtectedData]::Protect($plain,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
}

function Get-CafeGenericHomeConsentBytes {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$AuthenticatedRollout,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][string]$VerifiedPairedLauncherPath,
        [Parameter(Mandatory)][AllowEmptyCollection()][Collections.Generic.List[IO.FileStream]]$Handles,
        [Parameter(Mandatory)][bool]$OwnedTaskPresent,
        [AllowEmptyString()][string]$ObservedLegacyArguments='',
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    if(-not $ExplicitConsent){throw 'Explicit local Home migration consent is required.'}
    $record=Get-CafeGenericHomeConsentRecord $AuthenticatedRollout $OwnerSid $VerifiedPairedLauncherPath $Handles $OwnedTaskPresent $ObservedLegacyArguments
    return ,(Protect-CafeGenericHomeConsentRecord $record)
}

function Confirm-CafeGenericHomeEnrollmentAtRoot {
    param(
        $AuthenticatedRollout,[string]$OwnerSid,[string]$VerifiedPairedLauncherPath,
        [Collections.Generic.List[IO.FileStream]]$Handles,[bool]$OwnedTaskPresent,[string]$ObservedLegacyArguments,
        [ValidateSet('Prepare','Verify')][string]$Mode,[bool]$ExplicitConsent
    )
    if($Mode -cnotin @('Prepare','Verify')){throw 'Unexpected enrollment receipt operation.'}
    if($Mode -ceq 'Prepare' -and -not $ExplicitConsent){throw 'Explicit local Home migration consent is required.'}
    $record=Get-CafeGenericHomeConsentRecord $AuthenticatedRollout $OwnerSid $VerifiedPairedLauncherPath $Handles $OwnedTaskPresent $ObservedLegacyArguments
    $read=& $script:approval {Get-Item Function:Get-CafeControllerFile}
    $digest=& $script:approval {Get-Item Function:Get-CafeControllerDigest}
    $safePath=& $script:approval {Get-Item Function:Assert-CafeControllerPath}
    $parent=Join-Path $AuthenticatedRollout.Root 'home-setup-input'
    $null=& $safePath $parent $true
    $path=Join-Path $parent 'home-setup-enrollment.bin'
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $entropy=$utf.GetBytes(('CafeLauncher.HomeLocalEnrollment.v1:'+$record.rolloutSha256))
    [byte[]]$expected=$utf.GetBytes((ConvertTo-Json -InputObject $record -Compress))
    $present=$true
    try{$null=[IO.File]::GetAttributes($path)}
    catch [IO.FileNotFoundException]{$present=$false}

    if(-not $present){
        if($Mode -ceq 'Verify'){throw 'No protected Home enrollment receipt was found.'}
        $encrypted=Protect-CafeGenericHomeConsentRecord $record
        if($encrypted.Length -lt 1 -or $encrypted.Length -gt 16384){throw 'Home receipt exceeded its file limit.'}
        $stage=Join-Path $parent ('.home-setup-enrollment-'+[guid]::NewGuid().ToString('N'))
        $created=$false
        try{
            $writer=[IO.FileStream]::new($stage,'CreateNew','Write','None')
            $created=$true
            try{$writer.Write($encrypted,0,$encrypted.Length);$writer.Flush($true)}
            finally{$writer.Dispose()}
            # Non-overwriting atomic publication in the existing fixed parent.
            # A race is not approval to replace or remove another receipt.
            $null=& $safePath $parent $true
            [IO.File]::Move($stage,$path)
            $created=$false
        }finally{if($created){[IO.File]::Delete($stage)}}
    }

    # Compare the complete previous plaintext against a newly constructed record
    # using fresh signed metadata and live verified local observations; DPAPI alone
    # is not proof that the prior observations are still valid.
    [byte[]]$protected=& $read $path 16384 $Handles
    Add-Type -AssemblyName System.Security
    try{
        [byte[]]$unprotected=[Security.Cryptography.ProtectedData]::Unprotect(
            $protected,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    }catch{throw 'The protected enrollment receipt is invalid for this policy and Windows account.'}
    if($unprotected.Length -ne $expected.Length -or (& $digest $unprotected) -cne (& $digest $expected)){
        throw 'The saved Home enrollment does not match the currently approved local inputs.'
    }
    $status=if(-not $present){'Prepared'}else{'Verified'}
    return [pscustomobject]@{Status=$status;OwnerSid=$record.ownerSid;LegacyLauncherPath=$record.legacyLauncherPath
        LegacyLauncherSha256=$record.legacyLauncherSha256;LegacySignInArgumentsSha256=$record.legacySignInArgumentsSha256
        OwnedTaskPresent=$record.ownedTaskPresent;RolloutSha256=$record.rolloutSha256}
}

function Confirm-CafeGenericHomeEnrollment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][string]$VerifiedPairedLauncherPath,
        [Parameter(Mandatory)][AllowEmptyCollection()][Collections.Generic.List[IO.FileStream]]$Handles,
        [Parameter(Mandatory)][bool]$OwnedTaskPresent,
        [AllowEmptyString()][string]$ObservedLegacyArguments='',
        [ValidateSet('Prepare','Verify')][string]$Mode='Verify',
        [switch]$ExplicitConsent
    )
    # The authenticated controller is responsible for obtaining these exact
    # observations from the paired profile and scoped task adapter; callers
    # may not supply them from native arguments, mutable task output alone,
    # or a web request. Receipt verification never authorizes startup by itself.
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or
           $identity.IsSystem -or $identity.User.Value -cne $OwnerSid -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Enrollment requires the non-elevated paired Windows account.'
        }
    }finally{$identity.Dispose();$self.Dispose()}
    $verified=Read-CafeGenericHomeRollout -AuthenticatedControllerSha256 $AuthenticatedControllerSha256 -Handles $Handles
    return (Confirm-CafeGenericHomeEnrollmentAtRoot $verified $OwnerSid $VerifiedPairedLauncherPath $Handles $OwnedTaskPresent $ObservedLegacyArguments $Mode $ExplicitConsent.IsPresent)
}

Export-ModuleMember -Function Read-CafeGenericHomeRollout,Get-CafeGenericHomeConsentBytes,Confirm-CafeGenericHomeEnrollment
