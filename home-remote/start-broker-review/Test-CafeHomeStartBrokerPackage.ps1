#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$pack=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerPackage.psm1') -DisableNameChecking -PassThru
$verifier=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerApproval.psm1') -DisableNameChecking -PassThru
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeStarterPackageFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $ticket
[void][IO.Directory]::CreateDirectory($fixture)
$utf8=[Text.UTF8Encoding]::new($false)
$cp=New-Object Security.Cryptography.CspParameters(24)
$cp.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
$rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$cp)
$lease=$null
function Assert([bool]$Okay,[string]$Message){if(-not $Okay){throw $Message}}
function Reject([scriptblock]$Call,[string]$Message){
    $denied=$false
    try{$null=& $Call}catch{$denied=$true}
    Assert $denied $Message
}
function Prepare($Plan){return (& $pack {param($p) New-StartBrokerPackageAtRoot $p} $Plan)}
try{
    $exe=Join-Path $fixture 'CafeHomeStartBroker.exe'
    $src=Join-Path $fixture 'Inert.cs'
    $pub=Join-Path $fixture 'pub.xml'
    $out=Join-Path $fixture 'StartBroker'
    [IO.File]::WriteAllText($src,'internal static class Inert { static int Main() { return 95; } }',$utf8)
    [IO.File]::WriteAllText($pub,$rsa.ToXmlString($false),$utf8)
    $csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /warnaserror /target:winexe "/out:$exe" $src
    Assert ($LASTEXITCODE -eq 0) 'Could not build inert PE (never run).'
    $exePin=(Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant()
    $pubPin=(Get-FileHash -LiteralPath $pub).Hash.ToLowerInvariant()
    $plan=@{Executable=$exe;ExePin=$exePin;Publisher=$pub;PublisherPin=$pubPin;Version='2026.12.19.15';Output=$out}
    $bad=@{}+$plan;$bad.ExePin='0'*64
    Reject {Prepare $bad} 'Wrong binary pin accepted.'
    $bad=@{}+$plan;$bad.PublisherPin='0'*64
    Reject {Prepare $bad} 'Wrong publisher pin accepted.'
    $bad=@{}+$plan;$bad.Version='2026.02.31.1'
    Reject {Prepare $bad} 'Invalid calendar date accepted.'
    # Even correctly pinned attempts to supply fixture private XML must be refused.
    $wrong=Join-Path $fixture 'wrong.xml'
    [IO.File]::WriteAllText($wrong,$rsa.ToXmlString($true),$utf8)
    $bad=@{}+$plan;$bad.Publisher=$wrong;$bad.PublisherPin=(Get-FileHash -LiteralPath $wrong).Hash.ToLowerInvariant()
    Reject {Prepare $bad} 'Private key material accepted as publisher.'
    [IO.File]::Delete($wrong)
    Assert (-not [IO.Directory]::Exists($out)) 'Rejected inputs created a package.'
    $r=Prepare $plan
    Assert ($r.Status -ceq 'PreparedUnsigned' -and $r.ExecutableSha256 -ceq $exePin -and $r.PublisherSha256 -ceq $pubPin -and $r.Action -ceq 'start-home-agent') 'Exact unsigned preparation did not match.'
    Assert (@(Get-ChildItem -LiteralPath $out -File).Count -eq 3) 'Unsigned preparation created an unexpected inventory.'
    $cap=Join-Path $out 'starter-capability.json'
    Assert ((Get-FileHash -LiteralPath $cap).Hash.ToLowerInvariant() -ceq $r.ManifestSha256) 'Manifest bytes changed.'
    Reject {Prepare $plan} 'Existing package was overwritten.'
    $signed=$rsa.SignData([IO.File]::ReadAllBytes($cap),[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256'))
    [IO.File]::WriteAllBytes((Join-Path $out 'starter-capability.sig'),$signed)
    $lease=& $verifier {param($path,$pin,$v) Open-CafeHomeStartBrokerApproval $path $pin $v} $out $pubPin $plan.Version
    Assert ($lease.Lease.CanRead -and $lease.Action -ceq 'start-home-agent') 'Disposable downstream verifier did not accept prepared bytes.'
    $lease.Lease.Dispose();$lease=$null
    Reject {New-CafeHomeStartBrokerPackage -ReviewedExecutable $exe -IndependentExecutableSha256 $exePin -PublisherPublicKey $pub -Version $plan.Version -OutputDirectory $out} 'Missing independent review gate accepted.'
    Write-Host 'PASS: offline unsigned preparation, exact downstream disposable signature verification, binary/publisher/date/private-key rejection and no overwrite.'
}finally{
    if($lease){$lease.Lease.Dispose()}
    $rsa.Dispose()
    $absolute=[IO.Path]::GetFullPath($fixture)
    if($absolute -ceq (Join-Path $temp $ticket) -and [IO.Directory]::Exists($absolute) -and
        ((Get-Item -LiteralPath $absolute).Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $absolute -Recurse -Force
    }
}
