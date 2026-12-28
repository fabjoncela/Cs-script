#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

$script:Migration=Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -PassThru
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-CafeCleanEnrollmentRecordBody($Authority,[string]$Phase){
    if($Phase -cnotin @('Prepared','Committed') -or $Authority.OwnerSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       $Authority.Nonce -cnotmatch '\A[a-f0-9]{32}\z'){throw 'Invalid Home enrollment authority.'}
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{if(-not $actor.IsAuthenticated -or $actor.IsSystem -or $actor.User.Value -cne $Authority.OwnerSid){throw 'Wrong Home enrollment owner.'}}
    finally{$actor.Dispose()}
    foreach($field in @('PublisherSha256','ControllerSha256','ControllerManifestSha256','TaskPairSha256')){
        if($Authority[$field] -isnot [string] -or $Authority[$field] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid Home enrollment digest.'}
    }
    if($Authority.ControllerVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){throw 'Invalid controller version.'}
    return [ordered]@{
        schema=1;scope='CafeHomeCleanEnrollment';phase=$Phase;ownerSid=$Authority.OwnerSid;nonce=$Authority.Nonce
        publisherSha256=$Authority.PublisherSha256;controllerSha256=$Authority.ControllerSha256
        controllerManifestSha256=$Authority.ControllerManifestSha256;controllerVersion=$Authority.ControllerVersion
        taskPairSha256=$Authority.TaskPairSha256
    }
}

function Read-CafeCleanEnrollmentRecord([string]$Root,[string]$Phase){
    if($Phase -cnotin @('Prepared','Committed')){throw 'Invalid Home enrollment phase.'}
    $fixed=& $script:Migration {param($r) Get-MigrationPath $r -Directory} $Root
    $name=if($Phase -ceq 'Prepared'){'home-clean-prepared.bin'}else{'home-clean-enrolled.bin'}
    $bytes=& $script:Migration {param($p) Read-MigrationFile $p 4096} (Join-Path $fixed $name)
    $entropy=$script:Utf8.GetBytes('Cafe.Home.CleanEnrollment.1|'+$fixed.ToUpperInvariant()+'|'+$Phase)
    Add-Type -AssemblyName System.Security
    $plain=[Security.Cryptography.ProtectedData]::Unprotect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $value=$script:Utf8.GetString($plain)|ConvertFrom-Json
    $authority=@{}
    foreach($key in @('OwnerSid','Nonce','PublisherSha256','ControllerSha256','ControllerManifestSha256','ControllerVersion','TaskPairSha256')){
        if($value.$key -isnot [string]){throw 'Invalid clean enrollment record.'}
        $authority[$key]=$value.$key
    }
    $canonical=$script:Utf8.GetBytes((ConvertTo-Json -InputObject (Get-CafeCleanEnrollmentRecordBody $authority $Phase) -Compress))
    if([Convert]::ToBase64String($canonical) -cne [Convert]::ToBase64String($plain)){throw 'Unexpected clean enrollment record contents.'}
    return $authority
}

function Write-CafeCleanEnrollmentRecord([string]$Root,$Authority,[string]$Phase){
    # Call only inside the verified installer transaction, while the native
    # activity lock excludes another install. Each state is create-only.
    $fixed=& $script:Migration {param($r) Get-MigrationPath $r -Directory} $Root
    $body=Get-CafeCleanEnrollmentRecordBody $Authority $Phase
    if($Phase -ceq 'Committed'){
        $prior=Read-CafeCleanEnrollmentRecord $fixed 'Prepared'
        $first=ConvertTo-Json -InputObject (Get-CafeCleanEnrollmentRecordBody $prior 'Prepared') -Compress
        $expected=ConvertTo-Json -InputObject (Get-CafeCleanEnrollmentRecordBody $Authority 'Prepared') -Compress
        if($first -cne $expected){throw 'Clean enrollment approval changed after preparation.'}
    }
    $name=if($Phase -ceq 'Prepared'){'home-clean-prepared.bin'}else{'home-clean-enrolled.bin'}
    $entropy=$script:Utf8.GetBytes('Cafe.Home.CleanEnrollment.1|'+$fixed.ToUpperInvariant()+'|'+$Phase)
    $bytes=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $body -Compress))
    Add-Type -AssemblyName System.Security
    $cipher=[Security.Cryptography.ProtectedData]::Protect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    & $script:Migration {param($p,[byte[]]$data) Write-MigrationNewFile $p $data} (Join-Path $fixed $name) $cipher
}

# Private coordinator. The fixed controller, never a release or caller,
# supplies the durable and native adapters.
function Invoke-CafeCleanEnrollmentAtRoot($Requests,[hashtable]$Authority,[hashtable]$Tasks){
    $state='EnrollmentBlocked'
    try{
        if($Requests -isnot [array] -or $Requests.Count -ne 2 -or $Authority.Count -ne 4 -or $Tasks.Count -ne 2){return $state}
        foreach($key in @('CheckFresh','CaptureConsent','WritePrepared','Commit')){
            if($Authority[$key] -isnot [scriptblock]){return $state}
        }
        foreach($key in @('Read','Create')){if($Tasks[$key] -isnot [scriptblock]){return $state}}
        $first=$Requests[0]; $second=$Requests[1]
        if($first.Name -cne 'CafeLauncherHomeManagedSignIn' -or $first.Arguments -cne '--home-sign-in' -or $first.RepeatMinutes -ne 0 -or
           $second.Name -cne 'CafeLauncherHomeManagedUpdate' -or $second.Arguments -cne '--scheduled' -or $second.RepeatMinutes -ne 60 -or
           $first.UserSid -cne $second.UserSid -or $first.Executable -ine $second.Executable -or
           $first.RunLevel -cne 'LeastPrivilege' -or $second.RunLevel -cne 'LeastPrivilege' -or
           $first.LogonType -cne 'InteractiveToken' -or $second.LogonType -cne 'InteractiveToken'){return $state}
        foreach($item in $Requests){if((& $Tasks.Read $item) -cne 'Absent'){return 'ExistingTaskNeedsReview'}}
        $fresh=& $Authority.CheckFresh
        if($fresh -isnot [bool] -or -not $fresh){return 'CheckInRequired'}
        $consent=& $Authority.CaptureConsent
        if($consent -isnot [bool] -or -not $consent){return 'NotApproved'}
        $fresh=& $Authority.CheckFresh
        if($fresh -isnot [bool] -or -not $fresh){return 'CheckInRequired'}
        # Both task operations must remain inert without the final protected
        # marker, so ambiguous partial writes can never enable the agent.
        $state='EnrollmentRecoveryRequired'
        $prepared=& $Authority.WritePrepared $Requests
        if($prepared -isnot [bool] -or -not $prepared){return $state}
        foreach($item in $Requests){
            $fresh=& $Authority.CheckFresh
            if($fresh -isnot [bool] -or -not $fresh -or (& $Tasks.Read $item) -cne 'Absent'){return $state}
            if((& $Tasks.Create $item) -cne 'Created' -or (& $Tasks.Read $item) -cne 'Exact'){return $state}
        }
        foreach($item in $Requests){if((& $Tasks.Read $item) -cne 'Exact'){return $state}}
        $fresh=& $Authority.CheckFresh
        if($fresh -isnot [bool] -or -not $fresh){return $state}
        $done=& $Authority.Commit $Requests
        if($done -isnot [bool] -or -not $done){return $state}
        return 'Enrolled'
    }catch{return $state}
}

function Publish-CafeCleanDesktopAfterEnrollment([hashtable]$Route,[scriptblock]$CanPublish){
    try{
        if(-not $CanPublish -or $Route.ReadRoute -isnot [scriptblock] -or
           $Route.PlanRoute -isnot [scriptblock] -or $Route.CompareAndSetRoute -isnot [scriptblock]){return 'ShortcutNeedsReview'}
        $allowed=& $CanPublish
        if($allowed -isnot [bool] -or -not $allowed){return 'ShortcutNeedsReview'}
        if($null -ne (& $Route.ReadRoute 'Desktop')){return 'ExistingShortcutUnchanged'}
        $link=& $Route.PlanRoute 'Desktop' $null
        $allowed=& $CanPublish
        if($link -isnot [string] -or -not $link -or $allowed -isnot [bool] -or -not $allowed){return 'ShortcutNeedsReview'}
        if($null -ne (& $Route.ReadRoute 'Desktop')){return 'ExistingShortcutUnchanged'}
        $written=& $Route.CompareAndSetRoute 'Desktop' $null $link
        if($written -isnot [bool] -or -not $written -or (& $Route.ReadRoute 'Desktop') -cne $link){return 'ShortcutNeedsReview'}
        return 'ShortcutCreated'
    }catch{return 'ShortcutNeedsReview'}
}