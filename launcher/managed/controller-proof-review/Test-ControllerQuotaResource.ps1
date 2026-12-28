#Requires -Version 5.1
# Inert reflection-only exact controller resource; never execute the EXE or
# import its module. Only the independently pinned pure function is exercised.
param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][ValidateSet('266','274')][string]$Which)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:CAFE_CONTROLLER_DUAL_PROOF_REVIEW -cne 'READONLY-NATIVE-266-274'){throw 'Hosted inert review only.'}
$spec=if($Which -ceq '266'){@{Size=1005568;Hash='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894';Function='9a64d5d04fc8e75f2de4b2cfa58d81e0ddd0c453fe845555a79a3b5b62729f84'}}else{@{Size=1016832;Hash='af1a590c1f7094b3dcc4a88a63548578d91d9f687174d7150c3129a81f745c11';Function='5252bab242860cf1e439ff67b3627eeeb18ce5a2029225091888cdd20e63917b'}}
function Hash([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
$utf8=[Text.UTF8Encoding]::new($false,$true)
$h=[IO.FileStream]::new($Path,'Open','Read','Read')
try{
    if($h.Length -ne $spec.Size){throw 'Unexpected exact controller size.'}
    $bytes=[byte[]]::new($spec.Size)
    for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$h.Read($bytes,$i,$bytes.Length-$i);if($n -lt 1){throw 'Controller truncated.'}}
    if((Hash $bytes) -cne $spec.Hash){throw 'Unexpected exact controller digest.'}
    $assembly=[Reflection.Assembly]::ReflectionOnlyLoad($bytes)
    $names=[string[]]$assembly.GetManifestResourceNames()
    [Array]::Sort($names,[StringComparer]::Ordinal)
    if($names.Count -ne 41 -or (Hash ($utf8.GetBytes(($names -join [char]10)+[char]10))) -cne '782ff8488096a288de4ccdaf4135ab2a235254200120ef72e842793e6e8cfd25' -or
       $names -cnotcontains 'CafeHomeController.Maintenance.v2'){throw 'Exact Legacy41 inventory differs.'}
    $marker=$assembly.GetManifestResourceStream('CafeHomeController.Maintenance.v2')
    if(-not $marker){throw 'Maintenance marker absent.'}
    try{
        $expected=$utf8.GetBytes('CafeHomeControllerMaintenanceV2')
        if($marker.Length -ne $expected.Length){throw 'Maintenance marker size differs.'}
        $actual=[byte[]]::new($expected.Length)
        for($i=0;$i -lt $actual.Length;$i+=$n){$n=$marker.Read($actual,$i,$actual.Length-$i);if($n -lt 1){throw 'Marker truncated.'}}
        if((Hash $actual) -cne (Hash $expected)){throw 'Maintenance marker differs.'}
    }finally{$marker.Dispose()}
    $tree=$assembly.GetType('CafeLauncher.HomeController.HomeStatusProcessTree',$true)
    $flags=[Reflection.BindingFlags]'Static,Public,NonPublic'
    foreach($name in 'TryEnter','CreateJobObject','SetInformationJobObject','AssignProcessToJobObject','GetCurrentProcess'){if(-not $tree.GetMethod($name,$flags)){throw 'Native containment metadata missing.'}}
    if([int]$tree.GetField('KillOnClose',$flags).GetRawConstantValue() -ne 0x2000){throw 'Native containment limit differs.'}
    $resource=$assembly.GetManifestResourceStream('CafeHomeController.CafeManagedGitHubHomeSignIn.psm1')
    if(-not $resource -or $resource.Length -lt 1 -or $resource.Length -gt 2MB){throw 'Invalid fixed SignIn resource.'}
    try{
        $reader=[IO.StreamReader]::new($resource,$utf8,$true,4096,$true)
        try{$moduleText=$reader.ReadToEnd()}finally{$reader.Dispose()}
    }finally{$resource.Dispose()}
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($moduleText,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Exact embedded source failed native parse.'}
    $defs=@($ast.FindAll({param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -ceq 'Get-CafeGitHubHomeUpdateCheckDisposition'},$true))
    if($defs.Count -ne 1){throw 'Exact fixed function inventory differs.'}
    $functionText=$defs[0].Extent.Text.Replace("`r`n","`n")
    if((Hash ($utf8.GetBytes($functionText))) -cne $spec.Function){throw 'Exact independently reviewed pure function digest differs.'}
    . ([scriptblock]::Create($functionText))
    # Unnamed, in-process AutoResetEvent; no owner/agent named signal or I/O.
    $signal=[Threading.AutoResetEvent]::new($false)
    try{
        $monitor=@{Pending=$null;Offered='';QuotaUntil=[long]100;Next=[long]200}
        $null=$signal.Set()
        if((Get-CafeGitHubHomeUpdateCheckDisposition $monitor 99 $signal) -cne 'Wait'){throw 'Backoff gate differed.'}
        $expected=if($Which -ceq '266'){'Wait'}else{'Manual'}
        if((Get-CafeGitHubHomeUpdateCheckDisposition $monitor 100 $signal) -cne $expected -or
           (Get-CafeGitHubHomeUpdateCheckDisposition $monitor 101 $signal) -cne 'Wait'){throw 'Exact compiled resource quota disposition differed.'}
        $monitor.Next=[long]100;$null=$signal.Set()
        if((Get-CafeGitHubHomeUpdateCheckDisposition $monitor 99 $signal) -cne 'Wait' -or
           (Get-CafeGitHubHomeUpdateCheckDisposition $monitor 100 $signal) -cne 'Scheduled'){throw 'Scheduled check gate differed.'}
        $monitor.Next=[long]200
        if((Get-CafeGitHubHomeUpdateCheckDisposition $monitor 101 $signal) -cne 'Wait'){throw 'Manual event replayed after scheduled check.'}
        $monitor.Pending=$true;$null=$signal.Set()
        if((Get-CafeGitHubHomeUpdateCheckDisposition $monitor 101 $signal) -cne 'Wait'){throw 'Pending worker interrupted.'}
        $monitor.Pending=$null
        if((Get-CafeGitHubHomeUpdateCheckDisposition $monitor 102 $signal) -cne 'Manual' -or
           (Get-CafeGitHubHomeUpdateCheckDisposition $monitor 103 $signal) -cne 'Wait'){throw 'Pending event was not coalesced.'}
    }finally{$signal.Dispose()}
    "PASS: exact retained controller $Which Legacy41 marker, containment metadata, pure quota fixture; no execution or authority."
}finally{$h.Dispose()}
