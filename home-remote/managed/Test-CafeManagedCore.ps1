
# This suite creates fresh synthetic releases in TEMP. It never installs or runs a launcher.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -Force -DisableNameChecking
Add-Type -AssemblyName System.IO.Compression
$utf8=[Text.UTF8Encoding]::new($false)
$root=Join-Path ([IO.Path]::GetTempPath()) ('Cafe-Managed-Fixture-'+[guid]::NewGuid().ToString('N'))
$inputRoot=Join-Path $root 'fixtures'
$store=Join-Path $root 'store'
$null=[IO.Directory]::CreateDirectory($inputRoot)
$null=[IO.Directory]::CreateDirectory($store)
$key=[Security.Cryptography.RSACng]::new(2048)
$sha=[Security.Cryptography.SHA256]::Create()

function Hash([byte[]]$Data) {
    return [BitConverter]::ToString($sha.ComputeHash($Data)).Replace('-','').ToLowerInvariant()
}
function Sign([byte[]]$Data) {
    return ,($key.SignData($Data,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1))
}
function Expect($Result,[string]$Status,[string]$Version='') {
    if($Result.Status -cne $Status -or ($Version -and $Result.Version -cne $Version)){
        throw ('Expected '+$Status+' '+$Version+'; got '+$Result.Status+' '+$Result.Version+'.')
    }
}
function Write-FixturePublisher([string]$Destination,[switch]$Private) {
    $xml=$key.ToXmlString($Private.IsPresent)
    [IO.File]::WriteAllText((Join-Path $Destination 'publisher-key.xml'),$xml,$utf8)
}
function New-Fixture([string]$Version,[string]$Variant='normal') {
    $dir=Join-Path $inputRoot ([guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($dir)
    $manifestPath=Join-Path $dir 'manifest.json'
    $signaturePath=Join-Path $dir 'manifest.sig'
    $packagePath=Join-Path $dir 'package.zip'
    $agent=$utf8.GetBytes("# Synthetic, never executed "+$Variant)
    $pin=if($Variant -ceq 'bad-pin'){'0'*64}else{Hash $agent}
    $release=if($Variant -ceq 'wrong-version'){'2026.12.17.1'}else{$Version}
    $launcherLines=@('@echo off','exit /b','# POWERSHELL_GUI',('# CAFE_RELEASE='+$release),'# CAFE_HOME_REMOTE_V1',
        'function Get-CafeHomeRemotePackageHash {',("    return '"+$pin+"'"),'}','')
    $launcher=$utf8.GetBytes(($launcherLines -join [Environment]::NewLine))
    $fileRecords=@(@{name='cafe.bat';sha256=(Hash $launcher);bytes=$launcher.Length},
                   @{name='HomeRemote.ps1';sha256=(Hash $agent);bytes=$agent.Length})
    if($Variant -ceq 'bad-hash'){$fileRecords[0].sha256='0'*64}
    if($Variant -ceq 'bad-length'){$fileRecords[0].bytes++}
    if($Variant -ceq 'bad-schema'){$fileRecords[0].bytes=[string]$fileRecords[0].bytes}
    $stream=[IO.File]::Open($packagePath,[IO.FileMode]::CreateNew)
    try{
        $zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$true)
        try{
            $entries=@(@{Name='cafe.bat';Bytes=$launcher},@{Name='HomeRemote.ps1';Bytes=$agent})
            if($Variant -ceq 'zip-traversal'){$entries[0].Name='../cafe.bat'}
            if($Variant -ceq 'zip-wrong-case'){$entries[0].Name='CAFE.bat'}
            if($Variant -ceq 'zip-extra'){$entries+=@(@{Name='extra.ps1';Bytes=$agent})}
            if($Variant -ceq 'zip-duplicate'){$entries[1].Name='cafe.bat'}
            foreach($item in $entries){
                $zipItem=$zip.CreateEntry($item.Name)
                if($Variant -ceq 'zip-link' -and $item.Name -ceq 'cafe.bat'){$zipItem.ExternalAttributes=-1610612736}
                $out=$zipItem.Open()
                try{$out.Write($item.Bytes,0,$item.Bytes.Length)}finally{$out.Dispose()}
            }
        }finally{$zip.Dispose()}
    }finally{$stream.Dispose()}
    $zipBytes=[IO.File]::ReadAllBytes($packagePath)
    $metadata=[ordered]@{schema=1;version=$Version;packageSha256=(Hash $zipBytes);packageBytes=$zipBytes.Length;files=$fileRecords}
    if($Variant -ceq 'bad-package-hash'){$metadata.packageSha256='0'*64}
    $text=ConvertTo-Json -InputObject $metadata -Depth 6 -Compress
    if($Variant -ceq 'duplicate-key'){$text=$text.Insert(1,'"schema":99,')}
    $bytes=$utf8.GetBytes($text)
    $signature=Sign $bytes
    if($Variant -ceq 'bad-signature'){$signature[0]=$signature[0] -bxor 128}
    if($Variant -ceq 'changed-bytes'){$bytes=$utf8.GetBytes($text+' ')}
    [IO.File]::WriteAllBytes($manifestPath,$bytes)
    [IO.File]::WriteAllBytes($signaturePath,$signature)
    return @{Root=$store;ManifestPath=$manifestPath;SignaturePath=$signaturePath;PackagePath=$packagePath}
}
try{
    $v1='2026.12.18.1'
    $v2='2026.12.18.2'
    $v3='2027.01.08.10'
    $fixture=New-Fixture $v1
    Expect (Get-CafeManagedCurrent $store) 'NoCurrent'
    Expect (Stage-CafeManagedRelease @fixture) 'UntrustedPublisher'
    Write-FixturePublisher $store -Private
    Expect (Stage-CafeManagedRelease @fixture) 'UntrustedPublisher'
    Write-FixturePublisher $store
    foreach($case in @('bad-pin','wrong-version','bad-hash','bad-length','bad-schema','zip-traversal','zip-wrong-case','zip-extra','zip-duplicate','zip-link','bad-package-hash','duplicate-key','bad-signature','changed-bytes')){
        $bad=New-Fixture $v1 $case
        Expect (Stage-CafeManagedRelease @bad) 'InvalidRelease'
    }
    $badDate=New-Fixture '2026.02.30.1'
    Expect (Stage-CafeManagedRelease @badDate) 'InvalidRelease'
    Expect (Switch-CafeManagedRelease $store '..\escape' {$true}) 'InvalidRelease'
    $ready1=Stage-CafeManagedRelease @fixture
    Expect $ready1 'Staged' $v1
    Expect (Stage-CafeManagedRelease @fixture) 'AlreadyStaged' $v1
    $collision=New-Fixture $v1 'different-same-version'
    Expect (Stage-CafeManagedRelease @collision) 'VersionConflict' $v1
    Expect (Get-CafeManagedCurrent $store) 'NoCurrent'
    Expect (Switch-CafeManagedRelease $store $v1 {$false}) 'DeferredBusy' $v1
    Expect (Switch-CafeManagedRelease $store $v1 {'true'}) 'DeferredBusy' $v1
    Expect (Switch-CafeManagedRelease $store $v1 {throw 'cannot determine idle state'}) 'DeferredBusy' $v1
    $hold=[IO.FileStream]::new((Join-Path $store 'update.lock'),'Open','ReadWrite','None')
    try{Expect (Switch-CafeManagedRelease $store $v1 {$true}) 'Busy' $v1}
    finally{$hold.Dispose()}
    Expect (Switch-CafeManagedRelease $store $v1 {$true}) 'Activated' $v1
    $active=Get-CafeManagedCurrent $store
    Expect $active 'Active' $v1
    if($active.Confirmed -or $active.HighWaterVersion -cne $v1 -or $active.LauncherPath -cne $ready1.LauncherPath){throw 'Initial pointer did not preserve the paired version state.'}
    Expect (Rollback-CafeManagedRelease $store {$true}) 'NoRollback' $v1
    $fixture2=New-Fixture $v2
    $ready2=Stage-CafeManagedRelease @fixture2
    Expect $ready2 'Staged' $v2
    Expect (Switch-CafeManagedRelease $store $v2 {$true}) 'PendingHealth' $v1
    Expect (Confirm-CafeManagedRelease $store $v2) 'UnexpectedCurrent' $v1
    Expect (Confirm-CafeManagedRelease $store $v1) 'Confirmed' $v1
    Expect (Switch-CafeManagedRelease $store $v2 {$true}) 'Activated' $v2
    Expect (Switch-CafeManagedRelease $store $v1 {$true}) 'DowngradeRejected' $v1
    Expect (Rollback-CafeManagedRelease $store {$false}) 'DeferredBusy' $v2
    Expect (Rollback-CafeManagedRelease $store {$true} -ExpectedCurrentVersion $v1) 'UnexpectedCurrent' $v2
    # A damaged new pair may be rolled back, but may not be returned or confirmed.
    [IO.File]::AppendAllText($ready2.AgentPath,'tampered')
    $invalid=Get-CafeManagedCurrent $store
    Expect $invalid 'InvalidCurrent' $v2
    if($invalid.LauncherPath -or $invalid.AgentPath){throw 'Invalid current returned executable paths.'}
    Expect (Confirm-CafeManagedRelease $store $v2) 'InvalidCurrent' $v2
    Expect (Rollback-CafeManagedRelease $store {$true}) 'RolledBack' $v1
    $rolledBack=Get-CafeManagedCurrent $store
    Expect $rolledBack 'Active' $v1
    if(-not $rolledBack.Confirmed -or $rolledBack.HighWaterVersion -cne $v2){throw 'Rollback lost the previous health or highest attempted version.'}
    Expect (Switch-CafeManagedRelease $store $v2 {$true}) 'DowngradeRejected' $v2
    $fixture3=New-Fixture $v3
    Expect (Stage-CafeManagedRelease @fixture3) 'Staged' $v3
    Expect (Switch-CafeManagedRelease $store $v3 {$true}) 'Activated' $v3
    [IO.File]::AppendAllText($ready1.LauncherPath,'tampered rollback')
    Expect (Rollback-CafeManagedRelease $store {$true}) 'InvalidRollback' $v3
    Expect (Confirm-CafeManagedRelease $store $v3) 'Confirmed' $v3
    [IO.File]::WriteAllText((Join-Path $store 'current.json'),'{"schema":1,"version":"../../unmanaged"}',$utf8)
    Expect (Get-CafeManagedCurrent $store) 'InvalidCurrent'
    Expect (Switch-CafeManagedRelease $store $v3 {$true}) 'InvalidCurrent'
    Write-Output 'PASS: exact-byte RSA signature, ZIP/hash and matched launcher verification, concurrent switch exclusion, idle gate, health confirmation, rollback, and high-water version.'
}finally{
    $sha.Dispose()
    $key.Dispose()
    # The test owns only the generated path directly beneath TEMP.
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($root)) -ceq $temp -and [IO.Path]::GetFileName($root) -match '^Cafe-Managed-Fixture-[a-f0-9]{32}$'){
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
