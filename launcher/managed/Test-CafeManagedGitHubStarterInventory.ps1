
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression
$runtime=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking -Force
$proof=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$utf=[Text.UTF8Encoding]::new($false,$true)
function Hash([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Test-Truth([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
function Reject([scriptblock]$Attempt,[string]$Label){
    $denied=$false
    try{$null=& $Attempt}catch{$denied=$true}
    Test-Truth $denied ('Accepted invalid Starter artifact: '+$Label)
}
$version='2026.12.24.1'
$min='2026.12.23.4'
$commit='7'*40
$policy=& $runtime {param($v,$m,$src) Get-CafeGitHubRuntimePolicy Starter $v $m $src} $version $min $commit
$homePolicy=& $runtime {param($v,$m,$src) Get-CafeGitHubRuntimePolicy Home $v $m $src} $version $min $commit
$flags=& $proof {param($p) Get-CafeAttestationArguments $p 'C:\CafeFixture\cafe-starter-runtime.zip' 'C:\CafeFixture\trusted-root.jsonl' 'C:\CafeFixture\runtime-proof.jsonl'} $policy
Test-Truth ($policy.workflow -ceq '.github/workflows/cafe-starter-github-release.yml' -and $policy.workflow -cne $homePolicy.workflow -and
    $policy.sourceRef -ceq ('refs/tags/cafe-github-starter-v'+$version) -and $flags -ccontains '--deny-self-hosted-runners' -and
    $flags -ccontains $commit -and $flags -ccontains $policy.sourceRef -and $flags -ccontains ('fabjoncela/Cs-script/'+$policy.workflow)) 'Starter proof is not independently pinned to its reviewed immutable source.'
Reject {& $runtime {param($v,$s) Get-CafeGitHubRuntimePolicy Starter $v $v $s} $version $commit} 'equal source version'
Reject {& $runtime {param($v,$m) Get-CafeGitHubRuntimePolicy Starter $v $m 'other'} $version $min} 'arbitrary commit'
$leaf='CafeHomeStartBroker.exe'
$exe=[byte[]]::new(128)
$exe[0]=0x4d;$exe[1]=0x5a;$exe[0x3c]=0x40;$exe[0x40]=0x50;$exe[0x41]=0x45
function New-Archive([string[]]$Names,[byte[]]$Image,[int]$Attributes=0){
    $memory=[IO.MemoryStream]::new()
    $zip=$null
    try{
        $zip=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Create,$true)
        try{
            foreach($name in $Names){
                $entry=$zip.CreateEntry($name)
                $entry.ExternalAttributes=$Attributes
                $stream=$entry.Open()
                try{$stream.Write($Image,0,$Image.Length)}finally{$stream.Dispose()}
            }
        }finally{$zip.Dispose();$zip=$null}
        return ,$memory.ToArray()
    }finally{if($zip){$zip.Dispose()};$memory.Dispose()}
}
function New-Manifest([byte[]]$Archive,[byte[]]$Image){
    return [ordered]@{schema=1;family='HomeStarter';controllerProtocol='VerifiedHomeStarterHostV1';version=$version;
         packageSha256=(Hash $Archive);packageBytes=$Archive.Length;files=@(@{name=$leaf;sha256=(Hash $Image);bytes=$Image.Length})}
}
function Open-Inventory([byte[]]$Archive,$Manifest){
    $json=if($Manifest -is [string]){$Manifest}else{ConvertTo-Json -InputObject $Manifest -Compress}
    & $runtime {param($m,$p,$v) Read-CafeGitHubStarterCandidateInventory $m $p $v} ($utf.GetBytes($json)) $Archive $version
}
$zip=New-Archive @($leaf) $exe
$manifest=New-Manifest $zip $exe
$proofBytes=$utf.GetBytes('inert proof fixture')
$manifestBytes=$utf.GetBytes((ConvertTo-Json -InputObject $manifest -Compress))
$assetBytes=@{'cafe-starter-runtime.manifest.json'=$manifestBytes;'cafe-starter-runtime.zip'=$zip;'runtime-proof.jsonl'=$proofBytes}
$assets=@{}
foreach($name in $assetBytes.Keys){$assets[$name]=@{Name=$name;Bytes=$assetBytes[$name].Length;Sha256=(Hash $assetBytes[$name])}}
$offer=@{Status='ImmutableReleaseLocatedNotVerified';Family='Starter';Version=$version;SourceSha=$commit;
         Tag=('cafe-github-starter-v'+$version);Assets=$assets}
function Check-Immutable($o,[byte[]]$pm,[byte[]]$pz,[byte[]]$pp){
    & $runtime {param($o,$v,$s,$m,$z,$p) Assert-CafeStarterImmutableBytes $o $v $s $m $z $p} $o $version $commit $pm $pz $pp
}
Check-Immutable $offer $manifestBytes $zip $proofBytes
Reject {Check-Immutable $offer $manifestBytes $zip ($utf.GetBytes('different proof'))} 'proof bytes differ from locked release'
$foreign=$offer.Clone();$foreign.Family='Home'
Reject {Check-Immutable $foreign $manifestBytes $zip $proofBytes} 'cross-family immutable offer'
$foreign=$offer.Clone();$foreign.SourceSha='0'*40
Reject {Check-Immutable $foreign $manifestBytes $zip $proofBytes} 'wrong immutable tag source'
Reject {Check-Immutable $null $manifestBytes $zip $proofBytes} 'no immutable locator result'
# Build-only inputs have distinct independent approval; they never make
# immutable discovery succeed and changing any reviewed coordinate fails.
$coordinates=@($version,$commit,(Hash $manifestBytes),(Hash $zip),(Hash $proofBytes)) -join '|'
$pilot=& $runtime {param($s) ConvertFrom-CafeStarterPilotApproval $s} $coordinates
Test-Truth ($pilot.SourceSha -ceq $commit -and $pilot.Version -ceq $version) 'Exact pilot coordinates did not parse.'
function Check-Pilot($p,$src,[byte[]]$m,[byte[]]$z,[byte[]]$proof){
    & $runtime {param($a,$v,$s,$m,$z,$p) Assert-CafeStarterPilotBytes $a $v $s $m $z $p} $p $version $src $m $z $proof
}
Check-Pilot $pilot $commit $manifestBytes $zip $proofBytes
Reject {Check-Pilot $null $commit $manifestBytes $zip $proofBytes} 'missing independent pilot approval'
Reject {Check-Pilot $pilot ('0'*40) $manifestBytes $zip $proofBytes} 'wrong pilot source'
$wrong=[Text.Encoding]::ASCII.GetBytes('wrong')
Reject {Check-Pilot $pilot $commit $wrong $zip $proofBytes} 'wrong pilot manifest'
Reject {Check-Pilot $pilot $commit $manifestBytes $wrong $proofBytes} 'wrong pilot package'
Reject {Check-Pilot $pilot $commit $manifestBytes $zip $wrong} 'wrong pilot proof bytes'
Test-Truth (-not (& $runtime {param($s) ConvertFrom-CafeStarterPilotApproval $s} ($coordinates+'|excess'))) 'Unexpected extra approval coordinates were accepted.'
$read=Open-Inventory $zip $manifest
Test-Truth ($read.Count -eq 1 -and (Hash $read[$leaf]) -ceq (Hash $exe)) 'Exact inert Starter archive did not validate.'
foreach($variant in @('extra','duplicate','redirect','case','notpe')){
    $names=switch($variant){
        'extra' {@($leaf,'extra.ps1')}
        'duplicate' {@($leaf,$leaf)}
        'redirect' {@('../'+$leaf)}
        'case' {@($leaf.ToLowerInvariant())}
        default {@($leaf)}
    }
    $image=[byte[]]$exe.Clone()
    if($variant -ceq 'notpe'){$image[0]=0}
    $z=New-Archive $names $image
    $m=New-Manifest $z $image
    Reject {Open-Inventory $z $m} $variant
}
$z=New-Archive @($leaf) $exe (-1610612736)
$m=New-Manifest $z $exe
Reject {Open-Inventory $z $m} 'ZIP linked entry'
$bad=New-Manifest $zip $exe;$bad.family='Home'
Reject {Open-Inventory $zip $bad} 'cross family'
$bad=New-Manifest $zip $exe;$bad.controllerProtocol='LegacyStarter'
Reject {Open-Inventory $zip $bad} 'legacy incompatible protocol'
$bad=New-Manifest $zip $exe;$bad.version='2026.12.25.1'
Reject {Open-Inventory $zip $bad} 'wrong release tag'
$bad=New-Manifest $zip $exe;$bad.files=@(@{name=$leaf;sha256=('0'*64);bytes=$exe.Length})
Reject {Open-Inventory $zip $bad} 'tampered executable with valid package identity'
$asText=ConvertTo-Json -InputObject $manifest -Compress
Reject {Open-Inventory $zip ($asText.Insert(1,'"family":"HomeStarter",'))} 'duplicate field'
'PASS: dedicated Starter GitHub workflow/tag/commit verifier policy, fixed artifact inventory, PE structure and rejection of cross-family, legacy protocol, tampered and linked/duplicate/unexpected archive files. No genuine proof or executable was run.'
