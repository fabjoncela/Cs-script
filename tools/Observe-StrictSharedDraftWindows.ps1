#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeStrictDraftReview.psm1') -Force
# Only generated inert vectors from the reviewed Python reference are read.
$inputText=[Console]::In.ReadToEnd()
$vectors=ConvertFrom-Json -InputObject $inputText
if($vectors.contractVersion -ne 1){throw 'Unexpected vector contract'}
$results=[Collections.Generic.List[object]]::new()
foreach($case in $vectors.cases){
    $snapshot=ConvertFrom-Json -InputObject $case.snapshotJson
    $request=ConvertFrom-Json -InputObject $case.requestJson
    $before=ConvertTo-Json -InputObject $snapshot -Depth 50 -Compress
    $beforeRequest=ConvertTo-Json -InputObject $request -Depth 50 -Compress
    try{
        $value=Invoke-CafeStrictDraftReview -Catalogue $vectors.catalogue -Snapshot $snapshot -Request $request
        $observed=[ordered]@{status='accept';value=$value}
    }catch [ArgumentException]{
        $observed=[ordered]@{status='reject';reason=$_.Exception.Message}
    }
    if(-not [string]::Equals($before,(ConvertTo-Json -InputObject $snapshot -Depth 50 -Compress),[StringComparison]::Ordinal) -or -not [string]::Equals($beforeRequest,(ConvertTo-Json -InputObject $request -Depth 50 -Compress),[StringComparison]::Ordinal)){throw ('Mutated input: '+$case.id)}
    $results.Add([ordered]@{id=$case.id;observed=$observed})
}
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::Write((ConvertTo-Json -InputObject @($results.ToArray()) -Depth 50 -Compress))
