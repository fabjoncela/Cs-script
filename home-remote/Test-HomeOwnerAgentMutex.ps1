#Requires -Version 5.1
# Inert process fixture: no tray, pairing, scheduled task, profile, or network.
param([switch]$Child,[string]$FixtureName)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$agent=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$t=$null;$e=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($agent,[ref]$t,[ref]$e)
if($e.Count){throw 'Agent syntax is invalid.'}
foreach($name in @('Get-HomeOwnerAgentMutexName','Enter-HomeOwnerAgentMutex')){
    $fn=$ast.Find({param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -ceq $name},$true)
    if(!$fn){throw 'Missing agent lock helper.'}
    . ([scriptblock]::Create($fn.Extent.Text))
}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try{$sid=$identity.User.Value}finally{$identity.Dispose()}
$actual=Get-HomeOwnerAgentMutexName $sid
if($actual -cne ('Global\CafeHomeRemoteAgentV1-'+$sid)){throw 'Worker lock is not per owner across sessions.'}
if($Child -and $FixtureName -cnotmatch '\AGlobal\\CafeHomeWorkerFixture-[a-f0-9]{32}\z'){throw 'Refusing a nonfixture lock name.'}
if(-not $Child){$FixtureName='Global\CafeHomeWorkerFixture-'+[guid]::NewGuid().ToString('N')}
# Redirect only the OS lock name; child/parent exercise the real ACL, token,
# nonblocking acquisition, and disposal from the agent's function.
function Get-HomeOwnerAgentMutexName([string]$OwnerSid){return $FixtureName}
if($Child){
    $gate=Enter-HomeOwnerAgentMutex $sid
    if(!$gate){exit 24}
    try{$gate.ReleaseMutex()}finally{$gate.Dispose()}
    exit 0
}
function Invoke-FixtureChild([int]$Expected) {
    $ps=Join-Path $PSHOME 'powershell.exe'
    $args='-NoLogo -NoProfile -NonInteractive -File "'+$PSCommandPath+'" -Child -FixtureName "'+$FixtureName+'"'
    $proc=Start-Process -FilePath $ps -ArgumentList $args -WindowStyle Hidden -PassThru
    try{
        if(!$proc.WaitForExit(12000) -or $proc.ExitCode -ne $Expected){throw ('Wrong worker lock result: expected '+$Expected)}
    }finally{$proc.Dispose()}
}
$gate=Enter-HomeOwnerAgentMutex $sid
if(!$gate){throw 'First same-owner worker could not acquire its mutex.'}
try{
    Invoke-FixtureChild 24
    if(Enter-HomeOwnerAgentMutex 'S-1-5-21-1-2-3-1001'){throw 'A different owner was allowed.'}
}finally{
    try{$gate.ReleaseMutex()}finally{$gate.Dispose()}
}
Invoke-FixtureChild 0
'PASS: a real competing same-owner process is blocked and can start after release. No alternate Windows session was created.'
