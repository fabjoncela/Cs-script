param([string]$ProfileName,[string]$ResponseJson,[type]$Validator)

if([string]::IsNullOrWhiteSpace($ResponseJson)){throw 'Graphics history response is empty.'}
$response=ConvertFrom-Json -InputObject $ResponseJson -ErrorAction Stop
if([string]$response.profile -cne $ProfileName){throw 'Graphics history profile mismatch.'}
$revisions=@($response.revisions)
$validCount=if($Validator){$Validator::HasValidListSize($revisions.Count)}else{$revisions.Count -ge 1 -and $revisions.Count -le 50}
if(-not $validCount){throw 'Graphics history revision list is invalid.'}
$versions=New-Object 'System.Collections.Generic.List[object]'
$previous=[int]::MaxValue
for($index=0;$index -lt $revisions.Count;$index++){
    $item=$revisions[$index]
    if($Validator){
        $revision=$Validator::ParseOlderRevision([string]$item.revision,$previous)
    }else{
        $revision=0
        if(-not [int]::TryParse([string]$item.revision,[ref]$revision) -or $revision -ge $previous){$revision=0}
    }
    if($revision -lt 1){throw 'Graphics history revisions are invalid or out of order.'}
    $previous=$revision
    if($Validator){
        $dateUtc=$Validator::FormatCreatedUtc([string]$item.createdUtc)
    }else{
        $date=[DateTimeOffset]::MinValue
        $dateUtc=if([DateTimeOffset]::TryParse([string]$item.createdUtc,[ref]$date)){$date.ToUniversalTime().ToString('o')}
    }
    if(-not $dateUtc){throw 'Graphics history date is invalid.'}
    $preset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $item.graphics
    if($index -gt 0 -and $versions.Count -lt 3){
        $versions.Add([pscustomobject]@{Revision=$revision;DateUtc=$dateUtc;Message=('Backend revision '+$revision);Graphics=$preset})
    }
}
return @($versions.ToArray())
