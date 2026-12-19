#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerApproval.psm1') -DisableNameChecking -PassThru
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeStarterApprovalFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $ticket
$root=Join-Path $fixture 'StartBroker'
$null=New-Item -ItemType Directory -Path $root
function Assert([bool]$Okay,[string]$Message){if(-not $Okay){throw $Message}}
function Reject([scriptblock]$Call,[string]$Message){
    $denied=$false
    $opened=$null
    try{$opened=& $Call}catch{$denied=$true}
    finally{if($opened){$opened.Lease.Dispose()}}
    Assert $denied $Message
}
$utf8=[Text.UTF8Encoding]::new($false)
$keys=New-Object Security.Cryptography.CspParameters(24)
$keys.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
$rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$keys)
$valid=$null
try{
    $exe=Join-Path $root 'CafeHomeStartBroker.exe'
    $source=Join-Path $fixture 'Inert.cs'
    [IO.File]::WriteAllText($source,'internal static class Inert { static int Main() { return 95; } }',$utf8)
    $csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /warnaserror /target:winexe "/out:$exe" $source
    Assert ($LASTEXITCODE -eq 0) 'Could not compile inert PE fixture (never invoked).'
    $pub=Join-Path $root 'starter-publisher.xml'
    $json=Join-Path $root 'starter-capability.json'
    $sig=Join-Path $root 'starter-capability.sig'
    [IO.File]::WriteAllText($pub,$rsa.ToXmlString($false),$utf8)
    $pin=(Get-FileHash -LiteralPath $pub).Hash.ToLowerInvariant()
    $version='2026.12.19.1'
    $signed=[ordered]@{schema=1;scope='CafeHomeStartBroker';action='start-home-agent';version=$version
        sha256=(Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant();bytes=(Get-Item -LiteralPath $exe).Length}
    function Sign-Fixture([string]$Raw){
        $bytes=$utf8.GetBytes($Raw)
        [IO.File]::WriteAllBytes($json,$bytes)
        [IO.File]::WriteAllBytes($sig,$rsa.SignData($bytes,[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')))
    }
    function Verify-Fixture([string]$Pin=$pin,[string]$Version=$version,[string]$Dir=$root){
        return (& $module {param($r,$p,$v) Open-CafeHomeStartBrokerApproval $r $p $v} $Dir $Pin $Version)
    }
    $raw=$signed|ConvertTo-Json -Compress
    Sign-Fixture $raw
    $valid=Verify-Fixture
    Assert ($valid.Action -ceq 'start-home-agent' -and $valid.Version -ceq $version -and $valid.Executable -ceq $exe -and $valid.Lease.CanRead) 'Exact fixture capability approved without launching.'
    $locked=$false
    try{$candidate=[IO.FileStream]::new($exe,'Open','Write','ReadWrite');$candidate.Dispose()}
    catch [IO.IOException]{$locked=($_.Exception.HResult -band 65535) -eq 32}
    Assert $locked 'Verified binary must be held against in-place write.'
    $valid.Lease.Dispose();$valid=$null
    Reject {Verify-Fixture -Pin ('0'*64)} 'Changed pinned publisher must fail.'
    Reject {Verify-Fixture -Version '2026.12.19.2'} 'The server cannot choose an older version.'
    Reject {Verify-Fixture -Dir $fixture} 'Unapproved fixed folder must fail.'
    Sign-Fixture ($raw.Replace('start-home-agent','run-script'))
    Reject {Verify-Fixture} 'Correct signature cannot authorize arbitrary capability.'
    Sign-Fixture ($raw.Replace('"bytes":','"command":"ignored.exe","bytes":'))
    Reject {Verify-Fixture} 'Unknown command fields must be rejected even if signed.'
    Sign-Fixture ($raw.Replace('"schema":1','"schema":1,"schema":1'))
    Reject {Verify-Fixture} 'Duplicate signed keys must be rejected.'
    Sign-Fixture $raw
    $changed=[IO.File]::ReadAllBytes($sig);$changed[0]=$changed[0] -bxor 1
    [IO.File]::WriteAllBytes($sig,$changed)
    Reject {Verify-Fixture} 'Detached signature tamper must fail.'
    Sign-Fixture $raw
    $changedExe=[IO.File]::ReadAllBytes($exe)
    $changedExe[$changedExe.Length-1]=$changedExe[$changedExe.Length-1] -bxor 1
    [IO.File]::WriteAllBytes($exe,$changedExe)
    Reject {Verify-Fixture} 'Executable digest tamper must fail.'
    $prior=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        Reject {Open-CafeHomeStartBroker -AuthorizedWindowsOwnerSid 'S-1-5-21-1-2-3-1001' -IndependentPublisherPin $pin -ExpectedInstalledVersion $version -ExplicitLocalOptIn} 'Test mode cannot open live Home files.'
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$prior}
    Write-Host 'Home start-only approval fixture passed: real signature/PE, scope/version binding and a held installer file. No app executed.'
}finally{
    if($valid){$valid.Lease.Dispose()}
    $rsa.Dispose()
    if([IO.Path]::GetFullPath($fixture) -ceq (Join-Path $temp $ticket) -and [IO.Directory]::Exists($fixture)){
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
}
