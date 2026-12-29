# Windows PowerShell 5.1; construct only. Never start a device flow or use real credentials.
param([switch]$LiteralBaseline)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$lines=[IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
if($marker -lt 0){throw 'Missing portable marker.'}
$source=[string]::Join("`r`n",[string[]]$lines[($marker+1)..($lines.Length-1)])
$tokens=$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw 'Launcher failed native parsing.'}
foreach($name in @('Expand-CafeFeatureSource','New-CafeGitHubDeviceFlowWorker')){
    $fn=@($ast.FindAll({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name},$true))
    if($fn.Count -ne 1){throw ('Missing or duplicate function: '+$name)}
    if($name -ceq 'Expand-CafeFeatureSource'){. ([scriptblock]::Create($fn[0].Extent.Text))}
    else{$factory=$fn[0].Extent.Text}
}
$packed=[regex]::Matches($factory,"\(Expand-CafeFeatureSource '([A-Za-z0-9+/=]+)'\)")
if($packed.Count -ne 1){throw 'Expected exactly one compressed literal.'}
$canonical=[IO.File]::ReadAllText((Join-Path $root 'shared-features/GitHubDeviceFlowWorker.cs'),[Text.UTF8Encoding]::new($false,$true))
$decoded=Expand-CafeFeatureSource $packed[0].Groups[1].Value
if($decoded -cne $canonical -or $decoded -match '(?<!\r)\n|\r(?!\n)' -or $decoded.EndsWith("`r`n")){
    throw 'Exact decoded CRLF C# literal changed.'
}
# The new source file may evolve in a separately reviewed code change; do not
# require a perpetual historic hash. This test compares canonical and embedded bytes.
if($LiteralBaseline){$factory=$factory.Replace($packed[0].Value,"@'`r`n"+$canonical+"`r`n'@")}
. ([scriptblock]::Create($factory))
function Get-CafeTimingDelegates {
    [pscustomobject]@{Start=[Func[string,string,string,long]]{param($a,$b,$c)throw 'No network permitted in construction fixture.'};Complete=[Action[long,string,int]]{param($a,$b,$c)throw 'No network permitted in construction fixture.'}}
}
if('CafeGitHubDeviceFlowWorker' -as [type]){throw 'Worker type was eagerly compiled.'}
$watch=[Diagnostics.Stopwatch]::StartNew()
$first=New-CafeGitHubDeviceFlowWorker -ClientId 'SYNTHETIC-NOT-A-CLIENT' -Repository 'invalid.example/test'
$firstMs=$watch.Elapsed.TotalMilliseconds
$watch.Restart()
$second=New-CafeGitHubDeviceFlowWorker -ClientId 'SYNTHETIC-NOT-A-CLIENT' -Repository 'invalid.example/test'
$warmMs=$watch.Elapsed.TotalMilliseconds
try{
    foreach($worker in @($first,$second)){
        if($worker.GetType().FullName -cne 'CafeGitHubDeviceFlowWorker' -or $worker.IsBusy -or -not $worker.WorkerReportsProgress -or -not $worker.WorkerSupportsCancellation -or $null -ne $worker.TakeAccessToken() -or $null -ne $worker.ErrorText){throw 'Worker construction contract changed.'}
        $worker.ClearAccessToken()
    }
}finally{$first.Dispose();$second.Dispose()}
[pscustomobject]@{LiteralBaseline=[bool]$LiteralBaseline;FirstUseMs=[math]::Round($firstMs,2);WarmUseMs=[math]::Round($warmMs,2);DecodedBytes=[Text.Encoding]::UTF8.GetByteCount($decoded);Result='PASS construction only; no device flow or network'}

# Another optional legacy script is byte-exact packed to preserve the seed cap.
# Parse only; never call the driver function, spawn its helper or change GPU state.
$driver=@($ast.FindAll({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Set-CafeCs2DriverLowLatencyUltra'},$true))
if($driver.Count -ne 1){throw 'Missing or duplicate optional NVIDIA helper function'}
$driverPacked=[regex]::Matches($driver[0].Extent.Text,'\$helper=Expand-CafeFeatureSource ''([A-Za-z0-9+/=]+)''')
if($driverPacked.Count -ne 1){throw 'Expected single packed optional NVIDIA script'}
$driverLiteral=[IO.File]::ReadAllText((Join-Path $root 'shared-features/NvidiaLowLatencyHelper.ps1'),[Text.UTF8Encoding]::new($false,$true))
$driverDecoded=Expand-CafeFeatureSource $driverPacked[0].Groups[1].Value
if($driverDecoded -cne $driverLiteral -or $driverDecoded -match '(?<!\r)\n|\r(?!\n)' -or $driverDecoded.EndsWith([string][char]13+[char]10)){throw 'Optional NVIDIA exact literal changed'}
$driverTokens=$driverErrors=$null
$null=[Management.Automation.Language.Parser]::ParseInput($driverDecoded,[ref]$driverTokens,[ref]$driverErrors)
if(@($driverErrors).Count){throw 'Optional NVIDIA helper did not parse'}
'PASS: optional NVIDIA script exact CRLF expansion and native parse only; no driver execution.'
