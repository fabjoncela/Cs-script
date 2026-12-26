#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$ReleaseDirectory,[ValidateSet('Core','Home')][string]$Family='Core',
    [string]$ExpectedManifestSha,[string]$ExpectedZipSha,
    [ValidateSet('None','Baseline','Native')][string]$ColdMode='None',[string]$PrecompiledDll
)
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$repo=Split-Path -Parent $PSScriptRoot
$module=Import-Module (Join-Path $repo 'home-remote/managed/CafeManagedCore.psm1') -Force -PassThru -DisableNameChecking
$utf=[Text.UTF8Encoding]::new($false,$true)
function Get-ReviewSha([byte[]]$Bytes){$sha=[Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}}
function New-ReviewCase([string]$Version,[bool]$CoreOnly,[byte[]]$Launcher,[byte[]]$Agent){
    $files=@{'cafe.bat'=$Launcher};$declared=@{'cafe.bat'=@{bytes=$Launcher.Length;sha256=Get-ReviewSha $Launcher}}
    if(-not $CoreOnly){$files['HomeRemote.ps1']=$Agent;$declared['HomeRemote.ps1']=@{bytes=$Agent.Length;sha256=Get-ReviewSha $Agent}}
    @{Meta=@{Version=$Version;CoreOnly=$CoreOnly;Files=$declared};Files=$files}
}
function Invoke-Baseline($Case){& $module {param($m,$f) Assert-CafeManagedPair $m $f} $Case.Meta $Case.Files}
function Invoke-Native($Case){
    $m=$Case.Meta;$f=$Case.Files;$l=$m.Files['cafe.bat']
    if($m.CoreOnly){[Cafe.Managed.Review.PairNativeReview]::ValidateCore($m.Version,$f['cafe.bat'],[int]$l.bytes,$l.sha256)}
    else{$a=$m.Files['HomeRemote.ps1'];[Cafe.Managed.Review.PairNativeReview]::Validate($m.Version,$false,$f['cafe.bat'],[int]$l.bytes,$l.sha256,$f['HomeRemote.ps1'],[int]$a.bytes,$a.sha256)}
}
function Read-ExactReviewArchive {
    # This is a read-only measurement of independently pinned review bytes,
    # not runtime attestation or an admission/installation route.
    if(-not $ReleaseDirectory -or $ExpectedManifestSha -cnotmatch '\A[a-f0-9]{64}\z' -or $ExpectedZipSha -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Expected independent exact manifest and ZIP pins.'}
    $stem='cafe-'+$Family.ToLowerInvariant()+'-runtime';$manifestPath=Join-Path $ReleaseDirectory ($stem+'.manifest.json');$zipPath=Join-Path $ReleaseDirectory ($stem+'.zip')
    if((Get-Item -LiteralPath $manifestPath).Length -gt 8KB -or (Get-Item -LiteralPath $zipPath).Length -gt 16MB){throw 'Archive measurement exceeds bounds.'}
    $manifest=[IO.File]::ReadAllBytes($manifestPath);$zip=[IO.File]::ReadAllBytes($zipPath)
    if((Get-ReviewSha $manifest) -cne $ExpectedManifestSha -or (Get-ReviewSha $zip) -cne $ExpectedZipSha){throw 'Review archive digest differs.'}
    $meta=$utf.GetString($manifest)|ConvertFrom-Json -ErrorAction Stop
    $core=$Family -ceq 'Core';$names=@(if($core){'cafe.bat'}else{'cafe.bat';'HomeRemote.ps1'})
    if($meta.files.Count -ne $names.Count -or $meta.packageBytes -ne $zip.Length -or $meta.packageSha256 -cne $ExpectedZipSha){throw 'Review archive manifest differs.'}
    Add-Type -AssemblyName System.IO.Compression
    $memory=[IO.MemoryStream]::new($zip,$false);$archive=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read,$false)
    $files=@{};$declared=@{}
    try{
        if($archive.Entries.Count -ne $names.Count){throw 'Unexpected review archive count.'}
        foreach($name in $names){
            $record=@($meta.files|Where-Object {$_.name -ceq $name});$entry=$archive.GetEntry($name)
            if($record.Count -ne 1 -or -not $entry -or $entry.Length -ne $record[0].bytes -or $entry.Length -lt 1 -or $entry.Length -gt 4MB){throw 'Unexpected review archive entry.'}
            $stream=$entry.Open();$copy=[IO.MemoryStream]::new();try{$stream.CopyTo($copy);$bytes=$copy.ToArray()}finally{$copy.Dispose();$stream.Dispose()}
            if($bytes.Length -ne $record[0].bytes -or (Get-ReviewSha $bytes) -cne $record[0].sha256){throw 'Review archive payload differs.'}
            $files[$name]=$bytes;$declared[$name]=@{bytes=[int]$record[0].bytes;sha256=[string]$record[0].sha256}
        }
    }finally{$archive.Dispose();$memory.Dispose()}
    @{Meta=@{Version=[string]$meta.version;CoreOnly=$core;Files=$declared};Files=$files}
}
function Get-Result([scriptblock]$Call){
    try{& $Call;return 'Accepted'}catch{
        $text=$_.Exception.ToString()
        foreach($reason in @('Managed pair hash mismatch.','Launcher must use Windows CRLF.','Unexpected managed launcher header.','Managed launcher version does not match.','Core launcher lacks the managed entry.','Managed launcher agent pin does not match.')){if($text.Contains($reason)){return $reason}}
        if($text -match 'DecoderFallbackException|Unable to translate bytes'){return 'InvalidUtf8'}
        throw
    }
}
function Assert-Differential($Case,[string]$Expected){
    $baseline=Get-Result {Invoke-Baseline $Case};$native=Get-Result {Invoke-Native $Case}
    if($baseline -cne $Expected -or $native -cne $Expected){throw ('Pair differential: expected '+$Expected+'; baseline '+$baseline+'; native '+$native)}
}
function Measure-Call([scriptblock]$Call){$watch=[Diagnostics.Stopwatch]::StartNew();& $Call;$watch.Stop();[Math]::Round($watch.Elapsed.TotalMilliseconds,3)}
if($ColdMode -ne 'None'){
    if(-not $PrecompiledDll -or -not $ReleaseDirectory){throw 'Cold review requires generated DLL and exact archive.'}
    $case=Read-ExactReviewArchive
    $load=0
    if($ColdMode -ceq 'Native'){$load=Measure-Call {[void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($PrecompiledDll))};$first=Measure-Call {Invoke-Native $case}}
    else{$first=Measure-Call {Invoke-Baseline $case}}
    [pscustomobject]@{Mode=$ColdMode;DllLoadMs=$load;FirstCallMs=$first;TotalMs=$load+$first}|ConvertTo-Json -Compress
    exit 0
}
$compiler=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$source=Join-Path $repo 'launcher/managed/review/CafeManagedPairNativeReview.cs'
$dll=Join-Path ([IO.Path]::GetTempPath()) ('CafePairReview-'+[guid]::NewGuid().ToString('N')+'.dll')
try{
    & $compiler /nologo /target:library /optimize+ "/out:$dll" /reference:System.dll /reference:System.Core.dll $source
    if($LASTEXITCODE -ne 0){throw 'Native pair review compilation failed.'}
    [void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($dll))
    $v='2026.12.26.8';$agent=$utf.GetBytes('synthetic agent payload');$agentHash=Get-ReviewSha $agent
    $head="@echo off`r`n# POWERSHELL_GUI`r`n# CAFE_HOME_REMOTE_V1`r`n# CAFE_SHARED_MANAGED_V1`r`n# CAFE_RELEASE=$v`r`n"
    $pin="function Get-CafeHomeRemotePackageHash {`r`n    return '$agentHash'`r`n}`r`n"
    $tail="`r`n# trailing without newline"; $valid=$head+$pin+$tail
    Assert-Differential (New-ReviewCase $v $true ($utf.GetBytes($head+$tail)) $null) 'Accepted'
    Assert-Differential (New-ReviewCase $v $false ($utf.GetBytes($valid)) $agent) 'Accepted'
    foreach($bad in @($valid.Replace("@echo off","@ECHO OFF"),$valid.Replace('# POWERSHELL_GUI','# powershell_gui'),$valid.Replace('# CAFE_HOME_REMOTE_V1','# missing marker'))){Assert-Differential (New-ReviewCase $v $false ($utf.GetBytes($bad)) $agent) 'Unexpected managed launcher header.'}
    foreach($bad in @($valid.Replace("@echo off`r`n","@echo off`n"),($valid+"`r"),$valid.Replace("`r`n","`n"))){Assert-Differential (New-ReviewCase $v $false ($utf.GetBytes($bad)) $agent) 'Launcher must use Windows CRLF.'}
    foreach($bad in @($valid.Replace("# CAFE_RELEASE=$v","# CAFE_RELEASE=2026.12.26.7"),($valid+"`r`n# CAFE_RELEASE=$v`r`n"),$valid.Replace("# CAFE_RELEASE=$v`r`n",('x' + "`r`n")*32+"# CAFE_RELEASE=$v`r`n"))){Assert-Differential (New-ReviewCase $v $false ($utf.GetBytes($bad)) $agent) 'Managed launcher version does not match.'}
    Assert-Differential (New-ReviewCase $v $true ($utf.GetBytes(($head+$tail).Replace('# CAFE_SHARED_MANAGED_V1','# different'))) $null) 'Core launcher lacks the managed entry.'
    foreach($bad in @($valid.Replace($agentHash,('a'*64)),($valid+"`r`n"+$pin),$valid.Replace($agentHash,$agentHash.ToUpperInvariant()))){Assert-Differential (New-ReviewCase $v $false ($utf.GetBytes($bad)) $agent) 'Managed launcher agent pin does not match.'}
    $broken=New-ReviewCase $v $false ($utf.GetBytes($valid)) $agent;$broken.Meta.Files['cafe.bat'].sha256=('0'*64);Assert-Differential $broken 'Managed pair hash mismatch.'
    $broken=New-ReviewCase $v $false ($utf.GetBytes($valid)) $agent;$broken.Meta.Files['HomeRemote.ps1'].bytes++;Assert-Differential $broken 'Managed pair hash mismatch.'
    $broken=New-ReviewCase $v $false ([byte[]]@(0xff,0xfe,0xff)) $agent;Assert-Differential $broken 'InvalidUtf8'
    # Include an embedded NUL, unusual Unicode and additional blank lines: the
    # legacy pair check accepts these exact bytes after metadata hash validation.
    Assert-Differential (New-ReviewCase $v $false ($utf.GetBytes($valid+"`r`n# unicode "+[char]0x2603+[char]0)) $agent) 'Accepted'
    Write-Host 'PASS: exact native/PowerShell pair-validation differential (19 synthetic cases); no admission or payload execution.'
    if($ReleaseDirectory){
        $case=Read-ExactReviewArchive;Assert-Differential $case 'Accepted'
        $native=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell/v1.0/powershell.exe';$cold=@()
        foreach($iteration in 1..3){
            $order=if($iteration%2){@('Baseline','Native')}else{@('Native','Baseline')}
            foreach($mode in $order){$result=& $native -NoProfile -NonInteractive -File $PSCommandPath -ReleaseDirectory $ReleaseDirectory -Family $Family -ExpectedManifestSha $ExpectedManifestSha -ExpectedZipSha $ExpectedZipSha -ColdMode $mode -PrecompiledDll $dll;if($LASTEXITCODE -ne 0){throw 'Cold review child failed.'};$cold+=($result|ConvertFrom-Json)}
        }
        $warmBase=@();$warmNative=@()
        foreach($iteration in 1..20){if($iteration%2){$warmBase+=Measure-Call {Invoke-Baseline $case};$warmNative+=Measure-Call {Invoke-Native $case}}else{$warmNative+=Measure-Call {Invoke-Native $case};$warmBase+=Measure-Call {Invoke-Baseline $case}}}
        [pscustomobject]@{Kind='PairStageReviewOnly';Family=$Family;Version=$case.Meta.Version;ManifestSha256=$ExpectedManifestSha;ZipSha256=$ExpectedZipSha;Cold=$cold;WarmBaselineMs=$warmBase;WarmNativeMs=$warmNative}|ConvertTo-Json -Depth 5 -Compress
    }
}finally{if(Test-Path -LiteralPath $dll -PathType Leaf){Remove-Item -LiteralPath $dll -Force}}
