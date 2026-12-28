# Fixed hosted source-only owner/main gate; no production authority.
function Assert-CafeDurableHolderHostedContext([bool]$RequireReadToken){
 if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
    $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_ACTOR_ID -cne '99296979' -or
    $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
    $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-control-center-durable-status-holder-build.yml@refs/heads/main' -or
    $env:CAFE_DURABLE_HOLDER_CONFIRMATION -cne 'BUILD-DURABLE-STATUS-HOLDER-NO-INSTALL' -or
    -not (Test-CafeDurableHolderInputHash $env:APPROVED_HOLDER_SOURCE 40) -or $env:GITHUB_SHA -cne $env:APPROVED_HOLDER_SOURCE -or
    -not (Test-CafeDurableHolderInputHash $env:APPROVED_NATIVE_PLAN_SHA 64) -or ($RequireReadToken -and -not $env:GH_TOKEN)){
  throw 'Exact owner hosted-main durable holder build only.'
 }
 $head=& git rev-parse HEAD
 if($LASTEXITCODE -or $head -cne $env:APPROVED_HOLDER_SOURCE){throw 'Exact holder checkout unavailable.'}
 $status=@(& git status --porcelain)
 if($LASTEXITCODE -or $status.Count){throw 'Exact holder checkout unavailable.'}
}
