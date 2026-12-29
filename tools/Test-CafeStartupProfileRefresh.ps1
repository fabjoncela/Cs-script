# Real isolated jobs plus mocked transport. No production files or network.
[CmdletBinding()]
param([string]$ManagedPayloadPath)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$sourcePath=if($ManagedPayloadPath){$ManagedPayloadPath}else{Join-Path (Split-Path -Parent $PSScriptRoot) 'cafe.bat'}
$src=[IO.File]::ReadAllLines($sourcePath)
$marker=[Array]::IndexOf($src,'# POWERSHELL_GUI')
$t=$null;$e=$null
$ast=[Management.Automation.Language.Parser]::ParseInput(($src[($marker+1)..($src.Length-1)] -join [Environment]::NewLine),[ref]$t,[ref]$e)
if($e.Count){throw $e[0]}
$names=@('ConvertFrom-CafeCloudJson','Assert-CafeCloudSnapshot','ConvertTo-CafeGraphicsPreset','Get-CafeCS2CfgSensitivity','ConvertTo-CafeCS2Sensitivity','Get-CafeBackendSnapshotData','Get-CafeMirrorSnapshotData','Get-CafeBackendSnapshot','Get-CafeMirrorSnapshot','Assert-CafeMirrorRevision','Get-CafeCloudSnapshot','Refresh-ProfileFromBackend','Get-CafeStartupProfileToken','Start-CafeInitialProfileRefresh','Complete-CafeInitialProfileRefresh')
if($ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Expand-CafeFeatureSource'},$true)){$names+='Expand-CafeFeatureSource'}
if($ManagedPayloadPath){
    $names+=@('Initialize-CafeManagedStartupReadType','Get-CafeManagedCancellableStartupHttpBytes','Stop-CafeManagedStartupProfileWorker','Start-CafeProcessInitialProfileRefresh','Complete-CafeProcessInitialProfileRefresh')
}
foreach($name in $names){
    $fn=$ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    if($fn.Count -ne 1){throw ('Missing '+$name)}
    Invoke-Expression $fn[0].Extent.Text
}
$text=$ast.Extent.Text
if($text -notmatch '(?s)\$startupTimer\.Add_Tick\(\{.*?Start-CafeInitialProfileRefresh.*?\}\).*?\$form\.Add_Paint\(\{.*?MarkDashboardReady\(\).*?\$startupTimer\.Start\(\)'){throw 'Startup network dispatch must follow window readiness.'}
Add-Type -AssemblyName System.Windows.Forms
function Get-CafeHttpBytes {
    param([string]$Uri,[int]$MaxBytes=1048576,[string[]]$BatchUris)
    if($BatchUris){foreach($value in $BatchUris){Get-CafeHttpBytes -Uri $value -MaxBytes $MaxBytes};return}
    Start-Sleep -Milliseconds 400
    if($Uri -match 'fail'){throw 'Mock network outage'}
    $route=([Uri]$Uri).AbsolutePath
    $profile='{"ProfileName":"FabMode","SchemaVersion":1,"CfgDownloadUrl":"/v1/cfg/fab.cfg","LogitechDPI":850}'
    $graphics='{"ProfileName":"FabMode","ScalingMode":2,"Settings":{"Width":1280,"Height":960,"AspectRatioMode":0,"Fullscreen":1,"MSAASamples":4,"ShadowQuality":1,"DynamicShadows":0,"TextureDetail":1,"ShaderQuality":1,"ParticleDetail":1,"AmbientOcclusion":0,"HDRDetail":0,"NvidiaReflex":1,"TextureFiltering":1,"FSRDetail":0,"VSync":0,"CMAA":0}}'
    $cfg='sensitivity "1.5"'
    switch -Wildcard ($route) {
        '*/profiles/*' {$payload=$profile}
        '*/graphics/*' {$payload=$graphics}
        '*/cfg/*' {$payload=$cfg}
        '*/mirror-manifest.json' {
            $hashes=@{};$sha=[Security.Cryptography.SHA256]::Create()
            try{
                foreach($kind in @('profile','graphics','cfg')){$hashes[$kind]=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes((Get-Variable $kind -ValueOnly)))).Replace('-','').ToLowerInvariant()}
            }finally{$sha.Dispose()}
            $payload=@{schemaVersion=1;repository='fabjoncela/cafelauncher-backend-mirror';branch='main';generation=1;profiles=@{FabMode=@{revision=11;files=@{profile='profiles/FabMode.json';graphics='graphics/FabMode.json';cfg='cfg/fab.cfg'};sha256=$hashes}}}|ConvertTo-Json -Depth 8 -Compress
        }
        default {throw 'Mock route invalid'}
    }
    [pscustomobject]@{Bytes=[Text.Encoding]::UTF8.GetBytes($payload);Headers=@{'X-Profile-Revision'=$(if($Uri -match 'revision-mismatch' -and $route -like '*/cfg/*'){'12'}else{'11'})}}
}
$priorManaged=$env:CAFE_MANAGED_LAUNCH
if($ManagedPayloadPath){
    # Test-only transport substitution inside this disposable fixture.
    # Use exactly the same inert transport function body in the candidate.
    Set-Item -Path Function:Get-CafeManagedCancellableStartupHttpBytes -Value (Get-Command Get-CafeHttpBytes -CommandType Function).ScriptBlock
    $env:CAFE_MANAGED_LAUNCH='1'
}
$script:SelectedProfile='FabMode'
$script:GamingProfiles=@{FabMode=@{ConfigFile='fab.cfg';ScalingMode=2;LogitechDPI=800}}
$script:GraphicsPresets=@{}
$script:BackendRevisions=@{FabMode=10}
$script:BackendRevisionRollbackApprovals=@{}
$script:BackendSnapshots=@{}
$script:PendingSync=@{FabMode=$false}
$script:ProfileRefreshStatus=@{}
$script:BackendBaseUrl='https://example.invalid'
$script:MirrorRawBase='https://fail.invalid'
$script:ReadSource='Checking'
$script:ProfileSettingsPath=Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N')+'-cafe-profile-fixture.json')
$script:Saved=0
$script:ProfileTerminals=0
$script:Rollbacks=0
$script:UiThread=[Threading.Thread]::CurrentThread.ManagedThreadId
$form=[pscustomobject]@{Enabled=$true}
function Set-CafeProfileStartupControlsReady {}
function Start-CafeTimingOperation {param($Type,$Name,$Group);return 1}
function Complete-CafeTimingOperation {param($Id,$Outcome);$script:Outcome=$Outcome}
function Complete-CafeStartupPart {param([bool]$Profile);if(-not $Profile){throw 'Unexpected update terminal'};$script:ProfileTerminals++}
function Update-SelectedProfileCard {param($Name)}
function Set-CafeCloudReadSourceDisplay {param($Source);$script:ReadSource=$Source}
function Write-Log {param($Message,$Level)}
function Import-ProfileValues {param($ProfileName,$SavedProfile,$SourceLabel);$script:GamingProfiles[$ProfileName].LogitechDPI=$SavedProfile.LogitechDPI}
function Save-ProfileSettings {
    if([Threading.Thread]::CurrentThread.ManagedThreadId -ne $script:UiThread){throw 'Cache mutated off UI thread'}
    $script:Saved++
}
function Confirm-CafeBackendRevisionRollback {param($ProfileName,$Snapshot);$script:Rollbacks++;return ($Snapshot.Revision -ge $script:BackendRevisions[$ProfileName])}
function Finish-Fixture {
    $deadline=[DateTime]::UtcNow.AddSeconds(20)
    while($script:StartupProfileJob.State -notin @('Completed','Failed','Stopped') -and [DateTime]::UtcNow -lt $deadline){Start-Sleep -Milliseconds 50}
    if($script:StartupProfileJob.State -notin @('Completed','Failed','Stopped')){throw 'Worker timeout'}
    Complete-CafeInitialProfileRefresh
}
try{
    $watch=[Diagnostics.Stopwatch]::StartNew()
    Start-CafeInitialProfileRefresh
    $dispatch=$watch.ElapsedMilliseconds
    if($ManagedPayloadPath -and $script:StartupProfileJob.GetType().FullName -cne 'CafeManagedStartupReadWorkerV1'){throw 'Managed candidate silently used process fallback.'}
    if($script:StartupProfileJob.State -eq 'Completed' -or $script:Saved){throw 'Worker did not dispatch asynchronously'}
    Finish-Fixture
    if($script:Saved -ne 1 -or $script:GamingProfiles['FabMode'].LogitechDPI -ne 850 -or $script:BackendRevisions['FabMode'] -ne 11 -or $script:ReadSource -ne 'Backend'){throw ('Verified startup response was not applied: '+$script:ReadSource+' '+$script:Outcome)}
    if($ManagedPayloadPath -and $text.Contains('Cafe.SharedFeatures.GraphicsPresetV1') -and -not ('Cafe.SharedFeatures.GraphicsPresetV1' -as [type])){
        throw 'The managed startup runspace did not load the shared graphics validator.'
    }
    Write-Host ('Mock network 3x400ms dispatched in '+$dispatch+'ms; result committed at '+$watch.ElapsedMilliseconds+'ms, on UI thread.')
    $script:BackendBaseUrl='https://revision-mismatch.invalid'
    Start-CafeInitialProfileRefresh
    Finish-Fixture
    if($script:Saved -ne 1 -or $script:BackendRevisions['FabMode'] -ne 11 -or $script:ReadSource -ne 'LocalFallback'){throw 'Mixed backend revisions changed the saved profile.'}
    $script:BackendBaseUrl='https://example.invalid'
    Start-CafeInitialProfileRefresh
    $script:GamingProfiles['FabMode'].LogitechDPI=925
    Finish-Fixture
    if($script:Saved -ne 1 -or $script:GamingProfiles['FabMode'].LogitechDPI -ne 925 -or $script:Outcome -ne 'Skipped'){throw 'Delayed response overwrote a local edit'}
    Start-CafeInitialProfileRefresh
    $script:StartupProfileInvalid=$true
    Finish-Fixture
    if($script:Saved -ne 1 -or $script:Outcome -ne 'Skipped'){throw 'Newer request was overwritten'}
    Start-CafeInitialProfileRefresh
    [IO.File]::WriteAllText($script:ProfileSettingsPath,'fixture edit')
    Finish-Fixture
    if($script:Saved -ne 1 -or $script:Outcome -ne 'Skipped'){throw 'Changed local cache file was overwritten'}
    $script:BackendBaseUrl='https://fail.invalid'
    Start-CafeInitialProfileRefresh
    Finish-Fixture
    if($script:Saved -ne 1 -or $script:GamingProfiles['FabMode'].LogitechDPI -ne 925 -or $script:ReadSource -ne 'LocalFallback'){throw 'Failure changed local cached values'}
    $script:BackendBaseUrl='https://example.invalid'
    $script:BackendRevisions['FabMode']=12
    Start-CafeInitialProfileRefresh
    Finish-Fixture
    if($script:Saved -ne 1 -or $script:BackendRevisions['FabMode'] -ne 12 -or $script:Rollbacks -ne 2){throw 'Approval or revision floor bypassed'}
    # The normal action path still obtains and verifies its own fresh snapshot.
    $script:BackendRevisions['FabMode']=10
    if((Refresh-ProfileFromBackend 'FabMode') -ne 'Backend' -or $script:Saved -ne 2){throw 'Normal profile action no longer verifies its own snapshot'}
    # Same production mirror validation executes inside the read-only worker,
    # then the original UI-side revision-floor checks gate any cache update.
    $script:BackendBaseUrl='https://fail.invalid'
    $script:MirrorRawBase='https://mirror.invalid'
    Start-CafeInitialProfileRefresh
    Finish-Fixture
    if($script:Saved -ne 3 -or $script:ReadSource -cne 'GitHubMirror'){throw 'Valid mirror worker fallback failed'}
    $script:BackendRevisions['FabMode']=12
    Start-CafeInitialProfileRefresh
    Finish-Fixture
    if($script:Saved -ne 3 -or $script:BackendRevisions['FabMode'] -ne 12 -or $script:ReadSource -ne 'LocalFallback'){throw 'Stale mirror worker result bypassed revision floor'}
    $script:PendingSync['FabMode']=$true
    Start-CafeInitialProfileRefresh
    if((Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue) -or $script:ReadSource -ne 'LocalPending'){throw 'Pending local edits triggered a startup cloud request.'}
    if($script:ProfileTerminals -ne 10){throw 'Each profile attempt or intentional skip needs a terminal readiness state.'}
    if($ManagedPayloadPath){
        # Force timer construction failure after an actual managed worker
        # dispatch. Its object must be canceled/released without UI wait,
        # no overlapping fallback job or profile save.
        $script:PendingSync['FabMode']=$false
        $script:BackendBaseUrl='https://example.invalid'
        $script:FailTimerFixture=$true
        $script:FailedTimerWorker=$null
        function New-Object {
            param([Parameter(Position=0)][string]$TypeName,[object[]]$ArgumentList)
            if($script:FailTimerFixture -and $TypeName -ceq 'System.Windows.Forms.Timer'){$script:FailedTimerWorker=$script:StartupProfileJob;throw 'Inert timer creation failure'}
            Microsoft.PowerShell.Utility\New-Object @PSBoundParameters
        }
        $savedBefore=$script:Saved
        Start-CafeInitialProfileRefresh
        $script:FailTimerFixture=$false
        if((Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue) -or -not $script:FailedTimerWorker -or
            $script:FailedTimerWorker.GetType().FullName -cne 'CafeManagedStartupReadWorkerV1' -or $script:Saved -ne $savedBefore -or
            $script:Outcome -cne 'Failed' -or $script:ProfileTerminals -ne 11){throw 'Failed timer did not terminally cancel the dispatched worker.'}
        $until=[DateTime]::UtcNow.AddSeconds(5)
        while(-not $script:FailedTimerWorker.Released -and [DateTime]::UtcNow -lt $until){Start-Sleep -Milliseconds 20}
        if(-not $script:FailedTimerWorker.Released){throw 'Failed timer retained dispatched worker resources.'}
    }
    Write-Host 'PASS: deferred worker, stale edit/request rejection, fallback retention, revision floor and independently verified actions.'
}finally{
    [IO.File]::Delete($script:ProfileSettingsPath)
    if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){
        if($ManagedPayloadPath){Stop-CafeManagedStartupProfileWorker $script:StartupProfileJob}else{Remove-Job $script:StartupProfileJob -Force}
    }
    $env:CAFE_MANAGED_LAUNCH=$priorManaged
}
