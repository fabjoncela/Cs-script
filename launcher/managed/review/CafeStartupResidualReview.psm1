#Requires -Version 5.1
# REVIEW ONLY: no normal launcher or release path imports this module.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:StageNames=[ordered]@{
    LauncherParent='Launcher initialization';DashboardParent='Dashboard construction'
    InitialGap='Review initial gap';NativeHelpers='Display and NVIDIA helper initialization'
    ProfileDefinitions='Profile definitions and state';ProfileToDevice='Review profile-to-device gap'
    DeviceSettings='Review device settings';DeviceToProfile='Review device-to-profile gap'
    ProfileSettings='Local profile settings load';PreLayout='Review pre-layout gap'
    Layout='Dashboard layout';DashboardHelpers='Dashboard helper setup'
    ActionTiles='Dashboard action tiles';ProfileCards='Profile card creation'
    ToolsTiles='Tools & Apps tiles';ManualDpi='Manual DPI controls'
    LogControls='LIVE LOGS controls';Finalization='Dashboard finalization'
}
function Get-ReviewSha([byte[]]$Bytes){$sha=[Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}}
function Test-ReviewTime($Value){
    if($Value -isnot [double] -and $Value -isnot [single] -and $Value -isnot [int] -and $Value -isnot [long]){return $false}
    $n=[double]$Value;return (-not [double]::IsNaN($n) -and -not [double]::IsInfinity($n) -and $n -ge 0 -and $n -le 120000)
}
function Get-CafeStartupResidualReview {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Entries,[Parameter(Mandatory)]$PaintMs)
    if(-not (Test-ReviewTime $PaintMs) -or $PaintMs -le 0 -or $Entries.Count -gt 500){throw 'Invalid review timing bounds.'}
    $paint=[double]$PaintMs
    $lookup=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $observed=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach($key in $script:StageNames.Keys){$lookup.Add($script:StageNames[$key],$key)}
    foreach($entry in $Entries){
        if($null -eq $entry -or $entry.Name -isnot [string] -or -not $lookup.ContainsKey($entry.Name)){continue}
        if(-not [string]::Equals($entry.Group,'Startup',[StringComparison]::Ordinal) -or -not [string]::Equals($entry.Type,'Local',[StringComparison]::Ordinal)){continue}
        $key=$lookup[$entry.Name]
        if($observed.ContainsKey($key)){throw 'Duplicate fixed startup review stage.'}
        if(-not (Test-ReviewTime $entry.StartOffsetMs) -or -not (Test-ReviewTime $entry.ElapsedMs) -or $entry.IsComplete -isnot [bool]){throw 'Invalid fixed startup review row.'}
        $start=[double]$entry.StartOffsetMs;$end=$start+[double]$entry.ElapsedMs
        if($end -gt 120000){throw 'Invalid fixed startup review interval.'}
        $completed=$entry.IsComplete -and [string]::Equals($entry.Outcome,'Success',[StringComparison]::Ordinal) -and $start -le $paint -and $end -le $paint
        # An incomplete, failed, or post-paint row is not measured zero.
        $observed.Add($key,@{Complete=$completed;Start=$start;End=$end})
    }
    $rows=@();$intervals=@()
    foreach($key in $script:StageNames.Keys){
        $parent=$key -cin @('LauncherParent','DashboardParent')
        if(-not $observed.ContainsKey($key)){$rows+=@{Stage=$key;State='Missing';StartMs=-1;EndMs=-1;ElapsedMs=-1;Parent=$parent};continue}
        $item=$observed[$key]
        if(-not $item.Complete){$rows+=@{Stage=$key;State='IncompleteAtPaint';StartMs=-1;EndMs=-1;ElapsedMs=-1;Parent=$parent};continue}
        $rows+=@{Stage=$key;State='Measured';StartMs=[Math]::Round($item.Start,3);EndMs=[Math]::Round($item.End,3);ElapsedMs=[Math]::Round($item.End-$item.Start,3);Parent=$parent}
        if(-not $parent){$intervals+=$item}
    }
    # Union, not sum: layout and helper spans may nest. Parent spans never
    # cover over missing detail. No private names, URIs, or raw row text leave.
    $covered=0.0;$left=-1.0;$right=-1.0
    foreach($span in @($intervals|Sort-Object {$_['Start']},{$_['End']})){
        if($left -lt 0){$left=$span.Start;$right=$span.End;continue}
        if($span.Start -le $right){$right=[Math]::Max($right,$span.End)}
        else{$covered+=$right-$left;$left=$span.Start;$right=$span.End}
    }
    if($left -ge 0){$covered+=$right-$left}
    [pscustomobject]@{Kind='StartupResidualReviewOnly';Clock='CafeTimingTrace';PaintMs=[Math]::Round($paint,3);CoveredLeafUnionMs=[Math]::Round($covered,3);UnattributedMs=[Math]::Round([Math]::Max(0,$paint-$covered),3);Rows=$rows}
}
function New-CafeStartupResidualReviewSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)][byte[]]$LauncherBytes,[Parameter(Mandatory)][string]$ExpectedSha256)
    # Exact archived source only. This function produces a distinct review
    # candidate in memory and never writes, executes, or admits it.
    if($LauncherBytes.Length -lt 1 -or $LauncherBytes.Length -gt 4MB -or $ExpectedSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or (Get-ReviewSha $LauncherBytes) -cne $ExpectedSha256){throw 'Review source digest differs.'}
    $utf=[Text.UTF8Encoding]::new($false,$true);$text=$utf.GetString($LauncherBytes);$nl="`r`n"
    if($text -match '(?<!\r)\n|\r(?!\n)' -or $text.Contains('CAFE_STARTUP_RESIDUAL_REVIEW') -or $text.Contains('CafeResidualReview')){throw 'Unexpected review source shape.'}
    $marker='# POWERSHELL_GUI'+$nl
    if([regex]::Matches($text,[regex]::Escape($marker)).Count -ne 1){throw 'Expected one exact launcher payload marker.'}
    $offset=$text.IndexOf($marker,[StringComparison]::Ordinal)+$marker.Length
    $prefix=$text.Substring(0,$offset);$body=$text.Substring($offset)
    $errors=$null;$tokens=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($body,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Archived payload does not parse.'}
    $lines=$body -split '\r\n';$top=@($ast.EndBlock.Statements|ForEach-Object {$_.Extent.StartLineNumber-1})
    $anchors=[ordered]@{
        Init='$script:CafeLauncherInitializationTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Launcher initialization'' -Group Startup'
        ProfileStart='$script:ProfileDefinitionsTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Profile definitions and state'' -Group Startup'
        ProfileEnd='Complete-CafeTimingOperation -Id $script:ProfileDefinitionsTimingId -Outcome ''Success'''
        Device='Load-FaceitDeviceSettingsAtStartup'
        ProfileSettings='$script:ProfileSettingsLoadTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Local profile settings load'' -Group Startup'
        PreLayout='function Add-CafeCacheBust {'
        Layout='$script:DashboardConstructionTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Dashboard construction'' -Group Startup'
    }
    $positions=@{};$last=-1
    foreach($key in $anchors.Keys){
        $matches=@(for($i=0;$i -lt $lines.Count;$i++){if([string]::Equals($lines[$i],$anchors[$key],[StringComparison]::Ordinal)){$i}})
        if($matches.Count -ne 1 -or $matches[0] -notin $top -or $matches[0] -le $last){throw 'Expected exact ordered top-level review anchor.'}
        $last=$matches[0];$positions[$key]=$last
    }
    $before=@{};$after=@{};$inserted=@{}
    function New-ReviewMark([string]$Label,[string[]]$Statements){
        $block=@('# CAFE_STARTUP_RESIDUAL_REVIEW_BEGIN '+$Label)+$Statements+@('# CAFE_STARTUP_RESIDUAL_REVIEW_END '+$Label)
        $inserted[$Label]=$block;return ,$block
    }
    # Fixed diagnostic calls only, no wrapping/moving the original control
    # flow. If a real operation throws, its review span remains incomplete.
    $after[$positions.Init]=New-ReviewMark 'InitialStart' @('$script:CafeResidualReviewInitial=Start-CafeTimingOperation -Type ''Local'' -Name ''Review initial gap'' -Group Startup')
    $before[$positions.ProfileStart]=New-ReviewMark 'InitialEnd' @('Complete-CafeTimingOperation -Id $script:CafeResidualReviewInitial -Outcome ''Success''')
    $after[$positions.ProfileEnd]=New-ReviewMark 'ProfileEnd' @('$script:CafeResidualReviewProfileToDevice=Start-CafeTimingOperation -Type ''Local'' -Name ''Review profile-to-device gap'' -Group Startup')
    $before[$positions.Device]=New-ReviewMark 'DeviceStart' @('Complete-CafeTimingOperation -Id $script:CafeResidualReviewProfileToDevice -Outcome ''Success''','$script:CafeResidualReviewDevice=Start-CafeTimingOperation -Type ''Local'' -Name ''Review device settings'' -Group Startup')
    $after[$positions.Device]=New-ReviewMark 'DeviceEnd' @('Complete-CafeTimingOperation -Id $script:CafeResidualReviewDevice -Outcome ''Success''','$script:CafeResidualReviewDeviceToProfile=Start-CafeTimingOperation -Type ''Local'' -Name ''Review device-to-profile gap'' -Group Startup')
    $before[$positions.ProfileSettings]=New-ReviewMark 'ProfileSettingsStart' @('Complete-CafeTimingOperation -Id $script:CafeResidualReviewDeviceToProfile -Outcome ''Success''')
    $before[$positions.PreLayout]=New-ReviewMark 'PreLayoutStart' @('$script:CafeResidualReviewPreLayout=Start-CafeTimingOperation -Type ''Local'' -Name ''Review pre-layout gap'' -Group Startup')
    $before[$positions.Layout]=New-ReviewMark 'PreLayoutEnd' @('Complete-CafeTimingOperation -Id $script:CafeResidualReviewPreLayout -Outcome ''Success''')
    $result=@(for($i=0;$i -lt $lines.Count;$i++){if($before.ContainsKey($i)){$before[$i]};$lines[$i];if($after.ContainsKey($i)){$after[$i]}})
    $candidate=$result -join $nl;$errors=$null;$tokens=$null;$null=[Management.Automation.Language.Parser]::ParseInput($candidate,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Instrumented review source does not parse.'}
    # Independently remove each exact block, once, and require original bytes.
    $reversed=$candidate
    foreach($block in $inserted.Values){$literal=($block -join $nl)+$nl;if([regex]::Matches($reversed,[regex]::Escape($literal)).Count -ne 1){throw 'Review block reversal differs.'};$reversed=$reversed.Replace($literal,'')}
    if((Get-ReviewSha ($utf.GetBytes($prefix+$reversed))) -cne $ExpectedSha256){throw 'Review source reconstruction differs.'}
    $reviewBytes=$utf.GetBytes($prefix+$candidate)
    [pscustomobject]@{Kind='StartupResidualSourceReviewOnly';OriginalSha256=$ExpectedSha256;CandidateSha256=(Get-ReviewSha $reviewBytes);ReviewLauncherBytes=$reviewBytes;InsertedBlocks=$inserted.Count}
}
Export-ModuleMember -Function Get-CafeStartupResidualReview,New-CafeStartupResidualReviewSource
