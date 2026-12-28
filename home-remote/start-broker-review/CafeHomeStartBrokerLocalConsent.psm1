#Requires -Version 5.1
# Review-only producer for a trusted local opt-in. No HTTP, task, or process.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$managed=Join-Path $PSScriptRoot '..\managed'
$script:Provision=Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:Iteration=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerIteration.psm1') -DisableNameChecking -PassThru
$null=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerApproval.psm1') -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.Security

function Write-CafeStarterNewRecord([string]$Directory,[string]$Name,[byte[]]$Bytes){
    if($Name -cnotin @('starter-scoped.json','starter-consent.bin','StarterOff')){throw 'Unexpected local record name.'}
    $directory=& $script:Provision {param($x) Resolve-Artifact $x $true} $Directory
    if([IO.Path]::GetFileName($directory) -cne 'StartBroker'){throw 'Expected the approved starter directory.'}
    $f=Join-Path $directory $Name
    $temp=Join-Path $directory ('.starter-write-'+[guid]::NewGuid().ToString('N'))
    try{
        $stream=[IO.FileStream]::new($temp,'CreateNew','Write','None')
        try{$stream.Write($Bytes,0,$Bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        [IO.File]::Move($temp,$f)
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
function Save-CafeStarterLocalOptInRecords($Policy,[Security.SecureString]$ScopedBearer){
    if(-not $Policy.ExplicitOptIn -or $Policy.PairTag -cnotmatch '\A[a-f0-9]{64}\z' -or
       $Policy.AgentHash -cnotmatch '\A[a-f0-9]{64}\z' -or $Policy.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       $Policy.Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or $null -eq $ScopedBearer -or $ScopedBearer.Length -ne 43){
        throw 'Explicit local consent, exact local binding and an opaque scoped bearer are required.'
    }
    $iteration=$script:Iteration
    $origin=& $iteration {param($s) ConvertTo-CafeStarterOrigin $s} $Policy.Origin
    $keyEntropy=& $iteration {param($o,$p,$s) return ,(Get-CafeStarterEntropy $o $p $s)} $Policy.Origin $Policy.PairTag $Policy.Owner
    $root=& $script:Provision {param($x) Resolve-Artifact $x $true} $Policy.Root
    if([IO.Path]::GetFileName($root) -cne 'StartBroker'){throw 'Unexpected starter state directory.'}
    foreach($name in @('StarterOff','starter-scoped.json','starter-consent.bin','starter-lifecycle.bin')){
        if(Test-Path -LiteralPath (Join-Path $root $name)){
            throw 'An existing or disabled starter needs separately verified cleanup, not silent re-enrollment.'
        }
    }
    [byte[]]$plain=[byte[]]::new(43)
    $ptr=[IntPtr]::Zero
    try{
        $ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($ScopedBearer)
        for($i=0;$i -lt $plain.Length;$i++){
            $code=[Runtime.InteropServices.Marshal]::ReadInt16($ptr,$i*2)
            if(-not (($code -ge 65 -and $code -le 90) -or ($code -ge 97 -and $code -le 122) -or
                ($code -ge 48 -and $code -le 57) -or $code -in @(45,95))){throw 'Starter bearer must be an opaque URL-safe token.'}
            $plain[$i]=[byte]$code
        }
        $protected=[Security.Cryptography.ProtectedData]::Protect($plain,$keyEntropy,
            [Security.Cryptography.DataProtectionScope]::CurrentUser)
    }finally{
        if($ptr -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)}
        [Array]::Clear($plain,0,$plain.Length)
    }
    $scoped=[ordered]@{schema=1;scope='CafeHomeStarterCredential';origin=$Policy.Origin;pairTag=$Policy.PairTag;ownerSid=$Policy.Owner
        protectedToken=[Convert]::ToBase64String($protected)}
    $consent=[ordered]@{schema=1;scope='CafeHomeStarterConsent';ownerSid=$Policy.Owner;pairTag=$Policy.PairTag
        origin=$Policy.Origin;agentSha256=$Policy.AgentHash;enabled=$true}
    $consentEntropy=$script:Utf8.GetBytes('CafeHomeStarterLocal.1|consent|'+$Policy.Owner+'|'+$Policy.Version)
    $protectedConsent=[Security.Cryptography.ProtectedData]::Protect(
        $script:Utf8.GetBytes(($consent|ConvertTo-Json -Compress)), $consentEntropy,
        [Security.Cryptography.DataProtectionScope]::CurrentUser)
    Write-CafeStarterNewRecord $root 'starter-scoped.json' ($script:Utf8.GetBytes(($scoped|ConvertTo-Json -Compress)))
    # Publish consent last. If a crash happens first, the scoped credential is
    # inert and retained for separately verified cleanup rather than overwritten.
    if(Test-Path -LiteralPath (Join-Path $root 'StarterOff')){throw 'Local opt-out takes precedence over enrollment.'}
    Write-CafeStarterNewRecord $root 'starter-consent.bin' $protectedConsent
    if(Test-Path -LiteralPath (Join-Path $root 'StarterOff')){throw 'Local opt-out takes precedence over enrollment.'}
    return 'RecordsPreparedNotStarted'
}
function Set-CafeStarterLocalOffBarrier([string]$Directory){
    # Record local opt-out before any server revocation or startup cleanup.
    # Paired state, task settings and the DPAPI credential are not deleted here.
    $root=& $script:Provision {param($x) Resolve-Artifact $x $true} $Directory
    if([IO.Path]::GetFileName($root) -cne 'StartBroker'){throw 'Unexpected starter state directory.'}
    $barrier=Join-Path $root 'StarterOff'
    if(-not (Test-Path -LiteralPath $barrier)){
        try{Write-CafeStarterNewRecord $root 'StarterOff' ($script:Utf8.GetBytes('Disabled locally.'))}
        catch [IO.IOException]{if(-not (Test-Path -LiteralPath $barrier)){throw}}
    }
    return 'LocalOptOutRecorded'
}
function Initialize-CafeHomeStarterLocalOptIn {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$AuthorizedWindowsOwnerSid,
          [Parameter(Mandatory)][string]$IndependentPublisherPin,
          [Parameter(Mandatory)][string]$ExpectedStarterVersion,
          [Parameter(Mandatory)][string]$ApprovedPrivateOrigin,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedCurrentPairTag,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedAgentSha256,
          [Parameter(Mandatory)][Security.SecureString]$EnrolledScopedStarterBearer,
          [Parameter(Mandatory)][switch]$ExplicitLocalOptIn)
    # Only the future trusted and authenticated local installer/Settings
    # controller may call this after consent and scoped enrollment. No lifecycle
    # witness, arbitrary launch command, or scheduled task is created here.
    if(-not $ExplicitLocalOptIn){throw 'Explicit local opt-in is required.'}
    $opened=Open-CafeHomeStartBroker -AuthorizedWindowsOwnerSid $AuthorizedWindowsOwnerSid -IndependentPublisherPin $IndependentPublisherPin -ExpectedInstalledVersion $ExpectedStarterVersion -ExplicitLocalOptIn
    try{
        $root=[IO.Path]::GetDirectoryName($opened.Executable)
        $pairTag=& $script:Provision {
            param($r)
            $pair=Join-Path ([IO.Path]::GetDirectoryName($r)) 'Device.json'
            return (Get-ArtifactHash (Read-Artifact $pair 256KB))
        } $root
        if($pairTag -cne $ExpectedCurrentPairTag){throw 'Pairing changed before local starter consent.'}
        $policy=@{Root=$root;Owner=$AuthorizedWindowsOwnerSid;Origin=$ApprovedPrivateOrigin;PairTag=$pairTag
            AgentHash=$ApprovedAgentSha256;Version=$ExpectedStarterVersion;ExplicitOptIn=$true}
        return (Save-CafeStarterLocalOptInRecords $policy $EnrolledScopedStarterBearer)
    }finally{$opened.Lease.Dispose()}
}
function Disable-CafeHomeStarterLocal {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$AuthorizedWindowsOwnerSid,
          [Parameter(Mandatory)][switch]$ExplicitLocalOptOut)
    if(-not $ExplicitLocalOptOut -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){throw 'Explicit local choice is required.'}
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $process=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($identity.IsSystem -or $identity.User.Value -cne $AuthorizedWindowsOwnerSid -or $process.SessionId -eq 0 -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Local opt-out must come from the ordinary signed-in Windows owner.'
        }
    }finally{$process.Dispose();$identity.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){throw 'Unexpected local profile boundary.'}
    $root=Join-Path $local 'CafeLauncher\HomeRemote\StartBroker'
    if(-not (Test-Path -LiteralPath $root)){return 'StarterNotInstalled'}
    return (Set-CafeStarterLocalOffBarrier $root)
}

Export-ModuleMember -Function Initialize-CafeHomeStarterLocalOptIn,Disable-CafeHomeStarterLocal
