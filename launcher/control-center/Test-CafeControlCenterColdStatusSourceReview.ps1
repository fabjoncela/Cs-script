#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Native Windows PowerShell 5.1 required'}
function Check($value,[string]$message){if(-not $value){throw $message}}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $parent ('CafeCenterColdFixture-'+[guid]::NewGuid().ToString('N'))
$rootOwned=$false
$directories=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$files=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
$utf=[Text.UTF8Encoding]::new($false)
function New-ColdOwnedDirectory([string]$Path,[ref]$Owned){
    if($Path -match '[\[\]*?]'){throw 'Fixture path refused'}
    $null=New-Item -Path $Path -ItemType Directory -ErrorAction Stop
    $Owned.Value=$true
}
function Write-ColdNewFile([string]$Path,[string]$Value,[ref]$Owned){
    $stream=[IO.FileStream]::new($Path,'CreateNew','Write','None')
    try{$bytes=$utf.GetBytes($Value);$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true);$Owned.Value=$true}finally{$stream.Dispose()}
}
function Get-ColdFileDigest([string]$Path){
    $item=Get-Item -LiteralPath $Path -ErrorAction Stop
    if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -gt 128KB){throw 'Unexpected fixture file preserved'}
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Assert-ColdOwnedInventory{
    $resolved=[IO.Path]::GetFullPath($root)
    if(-not $rootOwned -or $resolved -cne $root -or [IO.Path]::GetDirectoryName($resolved) -ine $parent -or [IO.Path]::GetFileName($resolved) -cnotmatch '\ACafeCenterColdFixture-[a-f0-9]{32}\z'){throw 'Unexpected fixture root'}
    foreach($dir in @($root)+@($directories)){
        $item=Get-Item -LiteralPath $dir -ErrorAction Stop
        if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected fixture directory preserved'}
        foreach($leaf in @(Get-ChildItem -LiteralPath $dir -Force)){
            if($leaf.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Unexpected fixture reparse point preserved'}
            if($leaf.PSIsContainer){
                if(-not $directories.Contains($leaf.FullName)){throw 'Unknown fixture directory preserved'}
            }elseif(-not $files.ContainsKey($leaf.FullName) -or (Get-ColdFileDigest $leaf.FullName) -cne $files[$leaf.FullName]){
                throw 'Unknown fixture file preserved'
            }
        }
    }
}
New-ColdOwnedDirectory $root ([ref]$rootOwned)
$view=$null;$bitmap=$null;$graphic=$null;$event=$null;$job=$null
try{
    foreach($name in 'HomeRemote','ControlCenter','Managed'){
        $dir=Join-Path $root $name;$made=$false
        New-ColdOwnedDirectory $dir ([ref]$made)
        if($made){[void]$directories.Add($dir)}
    }
    $settings=Join-Path $root 'DeviceSettings.json';$made=$false
    Write-ColdNewFile $settings '{"Environment":"HomePC"}' ([ref]$made)
    if($made){$files.Add($settings,(Get-ColdFileDigest $settings))}
    # Failed root/file creation must not claim ownership of preexisting bytes.
    $collision=$false;$claimed=$false;try{New-ColdOwnedDirectory $root ([ref]$claimed)}catch{$collision=$true}
    Check ($collision -and -not $claimed -and (Get-ColdFileDigest $settings) -ceq $files[$settings]) 'Existing root collision altered sentinel'
    $collision=$false;$claimed=$false;try{Write-ColdNewFile $settings 'not allowed' ([ref]$claimed)}catch{$collision=$true}
    Check ($collision -and -not $claimed -and (Get-ColdFileDigest $settings) -ceq $files[$settings]) 'Existing file collision altered sentinel'
    $collision=$false;try{& (Join-Path $PSScriptRoot 'New-CafeControlCenterColdStatusSourceReview.ps1') -OutputDirectory $root}catch{$collision=$true}
    Check ($collision -and (Get-ColdFileDigest $settings) -ceq $files[$settings]) 'Existing generated output collision altered sentinel'
    $dir=Join-Path $root 'generated'
    $b=& (Join-Path $PSScriptRoot 'New-CafeControlCenterColdStatusSourceReview.ps1') -OutputDirectory $dir
    Check ($b.Status -ceq 'SourceReviewOnlyNoAdmission') 'Unexpected generated authority'
    $path=Join-Path $dir 'CafeControlCenterCold-ReviewOnly.ps1'
    Check ((Get-ColdFileDigest $path) -ceq $b.Digest) 'Generated fixture bytes changed'
    [void]$directories.Add($dir);$files.Add($path,$b.Digest)
    $denied=$false;try{& $path}catch{$denied=$_.Exception.Message -ceq 'Review-only Center source is not installable.'}
    Check $denied 'Normal launch allowed'
    . $path -NoShow
    Check (-not(Get-CafeCenterIndependentHomeStatusAdmissionReview)) 'Unexpected native admission'
    foreach($name in 'New-CafeCenterForm','Invoke-CafeCenterBoundHomeAction','Invoke-CafeCenterCoreOpen','Get-CafeCenterStandaloneActions','Invoke-CafeCenterCore46RepairHandoff'){
        Check (-not(Get-Command $name -CommandType Function -ErrorAction SilentlyContinue)) 'Operational callback escaped cold qualification'
    }
    function Get-CafeCenterHeldHomeStatusReview {throw 'Unadmitted native status launched'}
    function Read-CafeCenterFixedHomeStatusProcess {throw 'Unadmitted native launch'}
    $view=New-CafeCenterColdStatusShellReview $root
    $flags=[Reflection.BindingFlags]'Instance,NonPublic'
    $onShown=[Windows.Forms.Form].GetMethod('OnShown',$flags)
    $onPaint=[Windows.Forms.Control].GetMethod('OnPaint',$flags)
    $onTick=[Windows.Forms.Timer].GetMethod('OnTick',$flags)
    $onClick=[Windows.Forms.Control].GetMethod('OnClick',$flags)
    function Tick { $null=$onTick.Invoke($view.Timer,@([EventArgs]::Empty)) }
    function Drain {
        $sw=[Diagnostics.Stopwatch]::StartNew()
        while($view.Model.Job -and $sw.ElapsedMilliseconds -lt 6500){Start-Sleep -Milliseconds 30;Tick}
        Check (-not $view.Model.Job) 'Review worker failed to drain'
    }
    Check ($view.Status.Text -ceq 'Not checked / Unknown' -and -not $view.Action.Enabled -and -not $view.Model.Job) 'Initial shell performed status work'
    $null=$onShown.Invoke($view.Form,@([EventArgs]::Empty));Tick;Tick
    Check ($view.Model.Requests -eq 0 -and -not $view.Model.Job) 'Worker began before first paint'
    $bitmap=[Drawing.Bitmap]::new(500,240);$graphic=[Drawing.Graphics]::FromImage($bitmap)
    $event=[Windows.Forms.PaintEventArgs]::new($graphic,[Drawing.Rectangle]::new(0,0,500,240))
    $null=$onPaint.Invoke($view.Form,@($event));Check ($view.Model.Painted -and -not $view.Model.Job) 'Paint synchronously performed status work'
    Tick
    Check ($view.Model.Requests -eq 1 -and $view.Model.Job -and -not $view.Model.Job.Invocation -and -not $view.Action.Enabled) 'Cold runspace opened synchronously or enabled action'
    Drain
    Check ($view.Model.Finished -eq 1 -and $view.Model.Rows.Count -eq 4 -and @($view.Model.Capabilities).Count -eq 0 -and -not $view.Action.Enabled) 'Unbound Home claimed fresh capability or action'
    $rows=@($view.Model.Rows)
    $now=[DateTime]::UtcNow.Ticks
    Check (Test-CafeCenterColdCapabilityReview @() $rows $now) 'Fresh empty capability projection refused'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Core') $rows $now)) 'Core capability admitted on Home rows'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Home','Open','Start','Unpair') $rows $now)) 'Unknown capability admitted'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Home','Open','Start','Open') $rows $now)) 'Duplicate capability admitted'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Home,Open','Start') $rows $now)) 'Concatenated capability admitted'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Home','Open,Start') $rows $now)) 'Concatenated capability admitted'
    Check (-not(Test-CafeCenterColdCapabilityReview @('home','Open','Start') $rows $now)) 'Case-altered capability admitted'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Home','Open',3) $rows $now)) 'Nonstring capability admitted'
    Check (-not(Test-CafeCenterColdCapabilityReview '' $rows $now)) 'Scalar empty capability admitted'
    Check (-not(Test-CafeCenterColdCapabilityReview $null $rows $now)) 'Null capability array admitted'
    $badRows=@($rows|ForEach-Object {$_|Select-Object *})
    $badRows[0].Id='cafe,agent';$badRows[1].Id=''
    Check (-not(Test-CafeCenterColdCapabilityReview @() $badRows $now)) 'Concatenated row IDs admitted'
    $badRows[0].Id=@('cafe','agent');$badRows[1].Id='agent'
    Check (-not(Test-CafeCenterColdCapabilityReview @() $badRows $now)) 'Array-valued row ID admitted'
    Check (Test-CafeCenterColdCapabilityReview @('Home','Open','Start') $rows $now) 'Closed inert Home capability vector refused'
    Check (-not(Test-CafeCenterColdCapabilityReview @('Home','Open','Start') $rows ($now+[TimeSpan]::FromSeconds(16).Ticks))) 'Stale capability evidence admitted'
    # Actual native opening cancellation must not invoke the worker and must
    # retain the one job until asynchronous open cleanup is complete.
    $job=Start-CafeCenterStatusJob -Root $root
    Check ($job -and -not $job.Invocation) 'Expected asynchronous opening'
    $r=Read-CafeCenterStatusJob $job -Cancel
    $watch=[Diagnostics.Stopwatch]::StartNew()
    while(-not $job.Finished -and $watch.ElapsedMilliseconds -lt 6500){Start-Sleep -Milliseconds 30;$r=Read-CafeCenterStatusJob $job -Cancel}
    Check ($job.Finished -and -not $job.Invocation -and $r.Status -ceq 'Unavailable') 'Cancelled open started or failed to drain'
    $job=$null
    $job=Start-CafeCenterStatusJob -Root $root -Now ([DateTime]::UtcNow.AddSeconds(-20).Ticks)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    while(-not $job.Finished -and $watch.ElapsedMilliseconds -lt 6500){Start-Sleep -Milliseconds 30;$r=Read-CafeCenterStatusJob $job}
    Check ($job.Finished -and $r.Status -ceq 'Unavailable') 'Expired row evidence was accepted'
    $job=$null
    Assert-ColdOwnedInventory
    [IO.File]::WriteAllText($settings,'{"Environment":"InternetCafe"}',$utf)
    $files[$settings]=Get-ColdFileDigest $settings
    $null=$onClick.Invoke($view.Refresh,@([EventArgs]::Empty))
    Check ($view.Model.Rows.Count -eq 0 -and -not $view.Action.Enabled) 'Refresh retained old actionable evidence'
    Tick;Drain
    Check ($view.Model.Requests -eq 2 -and $view.Model.Rows.Count -eq 1 -and @($view.Model.Capabilities).Count -eq 0 -and -not $view.Action.Enabled) 'Regular Core mode acquired Home capabilities'
    $foreign=Join-Path $root 'foreign-sentinel.txt';$foreignOwned=$false
    Write-ColdNewFile $foreign 'foreign sentinel' ([ref]$foreignOwned)
    $digest=Get-ColdFileDigest $foreign
    $refused=$false;try{Assert-ColdOwnedInventory}catch{$refused=$true}
    Check ($refused -and $foreignOwned -and (Get-ColdFileDigest $foreign) -ceq $digest -and (Get-ColdFileDigest $settings) -ceq $files[$settings]) 'Foreign inventory did not preserve sentinel'
    [IO.File]::Delete($foreign) # created explicitly by this test, exact bytes just checked
    'PASS: inert first paint, async opening, one worker, cancellation, exact ordinal capability projection, stale refusal, mode separation, collision sentinels, no action authority.'
}finally{
    if($job -and -not $job.Finished){$sw=[Diagnostics.Stopwatch]::StartNew();while(-not $job.Finished -and $sw.ElapsedMilliseconds -lt 6500){$null=Read-CafeCenterStatusJob $job -Cancel;Start-Sleep -Milliseconds 30}}
    if($view){$view.Timer.Stop();if($view.Model.Job){$sw=[Diagnostics.Stopwatch]::StartNew();while(-not $view.Model.Job.Finished -and $sw.ElapsedMilliseconds -lt 6500){$null=Read-CafeCenterStatusJob $view.Model.Job -Cancel;Start-Sleep -Milliseconds 30}};$view.Timer.Dispose();$view.Form.Dispose()}
    if($event){$event.Dispose()};if($graphic){$graphic.Dispose()};if($bitmap){$bitmap.Dispose()}
    if(($job -and -not $job.Finished) -or ($view -and $view.Model.Job -and -not $view.Model.Job.Finished)){throw 'Fixture job cleanup unconfirmed; scratch retained'}
    if($rootOwned){
        Assert-ColdOwnedInventory
        foreach($leaf in @($files.Keys)){Assert-ColdOwnedInventory;[IO.File]::Delete($leaf);[void]$files.Remove($leaf)}
        foreach($dir in @($directories)){Assert-ColdOwnedInventory;[IO.Directory]::Delete($dir,$false);[void]$directories.Remove($dir)}
        [IO.Directory]::Delete($root,$false)
    }
}
