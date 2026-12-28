#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Assert-CafeCoreRoutinePilot($Run,$Jobs,$Artifact,$Listed,[long]$Id,[string]$Version) {
    if($Id -lt 1 -or $Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $Run.id -ne $Id -or $Run.head_sha -cnotmatch '\A[a-f0-9]{40}\z' -or $Run.head_branch -cne 'main' -or
       $Run.event -cne 'workflow_dispatch' -or $Run.status -cne 'completed' -or $Run.conclusion -cne 'success' -or
       $Run.path -cnotin @('.github/workflows/cafe-core-routine-pilot.yml','.github/workflows/cafe-core-routine-pilot.yml@refs/heads/main') -or
       $Run.repository.full_name -cne 'fabjoncela/Cs-script' -or $Run.head_repository.full_name -cne 'fabjoncela/Cs-script'){
        throw 'Routine Core pilot must be the exact trusted main hosted workflow.'
    }
    foreach($name in @('prepare','standard-user (Setup)','standard-user (Update)','standard-user (Rollback)','receipt')){
        $row=@($Jobs|Where-Object {$_.name -ceq $name})
        if($row.Count -ne 1 -or $row[0].conclusion -cne 'success' -or $row[0].run_attempt -ne $Run.run_attempt){
            throw 'Routine Core setup, two-version update, rollback and receipt must pass in one attempt.'
        }
    }
    if($Artifact.name -cne 'routine-core-pilot-receipt' -or $Artifact.expired -isnot [bool] -or $Artifact.expired -or
       $Artifact.digest -cnotmatch '\Asha256:[a-f0-9]{64}\z' -or $Artifact.workflow_run.id -ne $Id -or
       $Artifact.workflow_run.head_sha -cne $Run.head_sha -or $Listed.total_count -ne 1 -or
       @($Listed.artifacts).Count -ne 1 -or $Listed.artifacts[0].id -ne $Artifact.id){
        throw 'Routine Core receipt must be the unique retained artifact from this successful pilot.'
    }
}

function Get-CafeCoreRoutinePilotReceipt([string]$Version,[long]$Id,[string]$CurrentSource) {
    if($env:CAFE_CORE_ROUTINE_PUBLISH_APPROVED -cne 'true' -or $env:GITHUB_ACTIONS -cne 'true' -or
       $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
       $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
       $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-core-github-promote.yml@refs/heads/main' -or
       $CurrentSource -cnotmatch '\A[a-f0-9]{40}\z' -or $Id -lt 1 -or -not $env:GH_TOKEN){
        throw 'Owner-approved Core routine publishing policy is unavailable.'
    }
    $repo='fabjoncela/Cs-script'
    $gh=(Get-Command gh.exe -CommandType Application -ErrorAction Stop).Source
    function Read-Api([string]$Endpoint){
        $raw=& $gh api --hostname github.com "repos/$repo/$Endpoint"
        if($LASTEXITCODE){throw 'Routine Core pilot metadata read failed.'}
        $raw|ConvertFrom-Json -ErrorAction Stop
    }
    $run=Read-Api "actions/runs/$Id"
    $jobs=(Read-Api "actions/runs/$Id/attempts/$($run.run_attempt)/jobs").jobs
    $list=Read-Api "actions/runs/$Id/artifacts?name=routine-core-pilot-receipt"
    if($list.total_count -ne 1 -or @($list.artifacts).Count -ne 1){throw 'No unique routine Core pilot receipt.'}
    $artifact=Read-Api "actions/artifacts/$($list.artifacts[0].id)"
    Assert-CafeCoreRoutinePilot $run $jobs $artifact $list $Id $Version
    $dir=Join-Path $env:RUNNER_TEMP ('CafeRoutineCoreReceipt-'+[guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($dir)
    # GitHub's exact retained outer archive digest is part of the evidence.
    # Follow only the authenticated API redirect; the temporary storage URL is
    # used without the workflow token, never logged or executed.
    if($artifact.size_in_bytes -lt 1 -or $artifact.size_in_bytes -gt 16384){throw 'Oversized routine receipt artifact.'}
    Add-Type -AssemblyName System.Net.Http
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $handler=[Net.Http.HttpClientHandler]::new();$handler.AllowAutoRedirect=$false
    $client=[Net.Http.HttpClient]::new($handler);$client.Timeout=[TimeSpan]::FromSeconds(30)
    $response=$null;$body=$null;$archive=$null
    try{
        $req=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,"https://api.github.com/repos/$repo/actions/artifacts/$($artifact.id)/zip")
        try{
            $req.Headers.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$env:GH_TOKEN)
            $req.Headers.UserAgent.ParseAdd('CafeRoutineCorePublisher')
            $req.Headers.Accept.ParseAdd('application/vnd.github+json')
            $response=$client.SendAsync($req,[Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        }finally{$req.Dispose()}
        $location=$response.Headers.Location
        if([int]$response.StatusCode -notin @(301,302,303,307,308) -or -not $location -or -not $location.IsAbsoluteUri -or $location.Scheme -cne 'https' -or $location.UserInfo){throw 'Unexpected receipt storage redirect.'}
        $response.Dispose();$response=$null
        $response=$client.GetAsync($location,[Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        if([int]$response.StatusCode -ne 200){throw 'Unable to obtain exact retained receipt archive.'}
        $body=$response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        $path=Join-Path $dir 'receipt.zip'
        $dest=[IO.FileStream]::new($path,'CreateNew','Write','None')
        try{
            $buf=New-Object byte[] 8192;$total=0
            while(($n=$body.Read($buf,0,$buf.Length)) -gt 0){
                $total+=$n
                if($total -gt 16384){throw 'Receipt archive exceeds its bounded size.'}
                $dest.Write($buf,0,$n)
            }
        }finally{$dest.Dispose()}
        if($total -ne $artifact.size_in_bytes -or ('sha256:'+(Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant()) -cne $artifact.digest){throw 'Routine receipt outer archive digest changed.'}
        $archive=[IO.Compression.ZipFile]::OpenRead($path)
        if($archive.Entries.Count -ne 1 -or $archive.Entries[0].FullName -cne 'routine-core-receipt.json' -or $archive.Entries[0].Length -lt 1 -or $archive.Entries[0].Length -gt 4096){throw 'Unexpected routine receipt archive inventory.'}
        $reader=[IO.StreamReader]::new($archive.Entries[0].Open(),[Text.UTF8Encoding]::new($false,$true))
        try{$receipt=$reader.ReadToEnd()}finally{$reader.Dispose()}
    }catch{throw 'Exact routine Core receipt archive download or digest failed.'}
    finally{
        if($archive){$archive.Dispose()}
        if($body){$body.Dispose()}
        if($response){$response.Dispose()}
        $client.Dispose()
    }
    $parsed=ConvertFrom-Json -InputObject $receipt -ErrorAction Stop
    $fields=@('tag','source','runId','artifactId','artifactSha256','manifestSha256','runtimeSha256','proofSha256','setupArtifactId','setupArtifactSha256','setupSha256','setupProofSha256')
    if(@($parsed.PSObject.Properties.Name).Count -ne $fields.Count -or @($parsed.PSObject.Properties.Name|Where-Object {$_ -cnotin $fields}).Count -or $parsed.tag -cne "cafe-github-core-v$Version" -or $parsed.source -cnotmatch '\A[a-f0-9]{40}\z'){
        throw 'Routine receipt does not identify the exact requested candidate.'
    }
    $planPath='.github/cafe-routine-release.json'
    $planSha=& git log --first-parent --full-history -1 --format=%H -- $planPath
    if($LASTEXITCODE -or $planSha -cne $parsed.source){throw 'Routine receipt differs from current reviewed main plan source.'}
    $plan=Get-Content -LiteralPath $planPath -Raw | ConvertFrom-Json -ErrorAction Stop
    if($plan.schema -ne 1 -or $plan.family -cne 'Core' -or $plan.version -cne $Version -or @($plan.PSObject.Properties.Name).Count -ne 3){throw 'Routine receipt differs from current reviewed Core version plan.'}
    $title="Pilot Core $Version $($parsed.source) $($parsed.runId)"
    if($run.display_title -cne $title){throw 'Routine pilot coordinates differ from its exact retained receipt.'}
    foreach($range in @("$($parsed.source)...$($run.head_sha)","$($run.head_sha)...$CurrentSource")){
        $comparison=Read-Api "compare/$range"
        if($comparison.status -cnotin @('ahead','identical') -or $comparison.merge_base_commit.sha -cne ($range -split '\.\.\.')[0]){throw 'Routine pilot and candidate must be ancestors of current reviewed main.'}
    }
    # The existing exact candidate approval validator and publisher continue to
    # verify run, original artifact ID/digest, every file hash, attestation,
    # repository release locking and immutable draft inventory. This only
    # substitutes the receipt source after the protected policy grants it.
    return ('['+$receipt+']')
}

Export-ModuleMember -Function Assert-CafeCoreRoutinePilot,Get-CafeCoreRoutinePilotReceipt
