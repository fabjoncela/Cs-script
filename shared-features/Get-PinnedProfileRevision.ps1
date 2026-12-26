param([string]$ProfileName,[int]$Revision,[type]$Validator)

if(-not $script:GamingProfiles.Contains($ProfileName) -or $Revision -lt 1){throw 'Profile history revision is invalid.'}
$uri=$script:BackendBaseUrl+'/v1/profiles/'+[Uri]::EscapeDataString($ProfileName)+'/history/'+$Revision
$response=Get-CafeHttpBytes -Uri $uri -MaxBytes 4194304
$payload=ConvertFrom-CafeCloudJson -Bytes $response.Bytes
$received=[int]$payload.revision
$matchesRevision=if($Validator){$Validator::MatchesPinnedRevision($received,$Revision)}else{$received -eq $Revision}
if(-not $matchesRevision){throw 'Backend returned a different profile history revision.'}
if($Validator){
    $dateUtc=$Validator::FormatCreatedUtc([string]$payload.createdUtc)
}else{
    $date=[DateTimeOffset]::MinValue
    $dateUtc=if([DateTimeOffset]::TryParse([string]$payload.createdUtc,[ref]$date)){$date.ToUniversalTime().ToString('o')}
}
if(-not $dateUtc){throw 'Profile history date is invalid.'}
$snapshot=Assert-CafeCloudSnapshot -ProfileName $ProfileName -Profile $payload.profile -Graphics $payload.graphics `
    -Cfg ([string]$payload.cfg) -Revision $Revision -Source 'Backend'
$snapshot|Add-Member -NotePropertyName CreatedUtc -NotePropertyValue $dateUtc
return $snapshot
