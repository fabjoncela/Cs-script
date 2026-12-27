#Requires -Version 5.1
# Real native pipes and exact reviewed capture body; disposable synthetic
# executable only. No installed controller, live profile, or admission.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Native Windows PowerShell 5.1 required'}
function Check($Value,[string]$Message){if(-not $Value){throw $Message}}
function Get-Definition([string]$Text,[string]$Name){
    $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($Text,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Review source parse failed'}
    $defs=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $Name})
    if($defs.Count -ne 1){throw 'Fixed status function source missing'}
    $defs[0].Extent.Text
}
$utf=[Text.UTF8Encoding]::new($false,$true)
function Read-PinnedText([string]$Leaf,[string]$Pin){
    $body=$utf.GetString([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $Leaf))).Replace([string][char]13+[char]10,[string][char]10)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($sha.ComputeHash($utf.GetBytes($body))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($digest -cne $Pin){throw 'Pinned reviewed source changed'}
    return $body
}
$canonical=Read-PinnedText 'CafeControlCenter.ps1' '362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
foreach($name in 'Get-CafeCenterExactDigest','Get-CafeCenterStatusFreshness'){
    . ([scriptblock]::Create((Get-Definition $canonical $name)))
}
$consumer=Read-PinnedText 'CafeControlCenterHomeStatusConsumerReview.ps1' '8615fc7c67ca79468277be4cea92491f10269f73fa4c33a21436ea2dd01aa61a'
$transport=Read-PinnedText 'CafeControlCenterHomeStatusTransportReview.ps1' 'c8caba5664e7915dc5a515324d75bbe7bc85129b8b90868a7ad7df0ffc17c110'
$worker=Read-PinnedText 'CafeControlCenterHomeStatusWorkerReview.ps1' '5a43a935f7b358ddb383bf34d811881e30c35c6bc2f265410eea6d8f8f08ff8d'
foreach($name in 'ConvertFrom-CafeCenterHomeStatusReceipt','Get-CafeCenterHomeStatusReviewProjection'){
    . ([scriptblock]::Create((Get-Definition $consumer $name)))
}
. ([scriptblock]::Create((Get-Definition $transport 'ConvertFrom-CafeCenterHomeTransportOutput')))
foreach($name in 'Get-CafeCenterIndependentHomeStatusAdmissionReview','Test-CafeCenterIndependentHomeStatusAdmissionReview','Set-CafeCenterRetainedHomeStatusReview'){
    . ([scriptblock]::Create((Get-Definition $worker $name)))
}
Check (-not(Get-CafeCenterIndependentHomeStatusAdmissionReview)) 'Production admission changed'
function Test-CafeCenterHomeTransportMode {throw 'Disarmed worker checked installed mode'}
function Get-CafeCenterHeldHomeStatusReview {throw 'Disarmed worker attempted installed host launch'}
$rows=@(foreach($id in 'cafe','agent','controller','starter'){
    [pscustomobject]@{Id=$id;ReasonCode='HomeRuntimeUnverified';Version='Reported test build';VersionState='Unverified';CheckedUtc=[DateTime]::UtcNow.ToString('o')}
})
Set-CafeCenterRetainedHomeStatusReview $rows 'C:\synthetic-not-installed' ([DateTime]::UtcNow.Ticks)
Check (@($rows|Where-Object Version -cne 'Unknown').Count -eq 0) 'Missing independent admission claimed versions'

$capture=Get-Definition $transport 'Read-CafeCenterFixedHomeStatusProcess'
$anchor=@'
    $expected=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe'
'@
$anchor=$anchor.TrimEnd([char]13,[char]10)
$i=$capture.IndexOf($anchor,[StringComparison]::Ordinal)
Check ($i -ge 0 -and $capture.IndexOf($anchor,$i+$anchor.Length,[StringComparison]::Ordinal) -lt 0) 'Fixed transport path anchor changed'

$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $parent ('CafeCenterNativeCaptureFixture-'+[guid]::NewGuid().ToString('N'))
$rootOwned=$false;$directories=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$files=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
$oldTest=$env:CAFE_LAUNCHER_TEST_MODE
function New-OwnedDir([string]$Path,[ref]$Owned){
    if($Path -match '[\[\]*?''"]'){throw 'Unsafe disposable path'}
    $null=New-Item -Path $Path -ItemType Directory -ErrorAction Stop
    $Owned.Value=$true
}
function File-Digest([string]$Path){
    $f=Get-Item -LiteralPath $Path -ErrorAction Stop
    if($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $f.Length -gt 8MB){throw 'Unknown fixture file'}
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Assert-Inventory {
    if(-not $rootOwned -or [IO.Path]::GetFullPath($root) -cne $root -or [IO.Path]::GetDirectoryName($root) -ine $parent -or
        [IO.Path]::GetFileName($root) -cnotmatch '\ACafeCenterNativeCaptureFixture-[a-f0-9]{32}\z'){throw 'Unexpected fixture root'}
    foreach($dir in @($root)+@($directories)){
        $item=Get-Item -LiteralPath $dir -ErrorAction Stop
        if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unknown fixture directory'}
        foreach($entry in @(Get-ChildItem -LiteralPath $dir -Force)){
            if($entry.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Unexpected reparse leaf'}
            if($entry.PSIsContainer){
                if(-not $directories.Contains($entry.FullName)){throw 'Unknown fixture directory preserved'}
            }elseif(-not $files.ContainsKey($entry.FullName) -or (File-Digest $entry.FullName) -cne $files[$entry.FullName]){
                throw 'Unknown fixture file preserved'
            }
        }
    }
}
New-OwnedDir $root ([ref]$rootOwned)
$held=$null;$sourceLease=$null
try{
    $env:CAFE_LAUNCHER_TEST_MODE=$null
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $source=Join-Path $PSScriptRoot 'native\DisposableHomeStatusCaptureFixture.cs'
    $sourceLease=[IO.FileStream]::new($source,'Open','Read','Read')
    $sourceDigest=Get-CafeCenterExactDigest $sourceLease 64KB
    $collision=$false;$claimed=$false;try{New-OwnedDir $root ([ref]$claimed)}catch{$collision=$true}
    Check ($collision -and -not $claimed) 'Existing root collision claimed ownership'
    foreach($scenario in 'GOOD','WRONG_SUBJECT','STDERR','NONZERO','OVERSIZED','EXTRA','NO_NEWLINE','RECOVERY','SLOW'){
        $dir=Join-Path $root $scenario;$made=$false;New-OwnedDir $dir ([ref]$made)
        if($made){[void]$directories.Add($dir)}
        $path=Join-Path $dir 'CafeManagedUpdateHost.exe'
        if(Test-Path -LiteralPath $path){throw 'Fixture output already exists'}
        & $csc /nologo /target:exe /optimize+ /debug- ("/define:"+$scenario) ("/out:"+$path) $source
        if($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $path)){throw 'Synthetic native compile failed'}
        Check ((Get-CafeCenterExactDigest $sourceLease 64KB) -ceq $sourceDigest) 'Synthetic source changed while compiled'
        $pin=File-Digest $path;$files.Add($path,$pin)
        # Replace only the installed-path literal with this one newly owned
        # fixed path. The reviewed capture body, arguments, deadline, output
        # parser and held digest checks remain exact. No executable arg or
        # arbitrary location is supplied by a caller.
        $fixed='    $expected='+"'"+$path+"'"
        $fixture=$capture.Substring(0,$i)+$fixed+$capture.Substring($i+$anchor.Length)
        . ([scriptblock]::Create($fixture))
        $held=[IO.FileStream]::new($path,'Open','Read','Read')
        try{
            Check ((Get-CafeCenterExactDigest $held 8MB) -ceq $pin) 'Exact fixture executable differs'
            if($scenario -ceq 'GOOD'){
                $replaceRefused=$false;try{$w=[IO.FileStream]::new($path,'Open','Write','None');$w.Dispose()}catch [IO.IOException]{$replaceRefused=$true}
                Check $replaceRefused 'Held fixture file permitted writer'
                Check (-not(Read-CafeCenterFixedHomeStatusProcess $held ('0'*64))) 'Wrong held digest accepted'
                $env:CAFE_LAUNCHER_TEST_MODE='1'
                Check (-not(Read-CafeCenterFixedHomeStatusProcess $held $pin)) 'Production test flag guard changed'
                $env:CAFE_LAUNCHER_TEST_MODE=$null
            }
            $start=[DateTime]::UtcNow.Ticks;$watch=[Diagnostics.Stopwatch]::StartNew()
            $wire=Read-CafeCenterFixedHomeStatusProcess $held $pin
            $now=[DateTime]::UtcNow.Ticks
            Check ((Get-CafeCenterExactDigest $held 8MB) -ceq $pin) 'Held synthetic image changed'
            if($scenario -ceq 'GOOD'){
                $v=Get-CafeCenterHomeStatusReviewProjection $wire $pin $start $now '2026.12.26.1' $pin ('a'*12) $true $true
                Check ($v.Cafe -ceq '2026.12.25.10' -and $v.Agent -ceq $v.Cafe -and $v.Controller -ceq '2026.12.26.1' -and $v.Starter -ceq 'Unknown' -and $v.Updates -ceq 'Not checked' -and $v.AgentHealth -ceq 'Matching reported process and recent check-in') 'Synthetic exact receipt projection differs'
                $v=Get-CafeCenterHomeStatusReviewProjection $wire $pin $start ($start+[TimeSpan]::FromSeconds(16).Ticks) '2026.12.26.1' $pin ('a'*12) $true $true
                Check ($v.Cafe -ceq 'Unknown' -and $v.Controller -ceq 'Unknown' -and $v.AgentHealth -ceq 'Not confirmed') 'Stale receipt claimed version'
                $v=Get-CafeCenterHomeStatusReviewProjection $wire $pin ($now+1) $now '2026.12.26.1' $pin ('a'*12) $true $true
                Check ($v.Cafe -ceq 'Unknown') 'Future receipt accepted'
                $v=Get-CafeCenterHomeStatusReviewProjection $wire $pin $start $now '2026.12.26.1' ('d'*64) ('b'*12) $true $true
                Check ($v.Cafe -ceq '2026.12.25.10' -and $v.Controller -ceq 'Unknown' -and $v.AgentHealth -ceq 'Not confirmed') 'Mismatched independent subject promoted'
            }elseif($scenario -ceq 'RECOVERY'){
                $v=Get-CafeCenterHomeStatusReviewProjection $wire $pin $start $now '2026.12.26.1' $pin
                Check ($v.Cafe -ceq 'Unknown' -and $v.Controller -ceq 'Unknown' -and $v.Reason -ceq 'HomeRecoveryRequired') 'Recovery fabricated a version'
            }else{
                Check (-not $wire) ('Malformed native output accepted: '+$scenario)
                if($scenario -ceq 'SLOW'){
                    Check ($watch.ElapsedMilliseconds -ge 11000 -and $watch.ElapsedMilliseconds -lt 20000) 'Fixed capture deadline changed'
                    # The synthetic executable has no child and self exits
                    # after 14s. Allow bounded finite completion, never kill
                    # an arbitrary/live controller.
                    Start-Sleep -Milliseconds 1700
                }
            }
        }finally{$held.Dispose();$held=$null}
    }
    $foreign=Join-Path $root 'foreign.fixture';$bytes=$utf.GetBytes('synthetic unknown inventory sentinel')
    $stream=[IO.FileStream]::new($foreign,'CreateNew','Write','None')
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    $digest=File-Digest $foreign
    $refused=$false;try{Assert-Inventory}catch{$refused=$true}
    Check ($refused -and (File-Digest $foreign) -ceq $digest) 'Unknown inventory sentinel changed'
    [IO.File]::Delete($foreign) # only this explicitly created fixture sentinel
    'PASS: real disposable native fixed status capture, held image, exact receipt, stderr/exit/size/newline/subject/timeout refusal, recovery and stale/future Unknown; independent production admission remains disarmed.'
}finally{
    if($held){$held.Dispose()};if($sourceLease){$sourceLease.Dispose()};$env:CAFE_LAUNCHER_TEST_MODE=$oldTest
    if($rootOwned){
        Assert-Inventory
        foreach($leaf in @($files.Keys)){Assert-Inventory;[IO.File]::Delete($leaf);[void]$files.Remove($leaf)}
        foreach($dir in @($directories)){Assert-Inventory;[IO.Directory]::Delete($dir,$false);[void]$directories.Remove($dir)}
        [IO.Directory]::Delete($root,$false)
    }
}
