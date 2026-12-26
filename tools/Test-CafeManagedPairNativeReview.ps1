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
function Test-ReviewCleanupFile([string]$Path,[string]$ExpectedSha){
    if($ExpectedSha -cnotmatch '\A[a-f0-9]{64}\z' -or -not (Test-Path -LiteralPath $Path -PathType Leaf)){return $false}
    $file=Get-Item -LiteralPath $Path -Force
    return (-not $file.PSIsContainer -and -not ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $file.Length -le 8MB -and (Get-ReviewSha ([IO.File]::ReadAllBytes($Path))) -ceq $ExpectedSha)
}
function New-ReviewScratchDirectory([string]$Path){
    $absolute=[IO.Path]::GetFullPath($Path)
    $parent=[IO.Path]::GetDirectoryName($absolute)
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([char]92,[char]47)
    if($parent -cne $temp -or [IO.Path]::GetFileName($absolute) -cnotmatch '\ACafePairReview-[a-f0-9]{32}\z'){throw 'Invalid scratch fixture path.'}
    # No -Force: an existing directory is never adopted.
    $created=New-Item -Path $absolute -ItemType Directory -ErrorAction Stop
    if($created.FullName -cne $absolute -or ($created.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected scratch route.'}
    return $created
}
$compiler=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$source=Join-Path $repo 'launcher/managed/review/CafeManagedPairNativeReview.cs'
$scratchRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$scratch=Join-Path $scratchRoot ('CafePairReview-'+[guid]::NewGuid().ToString('N'))
$dll=Join-Path $scratch 'PairReview.dll';$marker=Join-Path $scratch 'owner.lock';$owned=$false;$owner=$null;$reserved=$false;$cleanupSha=$null
try{
    $null=New-ReviewScratchDirectory $scratch
    $owned=$true
    $owner=[IO.FileStream]::new($marker,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    $collisionRefused=$false
    try{$null=New-ReviewScratchDirectory $scratch}catch{$collisionRefused=$true}
    if(-not $collisionRefused -or -not (Test-Path -LiteralPath $marker -PathType Leaf)){throw 'Existing scratch collision was adopted or removed.'}
    $reservation=[IO.FileStream]::new($dll,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    $reserved=$true;$reservation.Dispose()
    $cleanupSha=Get-ReviewSha ([byte[]]@()) # exact owned empty reservation
    & $compiler /nologo /target:library /optimize+ "/out:$dll" /reference:System.dll /reference:System.Core.dll $source
    if($LASTEXITCODE -ne 0){throw 'Native pair review compilation failed.'}
    $generated=Get-Item -LiteralPath $dll -Force
    if($generated.PSIsContainer -or ($generated.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $generated.Length -lt 1 -or $generated.Length -gt 8MB){throw 'Unexpected compiled review DLL.'}
    $compiledBytes=[IO.File]::ReadAllBytes($dll);$cleanupSha=Get-ReviewSha $compiledBytes
    if(-not (Test-ReviewCleanupFile $dll $cleanupSha) -or (Test-ReviewCleanupFile $dll ('0'*64)) -or (Test-ReviewCleanupFile (Join-Path $scratch 'missing.dll') $cleanupSha)){throw 'Exact cleanup digest fixture failed.'}
    [void][Reflection.Assembly]::Load($compiledBytes)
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
    Write-Host 'PASS: native/PowerShell pair-validation differential (19 matching synthetic cases); no admission or payload execution.'
    # Windows PowerShell's case-sensitive comparisons can still ignore a soft
    # hyphen under its culture-based comparison. Native review deliberately
    # rejects these noncanonical spellings; do not claim general parity.
    foreach($bad in @($valid.Replace('@echo off',('@echo of'+[char]0x00ad+'f')),$valid.Replace('# POWERSHELL_GUI',('# POWERSHELL'+[char]0x00ad+'_GUI')),$valid.Replace('# CAFE_HOME_REMOTE_V1',('# CAFE_HOME'+[char]0x00ad+'_REMOTE_V1')))){
        $case=New-ReviewCase $v $false ($utf.GetBytes($bad)) $agent
        $legacy=Get-Result {Invoke-Baseline $case};$strict=Get-Result {Invoke-Native $case}
        if($legacy -cne 'Accepted' -or $strict -cne 'Unexpected managed launcher header.'){throw 'Unexpected cultural-header divergence.'}
    }
    $case=New-ReviewCase $v $true ($utf.GetBytes(($head+$tail).Replace('# CAFE_SHARED_MANAGED_V1',('# CAFE_SHARED'+[char]0x00ad+'_MANAGED_V1')))) $null
    if((Get-Result {Invoke-Baseline $case}) -cne 'Accepted' -or (Get-Result {Invoke-Native $case}) -cne 'Core launcher lacks the managed entry.'){throw 'Unexpected cultural-Core-marker divergence.'}
    Write-Host 'PASS: 4 documented legacy-accepted soft-hyphen spellings rejected by strict ordinal native review.'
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
}finally{
    # Retain the owner handle while checking and deleting the exact known DLL.
    # A failed compiler with changed bytes, foreign replacement, reparse,
    # unexpected inventory or inaccessible file leaves scratch intact.
    $clean=$false
    try{
        if($owned -and $owner -and (Test-Path -LiteralPath $scratch -PathType Container) -and -not ((Get-Item -LiteralPath $scratch -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)){
            $inventory=@(Get-ChildItem -LiteralPath $scratch -Force)
            $allowed=@('owner.lock');if($reserved){$allowed+='PairReview.dll'}
            $markerFile=Get-Item -LiteralPath $marker -Force
            if(@($inventory|Where-Object {$_.Name -cnotin $allowed -or $_.PSIsContainer -or ($_.Attributes -band [IO.FileAttributes]::ReparsePoint)}).Count -eq 0 -and
               -not $markerFile.PSIsContainer -and -not ($markerFile.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $markerFile.Length -eq 0 -and $owner.Length -eq 0){
                if($reserved -and (Test-Path -LiteralPath $dll -PathType Leaf)){
                    if(Test-ReviewCleanupFile $dll $cleanupSha){
                        Remove-Item -LiteralPath $dll -Force;$clean=$true
                    }
                }elseif(-not $reserved -and -not (Test-Path -LiteralPath $dll)){$clean=$true}
            }
        }
    }catch{Write-Warning 'Review scratch cleanup could not prove exact ownership; retained.'}
    finally{if($owner){$owner.Dispose()}}
    if($clean -and (Test-Path -LiteralPath $scratch -PathType Container) -and -not ((Get-Item -LiteralPath $scratch -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)){
        $remaining=@(Get-ChildItem -LiteralPath $scratch -Force)
        if($remaining.Count -eq 1 -and $remaining[0].Name -ceq 'owner.lock' -and -not $remaining[0].PSIsContainer -and -not ($remaining[0].Attributes -band [IO.FileAttributes]::ReparsePoint) -and $remaining[0].Length -eq 0){
            Remove-Item -LiteralPath $marker -Force
            if(@(Get-ChildItem -LiteralPath $scratch -Force).Count -eq 0){Remove-Item -LiteralPath $scratch -Force}
        }
    }
}
