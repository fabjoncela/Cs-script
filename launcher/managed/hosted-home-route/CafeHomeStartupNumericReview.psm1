#Requires -Version 5.1
# Review-only parsing of existing bounded Home timing surfaces. No file reads,
# process/UI operation, trust proof, enrollment, or production integration.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Stages=@('NativePreflight','NativeResources','NativeStage','ControllerBootstrap','OwnerAndContext',
    'ActivityFence','DesktopAndSession','EnrollmentRoute','Pairing','RuntimeSelection','RuntimeProof',
    'HeldPayload','FinalGate','RunspaceSetup')

function ConvertFrom-CafeHomeDesktopStartupTimingLine {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Line)
    # Match only the fixed existing UTC logger format. Do not output the
    # original text or error details, and never interpret it as boot proof.
    if($Line.Length -gt 1024 -or $Line -cnotmatch '\A([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{7}Z) HomeDesktopStartup (PayloadDispatch|Aborted) (.*)\z'){
        throw 'Invalid Home timing line.'
    }
    $stampText=$Matches[1];$outcome=$Matches[2];$body=$Matches[3]
    $stamp=[DateTime]::MinValue
    if(-not [DateTime]::TryParseExact($stampText,'o',[Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::RoundtripKind,[ref]$stamp) -or $stamp.Kind -ne [DateTimeKind]::Utc){
        throw 'Invalid Home timing timestamp.'
    }
    $values=[ordered]@{};$capped=[Collections.Generic.List[string]]::new()
    foreach($name in $script:Stages){$values[$name]=$null}
    $last=-1
    if($body.Length){
        foreach($part in $body.Split(' ')){
            if($part -cnotmatch '\A([A-Za-z]+)=([0-9]{1,5})ms\z'){throw 'Invalid Home timing stage.'}
            $name=$Matches[1];$ms=[int]$Matches[2]
            $index=[Array]::IndexOf($script:Stages,$name)
            if($index -le $last -or $index -lt 0 -or $ms -gt 60000){throw 'Unexpected Home timing stage or order.'}
            # IndexOf uses case-sensitive ordinal String.Equals here.
            if($name -cne $script:Stages[$index]){throw 'Unexpected Home timing stage name.'}
            # Native preflight/resources/stage, bootstrap and managed stages
            # all clamp at 60s in the existing producer. A saturated value
            # is a lower bound, not an exact observation or median sample.
            if($ms -eq 60000){$capped.Add($name)}else{$values[$name]=$ms}
            $last=$index
        }
    }
    # The log stops at dispatch; this is neither click-to-paint nor a full
    # monotonic end-to-end trace. Unknown stays null, not zero.
    [pscustomobject]@{Kind='HomeDesktopDispatchNumericReviewOnly';Utc=$stampText;Outcome=$outcome;
        Stages=$values;Unknown=@($script:Stages|Where-Object {$null -eq $values[$_]});CappedAtLeast60000Ms=@($capped.ToArray())}
}
function ConvertFrom-CafeHomeStartupTimingHeader {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Header,[Parameter(Mandatory)][string]$ReadSource)
    # The hosted UI fixture must first verify the existing exact label, owner
    # and HWND; this function parses only its en-US numeric projection.
    $number='(?:0|[1-9][0-9]{0,2}(?:,[0-9]{3})*)\.[0-9]'
    if($Header.Length -gt 240 -or $Header -cnotmatch ('\AFirst dashboard paint: (pending|'+$number+' ms) {4}\| {4}Startup checks: ('+$number+') ms \((complete|in progress)\) {4}\| {4}App-observed wait time; overlapping requests are shown individually\. Latest 500 operations\.\z')){
        throw 'Invalid Home timing header.'
    }
    $paintText=$Matches[1];$checksText=$Matches[2];$complete=$Matches[3] -ceq 'complete'
    $culture=[Globalization.CultureInfo]::GetCultureInfo('en-US')
    $paint=if($paintText -ceq 'pending'){$null}else{[double]::Parse($paintText.Substring(0,$paintText.Length-3),$culture)}
    $checks=[double]::Parse($checksText,$culture)
    if($checks -gt 120000 -or ($null -ne $paint -and ($paint -gt 120000 -or $paint -gt $checks)) -or ($complete -and $null -eq $paint)){
        throw 'Inconsistent Home timing header.'
    }
    $source=switch -CaseSensitive ($ReadSource){
        'Read source: Backend API' {'Backend'}
        'Read source: GitHub fallback' {'GitHubMirror'}
        'Read source: Local data' {'LocalFallback'}
        'Read source: Local pending edits' {'LocalPending'}
        'Read source: Checking backend' {'Checking'}
        'Unknown' {'Unknown'}
        default {throw 'Invalid Home timing read source.'}
    }
    [pscustomobject]@{Kind='HomeAppClockNumericReviewOnly';PaintMs=$paint;ChecksMs=$(if($complete){$checks}else{$null});
        ChecksComplete=$complete;ReadSource=$source}
}
function Get-CafeHomeStartupNumericSummary {
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$KnownMilliseconds=@(),[object]$UnknownCount=0)
    if($null -eq $KnownMilliseconds -or $UnknownCount -isnot [int] -or $UnknownCount -lt 0 -or $UnknownCount -gt 50 -or
       $KnownMilliseconds.Count+$UnknownCount -gt 50){throw 'Invalid Home timing observation count.'}
    $numeric=[Collections.Generic.List[double]]::new()
    foreach($item in $KnownMilliseconds){
        # Do not let PowerShell's parameter binder turn null, a boolean,
        # numeric-looking string or arbitrary object into a measured zero.
        if($null -eq $item -or ($item -isnot [byte] -and $item -isnot [sbyte] -and $item -isnot [int16] -and
           $item -isnot [uint16] -and $item -isnot [int32] -and $item -isnot [uint32] -and $item -isnot [int64] -and
           $item -isnot [uint64] -and $item -isnot [single] -and $item -isnot [double] -and $item -isnot [decimal])){
            throw 'Invalid Home numeric observation type.'
        }
        $ms=[double]$item
        if([double]::IsNaN($ms) -or [double]::IsInfinity($ms) -or $ms -lt 0 -or $ms -gt 120000){throw 'Unbounded Home timing observation.'}
        $numeric.Add($ms)
    }
    $sorted=@($numeric.ToArray()|Sort-Object)
    $med=$null;$worst=$null
    if($sorted.Count){
        $mid=[int][Math]::Floor($sorted.Count/2)
        $med=if($sorted.Count%2){$sorted[$mid]}else{($sorted[$mid-1]+$sorted[$mid])/2}
        $worst=$sorted[-1]
    }
    [pscustomobject]@{Kind='HomeNumericSummaryReviewOnly';KnownCount=$KnownMilliseconds.Count;
        UnknownCount=$UnknownCount;MedianMs=$med;WorstMs=$worst}
}
Export-ModuleMember -Function ConvertFrom-CafeHomeDesktopStartupTimingLine,ConvertFrom-CafeHomeStartupTimingHeader,Get-CafeHomeStartupNumericSummary
