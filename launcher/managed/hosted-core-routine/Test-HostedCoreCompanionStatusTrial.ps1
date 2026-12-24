#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Invoke-HostedCoreCompanionStatusTrial.ps1')
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try{$sid=$identity.User.Value}finally{$identity.Dispose()}
$inputs=@{FixtureRoot='C:\not-a-hosted-fixture';CompanionVersion='2026.12.24.19';CompanionSource=('a'*40);CompanionSha256=('b'*64);CompanionProofSha256=('c'*64)}
foreach($candidate in 'S-1-5-21-1-2-3-1001',$sid){
    $failed=$false
    try{Invoke-HostedCoreCompanionStatusTrial @inputs -ExpectedSid $candidate}catch{$failed=$_.Exception.Message -ceq 'Expected exact throwaway standard-user Windows profile.'}
    if(-not $failed){throw 'Ordinary/wrong user was not refused before the fixture path.'}
}
'PASS: hosted status trial refuses ordinary/wrong Windows user before path/proof access; no desktop, account, task or installed state touched.'
