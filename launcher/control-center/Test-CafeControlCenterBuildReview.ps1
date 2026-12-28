#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Compare every action used by this workflow to the existing proven release
# workflow's exact pins. A well-shaped but nonexistent SHA must fail PR CI,
# not the first genuine build-only attempt.
$workflowRoot=Join-Path $PSScriptRoot '../../.github/workflows'
$independent=[IO.File]::ReadAllText((Join-Path $workflowRoot 'cafe-control-center-github-release-review.yml'))
$managed=[IO.File]::ReadAllText((Join-Path $workflowRoot 'cafe-managed-github-release.yml'))
foreach($action in @('checkout','attest','upload-artifact')){
    $pattern='(?m)uses:\s*actions/'+[regex]::Escape($action)+'@([a-f0-9]{40})(?=\s|$)'
    $known=@([regex]::Matches($managed,$pattern)|ForEach-Object {$_.Groups[1].Value}|Sort-Object -Unique)
    $actual=@([regex]::Matches($independent,$pattern)|ForEach-Object {$_.Groups[1].Value}|Sort-Object -Unique)
    if($known.Count -ne 1 -or $actual.Count -ne 1 -or $known[0] -cne $actual[0]){throw ('Independent workflow action pin differs from proven managed workflow: '+$action)}
}
$check=Join-Path $PSScriptRoot 'Assert-CafeControlCenterBuildReview.ps1'
$git=(Get-Command git.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterBuildReview-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
function Git([string[]]$a){$out=@(& $git -C $root @a);if($LASTEXITCODE){throw 'Disposable Git command failed.'};return $out}
function Reject($args,[string]$case){$denied=$false;try{$null=& $check @args}catch{$denied=$true};if(-not $denied){throw ('Unexpected build approval: '+$case)}}
try{
    $null=Git @('init','-q','--template=')
    $null=Git @('config','user.name','Disposable fixture')
    $null=Git @('config','user.email','fixture@example.invalid')
    $null=Git @('config','core.autocrlf','false')
    $null=Git @('config','commit.gpgsign','false')
    $hooks=Join-Path $root '.git\disabled-hooks';$null=[IO.Directory]::CreateDirectory($hooks)
    $null=Git @('config','core.hooksPath',$hooks)
    $dir=Join-Path $root 'launcher\control-center';$null=[IO.Directory]::CreateDirectory($dir)
    $file=Join-Path $dir 'CafeControlCenter.ps1'
    [IO.File]::WriteAllBytes($file,[Text.UTF8Encoding]::new($false).GetBytes("# inert exact candidate`n"))
    $null=Git @('add','--','launcher/control-center/CafeControlCenter.ps1')
    $null=Git @('commit','-q','-m','fixture')
    $sha=[string](@(Git @('rev-parse','HEAD'))[0])
    $tag='cafe-github-control-center-v2026.12.25.1'
    $null=Git @('tag',$tag)
    $null=Git @('update-ref','refs/remotes/origin/main',$sha)
    $params=@{RepositoryRoot=$root;Repository='fabjoncela/Cs-script';TagRef=('refs/tags/'+$tag);EventSourceSha=$sha;ApprovedSourceSha=$sha;
        ApprovedCompanionSha256=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant();Confirmation='BUILD-ONLY-NO-PUBLISH'}
    $result=& $check @params
    if($result.Status -cne 'BuildOnlyReviewAccepted' -or $result.SourceSha -cne $sha -or $result.CompanionSha256 -cne $params.ApprovedCompanionSha256){throw 'Exact committed candidate not accepted.'}
    foreach($case in @(
        @{field='Repository';value='other/Cs-script'},
        @{field='TagRef';value='refs/heads/main'},
        @{field='TagRef';value='refs/tags/cafe-github-home-v2026.12.25.1'},
        @{field='TagRef';value='refs/tags/cafe-github-control-center-v2026.02.31.1'},
        @{field='Confirmation';value='Yes'},
        @{field='ApprovedSourceSha';value=('a'*40)},
        @{field='ApprovedCompanionSha256';value=('a'*64)}
    )){
        $bad=$params.Clone();$bad[$case.field]=$case.value;Reject $bad $case.field
    }
    # Clean checkout and exact committed blob are independent requirements.
    [IO.File]::AppendAllText($file,'changed')
    Reject $params 'dirty exact payload'
    $null=Git @('checkout','--','launcher/control-center/CafeControlCenter.ps1')
    [IO.File]::WriteAllText((Join-Path $root 'unexpected.txt'),'dirty')
    Reject $params 'untracked checkout'
    [IO.File]::Delete((Join-Path $root 'unexpected.txt'))
    [IO.File]::AppendAllText($file,"# next commit`n")
    $null=Git @('add','--','launcher/control-center/CafeControlCenter.ps1');$null=Git @('commit','-q','-m','second')
    $second=[string](@(Git @('rev-parse','HEAD'))[0])
    Reject $params 'tag differs from checkout'
    $null=Git @('tag','-f',$tag,$second)
    $new=$params.Clone();$new.EventSourceSha=$second;$new.ApprovedSourceSha=$second;$new.ApprovedCompanionSha256=(Get-FileHash -LiteralPath $file).Hash.ToLowerInvariant()
    Reject $new 'off reviewed main'
    $null=Git @('update-ref','refs/remotes/origin/main',$second)
    $accepted=& $check @new
    if($accepted.SourceSha -cne $second){throw 'Exact second reviewed main build not accepted.'}
    Reject $params 'stale source after tag moves'
    [IO.File]::WriteAllBytes($file,[Text.UTF8Encoding]::new($true).GetPreamble()+[Text.Encoding]::UTF8.GetBytes("# changed`n"))
    $null=Git @('add','--','launcher/control-center/CafeControlCenter.ps1');$null=Git @('commit','-q','-m','bom')
    $third=[string](@(Git @('rev-parse','HEAD'))[0])
    $null=Git @('tag','-f',$tag,$third);$null=Git @('update-ref','refs/remotes/origin/main',$third)
    $new.EventSourceSha=$third;$new.ApprovedSourceSha=$third;$new.ApprovedCompanionSha256=(Get-FileHash -LiteralPath $file).Hash.ToLowerInvariant()
    Reject $new 'noncanonical committed bytes'
    'PASS: exact manual build-only tag/commit/digest, reviewed-main ancestry, committed blob bytes, dirty/moved tag/foreign inputs rejected; no real tags or artifacts created.'
}finally{
    $actual=(Resolve-Path -LiteralPath $root).ProviderPath
    if([IO.Path]::GetDirectoryName($actual) -ine [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') -or [IO.Path]::GetFileName($actual) -cnotmatch '\ACafeCenterBuildReview-[a-f0-9]{32}\z'){throw 'Refusing unrelated cleanup.'}
    Remove-Item -LiteralPath $actual -Recurse -Force
}
