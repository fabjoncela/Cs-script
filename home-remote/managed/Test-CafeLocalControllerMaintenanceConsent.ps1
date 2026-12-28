#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -Force -DisableNameChecking -PassThru
$folder=Join-Path ([IO.Path]::GetTempPath()) ('CafeControllerConsent-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($folder)
try{
    & $m {
        param($root)
        $ctx=@{Root=$root}
        $owner='S-1-5-21-111-222-333-1001'
        $pair='a'*64
        $path=Get-CafeLocalControllerConsentPath $ctx
        if(Test-CafeLocalControllerConsentReceipt $ctx $owner $pair){throw 'Missing consent accepted'}
        $bytes=New-CafeLocalControllerConsent $ctx $owner $pair
        [IO.File]::WriteAllBytes($path,$bytes)
        if(-not (Test-CafeLocalControllerConsentReceipt $ctx $owner $pair) -or
           (Test-CafeLocalControllerConsentReceipt $ctx $owner ('b'*64)) -or
           (Test-CafeLocalControllerConsentReceipt $ctx 'S-1-5-21-111-222-333-1002' $pair)){throw 'Consent identity not bound'}
        $bytes[$bytes.Length-8]=$bytes[$bytes.Length-8] -bxor 1
        [IO.File]::WriteAllBytes($path,$bytes)
        if(Test-CafeLocalControllerConsentReceipt $ctx $owner $pair){throw 'Tampered consent accepted'}
        [IO.File]::Delete($path)
        if(Test-CafeLocalControllerConsentReceipt $ctx $owner $pair){throw 'Removed consent accepted'}
    } $folder
    'PASS: saved maintenance consent binds exact owner/pair, rejects tampering and absence; no live configuration touched.'
}finally{
    [IO.File]::Delete((Join-Path $folder 'github-home-controller-maintenance-consent.v1'))
    [IO.Directory]::Delete($folder,$false)
}
