#Requires -Version 5.1
# Authoritative writer for independently verified, Windows-local enrollment.
# It accepts only a freshly scoped Start capability, not the full pairing token.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Utf=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.Security

function Write-CafeManagedStarterProtectedNew([string]$Root,[string]$Leaf,[byte[]]$Body,[byte[]]$Entropy){
    if([IO.Path]::GetFileName($Root) -cne 'HomeStarter' -or $Leaf -cnotin @('starter-scoped.v1','starter-enrollment.v1')){throw 'Invalid fixed Starter enrollment output.'}
    $target=Join-Path $Root $Leaf
    & $script:Core {param($p,$f) Assert-CafeManagedPath $p -Directory; Assert-CafeManagedPath $f -MayBeMissing} $Root $target
    $data=[Security.Cryptography.ProtectedData]::Protect($Body,$Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $tmp=Join-Path $Root ('.starter-enroll-'+[guid]::NewGuid().ToString('N'))
    $hold=[IO.FileStream]::new($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)
    try{
        try{$hold.Write($data,0,$data.Length);$hold.Flush($true)}finally{$hold.Dispose()}
        [IO.File]::Move($tmp,$target)
    }finally{if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}
}

function Initialize-CafeManagedStarterProofEnrollment($Authority,$Slot,
    [Security.SecureString]$NewScopedToken,[scriptblock]$HasCurrentLocalConsent,[scriptblock]$ObserveExactNativeHealth){
    $lease=$null;$scopedWritten=$false
    try{
        if(-not $Authority -or $Authority.Status -cne 'VerifiedLocalStarterEnrollmentAuthorized' -or
           $Authority.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $Authority.Controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Authority.PairTag -cnotmatch '\A[a-f0-9]{64}\z' -or
           $Authority.Origin -cnotmatch '\Ahttps://[a-z0-9-]+\.[a-z0-9-]+\.ts\.net(?::[1-9][0-9]{0,4})?\z' -or
           $NewScopedToken -isnot [Security.SecureString] -or -not $NewScopedToken.IsReadOnly() -or $NewScopedToken.Length -ne 43 -or
           -not $Slot -or $Slot.Status -cne 'DormantSeedProofVerifiedHeld' -or $Slot.Family -cne 'Starter' -or
           $Slot.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or $Slot.ExeSha -cnotmatch '\A[a-f0-9]{64}\z' -or
           -not (& $HasCurrentLocalConsent)){return 'NotAuthorized'}
        $root=$Authority.Root
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Slot.Version
        $exe=Join-Path $root ('slots\'+$Slot.Version+'\CafeHomeStartBroker.exe')
        if($Slot.Exe -isnot [IO.FileStream] -or $Slot.Exe.Name -ine $exe -or
           -not $Slot.Exe.CanRead -or $Slot.Exe.CanWrite){return 'NotAuthorized'}
        $guard=Join-Path $root 'starter-activation.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $guard
        $lease=[IO.FileStream]::new($guard,'OpenOrCreate','ReadWrite','None')
        foreach($name in @('starter-scoped.v1','starter-enrollment.v1','StarterOff')){
            if(& $script:Core {param($p) Test-CafeManagedExists $p} (Join-Path $root $name)){return 'AlreadyExistsOrOff'}
        }
        if(-not (& $HasCurrentLocalConsent)){return 'NotAuthorized'}
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        # A helper's prepare-check is never accepted as a running/paired
        # witness. Only the native supervisor can provide exact live proof.
        $w=& $ObserveExactNativeHealth $Slot $nonce
        if(-not $w -or $w.Status -cne 'ObservedExactStarterReceiverReady' -or $w.Version -cne $Slot.Version -or
           $w.SourceSha -cne $Slot.SourceSha -or $w.ExeSha -cne $Slot.ExeSha -or $w.PairTag -cne $Authority.PairTag -or
           $w.Nonce -cne $nonce -or $w.ReadyWithoutStart -isnot [bool] -or -not $w.ReadyWithoutStart -or
           -not (& $HasCurrentLocalConsent)){return 'LiveReceiverNotVerified'}
        $literal=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($NewScopedToken)
        try{
            $value=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($literal)
            if($value -cnotmatch '\A[A-Za-z0-9_-]{43}\z'){return 'NotAuthorized'}
            $row=[ordered]@{schema=1;scope='CafeGitHubHomeStarterScoped';owner=$Authority.Owner;controller=$Authority.Controller;
                pairTag=$Authority.PairTag;origin=$Authority.Origin;token=$value}
            $tokenBytes=$script:Utf.GetBytes((ConvertTo-Json -InputObject $row -Compress))
        }finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($literal);$value=$null;$row=$null}
        $bind=('{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$Authority.Owner,$Authority.Controller,$Authority.PairTag)
        try{Write-CafeManagedStarterProtectedNew $root 'starter-scoped.v1' $tokenBytes ($script:Utf.GetBytes('CafeGitHubStarterScoped-v1|'+$bind))}
        finally{[Array]::Clear($tokenBytes,0,$tokenBytes.Length)}
        $scopedWritten=$true
        if(-not (& $HasCurrentLocalConsent) -or [IO.File]::Exists((Join-Path $root 'StarterOff'))){return 'ScopedReceiptInert'}
        $enroll=[ordered]@{schema=1;scope='CafeGitHubHomeStarterEnrollment';owner=$Authority.Owner;controller=$Authority.Controller;pairTag=$Authority.PairTag;
            protocol='VerifiedHomeStarterHostV1';version=$Slot.Version;source=$Slot.SourceSha;seedSha=$Slot.ExeSha}
        Write-CafeManagedStarterProtectedNew $root 'starter-enrollment.v1' ($script:Utf.GetBytes((ConvertTo-Json -InputObject $enroll -Compress))) ($script:Utf.GetBytes('CafeGitHubStarterEnrollment-v1|'+$bind))
        return 'ProtectedStarterEnrollmentCommitted'
    }catch{
        if($scopedWritten){return 'ScopedReceiptInert'}
        return 'EnrollmentUnconfirmed'
    }finally{if($lease){$lease.Dispose()}}
}
Export-ModuleMember -Function @()
