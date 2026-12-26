#Requires -Version 5.1
param([Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
# Generate a separate inert qualification from the exact reviewed combined
# source. No normal launch, canonical pin change, or installation.
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$temp=Join-Path $parent ('CafeCenterColdSource-'+[guid]::NewGuid().ToString('N'))
$target=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $target){throw 'Review output must be new'}
function Replace-ColdOne([string]$s,[string]$old,[string]$next){
    $i=$s.IndexOf($old,[StringComparison]::Ordinal)
    if($i -lt 0 -or $s.IndexOf($old,$i+$old.Length,[StringComparison]::Ordinal) -ge 0){throw 'Cold review source anchor mismatch'}
    $s.Substring(0,$i)+$next+$s.Substring($i+$old.Length)
}
function Normalize-Cold([string]$s){$s.Replace([string][char]13+[char]10,[string][char]10)}
try{
    $b=& (Join-Path $PSScriptRoot 'New-CafeControlCenterCombinedSourceReview.ps1') -OutputDirectory $temp
    if($b.Status -cne 'SourceReviewOnlyNoAdmission'){throw 'Unexpected combined review admission'}
    $path=Join-Path $temp 'CafeControlCenterCombined-ReviewOnly.ps1'
    $s=Normalize-Cold ([IO.File]::ReadAllText($path))
    $helper=Normalize-Cold ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControlCenterColdCapabilityReview.ps1')))
    $s=Replace-ColdOne $s 'function Start-CafeCenterStatusJob(' ($helper+[char]10+'function Start-CafeCenterStatusJob(')
    $old=@'
    $runspace=$null;$powershell=$null
    try{
'@
    $next=@'
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $runspace=$null;$powershell=$null
    try{
'@
    $s=Replace-ColdOne $s (Normalize-Cold $old) (Normalize-Cold $next)
    $s=Replace-ColdOne $s "'Get-CafeCenterCore46RepairEligibility')" "'Get-CafeCenterCore46RepairEligibility','Get-CafeCenterColdCapabilityReview','Test-CafeCenterColdCapabilityReview')"
    $s=Replace-ColdOne $s '        $runspace.Open()' '        # Status polling admits invocation after asynchronous opening.'
    $old=@'
            $rows
        }.ToString()).AddArgument($Root).AddArgument($Now).AddArgument([bool]$IncludeRetainedProof)
'@
    $next=@'
            $caps=@(Get-CafeCenterColdCapabilityReview $root $rows)
            if(-not(Test-CafeCenterColdCapabilityReview $caps $rows ([DateTime]::UtcNow.Ticks))){throw 'Status evidence expired'}
            [pscustomobject]@{Rows=$rows;Capabilities=$caps}
        }.ToString()).AddArgument($Root).AddArgument($Now).AddArgument([bool]$IncludeRetainedProof)
'@
    $s=Replace-ColdOne $s (Normalize-Cold $old) (Normalize-Cold $next)
    $old=@'
        $watch=[Diagnostics.Stopwatch]::StartNew()
        $invocation=$powershell.BeginInvoke()
        return @{Power=$powershell;Runspace=$runspace;Invocation=$invocation;Watch=$watch;Stopping=$null;Finished=$false}
'@
    $next=@'
        $runspace.OpenAsync()
        return @{Power=$powershell;Runspace=$runspace;Invocation=$null;Watch=$watch;Stopping=$null;Finished=$false;Abandon=$false}
'@
    $s=Replace-ColdOne $s (Normalize-Cold $old) (Normalize-Cold $next)
    $next=@'
    if(-not $Job.Invocation){
        if($Cancel -or $Job.Watch.ElapsedMilliseconds -gt 15000){$Job.Abandon=$true}
        $state=$Job.Runspace.RunspaceStateInfo.State.ToString()
        if($state -cin @('BeforeOpen','Opening')){return [pscustomobject]@{Status=$(if($Job.Abandon){'Stopping'}else{'Checking'});Rows=@()}}
        if($Job.Abandon -or $state -cne 'Opened'){
            $Job.Power.Dispose();$Job.Runspace.Dispose();$Job.Finished=$true
            return [pscustomobject]@{Status='Unavailable';Rows=@()}
        }
        try{$Job.Invocation=$Job.Power.BeginInvoke()}catch{
            $Job.Power.Dispose();$Job.Runspace.Dispose();$Job.Finished=$true
            return [pscustomobject]@{Status='Unavailable';Rows=@()}
        }
        return [pscustomobject]@{Status='Checking';Rows=@()}
    }
    if($Job.Stopping){
'@
    $s=Replace-ColdOne $s '    if($Job.Stopping){' (Normalize-Cold $next)
    $old=@'
        $rows=@($Job.Power.EndInvoke($Job.Invocation))
        if($Job.Power.HadErrors -or $rows.Count -notin @(1,4)){return [pscustomobject]@{Status='Unavailable';Rows=@()}}
        return [pscustomobject]@{Status='Checked';Rows=$rows}
'@
    $next=@'
        $result=@($Job.Power.EndInvoke($Job.Invocation))
        if($Job.Power.HadErrors -or $result.Count -ne 1 -or $Job.Watch.ElapsedMilliseconds -gt 15000){return [pscustomobject]@{Status='Unavailable';Rows=@()}}
        $rows=@($result[0].Rows);$caps=@($result[0].Capabilities)
        if(-not(Test-CafeCenterColdCapabilityReview $caps $rows ([DateTime]::UtcNow.Ticks)) -or $Job.Watch.ElapsedMilliseconds -gt 15000){return [pscustomobject]@{Status='Unavailable';Rows=@()}}
        return [pscustomobject]@{Status='Checked';Rows=$rows;Capabilities=$caps}
'@
    $s=Replace-ColdOne $s (Normalize-Cold $old) (Normalize-Cold $next)
    # Retain only the fixed worker closure, not the canonical action shell,
    # installer callbacks or any operational Action function. This output
    # cannot be used to call the former full form even with -NoShow.
    $shell=Normalize-Cold ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControlCenterColdStatusShellReview.ps1')))
    if(-not $s.Contains('Review-only Center source is not installable.')){throw 'Missing review-only launch guard'}
    $names=@('Test-CafeCenterFile','Read-CafeCenterJson','Get-CafeCenterField','Test-CafeCenterLiveAgent','Get-CafeCenterExactDigest','Get-CafeCenterPairTag','Get-CafeCenterBindingEntropy','Get-CafeCenterBoundHomeTrust','Test-CafeCenterLocalPathPresent','Get-CafeCenterCoreEntryTrust','New-CafeCenterStatusRow','Get-CafeCenterStatusAgent','Get-CafeCenterVerifiedStatus','Read-CafeCenterCoreEntryPlan','Get-CafeCenterStateFileDigest','Get-CafeCenterVerifiedCoreRuntimeStatus','Get-CafeCenterStatusFreshness','ConvertFrom-CafeCenterHomeStatusReceipt','Get-CafeCenterHomeStatusReviewProjection','ConvertFrom-CafeCenterHomeTransportOutput','Read-CafeCenterFixedHomeStatusProcess','Test-CafeCenterHomeTransportMode','Get-CafeCenterHeldHomeStatusReview','Get-CafeCenterIndependentHomeStatusAdmissionReview','Test-CafeCenterIndependentHomeStatusAdmissionReview','Set-CafeCenterRetainedHomeStatusReview','Get-CafeCenterCore46RepairCatalog','Test-CafeCenterCore46RepairPlan','Test-CafeCenterCore46RepairCmdLiteral','Test-CafeCenterCore46RepairDirectory','Get-CafeCenterCore46RepairEligibility','Get-CafeCenterColdCapabilityReview','Test-CafeCenterColdCapabilityReview')
    $whitelist='        $functions=@('+ (($names|ForEach-Object {"'$_'"}) -join ',') +')'
    if(-not $s.Contains($whitelist)){throw 'Fixed worker function closure changed'}
    $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Transformed review parse failed'}
    $definitions=@(foreach($name in ($names+@('Start-CafeCenterStatusJob','Read-CafeCenterStatusJob'))){
        $fn=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
        if($fn.Count -ne 1){throw 'Fixed review function missing or ambiguous'}
        $fn[0].Extent.Text
    })
    $guard=@'
#Requires -Version 5.1
param([switch]$NoShow)
if(-not $NoShow){throw 'Review-only Center source is not installable.'}
'@
    $s=(Normalize-Cold $guard)+[char]10+($definitions -join [char]10)+[char]10+$shell
    $utf=[Text.UTF8Encoding]::new($false);$bytes=$utf.GetBytes($s)
    if($bytes.Length -gt 128KB){throw 'Cold review exceeds existing companion ceiling'}
    $tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw ('Cold review parse failed: '+$errors[0].Message)}
    $null=[IO.Directory]::CreateDirectory($target)
    $file=[IO.FileStream]::new((Join-Path $target 'CafeControlCenterCold-ReviewOnly.ps1'),'CreateNew','Write','None')
    try{$file.Write($bytes,0,$bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
    [pscustomobject]@{Status='SourceReviewOnlyNoAdmission';Bytes=$bytes.Length}
}finally{
    $item=Get-Item -LiteralPath $temp -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -match '^CafeCenterColdSource-[a-f0-9]{32}$' -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $temp -Recurse -Force}
}
