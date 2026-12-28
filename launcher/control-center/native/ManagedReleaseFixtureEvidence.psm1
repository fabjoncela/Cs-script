# Read-only exact job shape for selected status-only companion build evidence.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert-CafeSelectedCenterBuildJobs {
    param([Parameter(Mandatory)]$Inventory)
    $jobs=@($Inventory.jobs)
    if(($Inventory.total_count -isnot [int] -and $Inventory.total_count -isnot [long]) -or $Inventory.total_count -ne $jobs.Count){throw 'Unexpected selected status-only build job inventory.'}
    $old=@{'fixtures'='success';'center-status-only-candidate'='success';'candidate'='skipped';'continue-routine'='skipped';'publish-home'='skipped'}
    $shards=@{'fixture-center-starter'='Disposable Center, release-locator and Starter fixtures';'fixture-package'='Disposable package, proof and first-install fixtures';'fixture-home-lifecycle'='Disposable Home lifecycle, update and settings fixtures';'fixture-core-extra'='Review only Internet Cafe setup, foreground update and release separation'}
    $aggregate=@('Verify exact fixture inventory and aggregate refusal behavior','Require every selected fixture family to succeed')
    $marker=$false
    foreach($j in $jobs){
        if($j.name -isnot [string]){throw 'Selected status-only build job name differs.'}
        if($j.name.StartsWith('fixture-',[StringComparison]::Ordinal)){$marker=$true}
        if($j.name -ceq 'fixtures' -and $j.PSObject.Properties['steps']){
            foreach($step in @($j.steps)){if($step.name -cin $aggregate){$marker=$true}}
        }
    }
    $expected=$old.Clone()
    if($marker){foreach($name in $shards.Keys){$expected[$name]=if($name -ceq 'fixture-core-extra'){'skipped'}else{'success'}}}
    if($jobs.Count -ne $expected.Count){throw 'Unexpected selected status-only build job inventory.'}
    foreach($name in $expected.Keys){
        $rows=@($jobs|Where-Object name -CEQ $name)
        if($rows.Count -ne 1 -or ($rows[0].run_attempt -isnot [int] -and $rows[0].run_attempt -isnot [long]) -or $rows[0].run_attempt -ne 1 -or $rows[0].conclusion -cne $expected[$name]){throw 'Selected status-only build job evidence differs.'}
        if($rows[0].status -cne 'completed'){throw 'Selected status-only build job evidence differs.'}
        $required=@()
        if($name -ceq 'fixtures'){
            # Historical five-row metadata is admitted only with the actual
            # old native fixture step. A truncated new aggregate is not old.
            $required=if($marker){$aggregate}else{@('Disposable release and rollback fixtures')}
        }elseif($marker -and $shards.ContainsKey($name) -and $name -cne 'fixture-core-extra'){$required=@($shards[$name])}
        foreach($stepName in $required){
            if(-not $rows[0].PSObject.Properties['steps']){throw 'Selected status-only fixture step evidence differs.'}
            $matches=@($rows[0].steps|Where-Object name -CEQ $stepName)
            if($matches.Count -ne 1 -or $matches[0].conclusion -cne 'success'){throw 'Selected status-only fixture step evidence differs.'}
        }
    }
}
Export-ModuleMember -Function Assert-CafeSelectedCenterBuildJobs
