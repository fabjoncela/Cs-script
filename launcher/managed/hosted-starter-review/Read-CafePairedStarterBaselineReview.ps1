#Requires -Version 5.1
# Reviewed read-only resource loader for the single exact .20 controller.
# No standalone entry or CLI. The future paired offer harness must obtain
# and retain the independently verified Control Center owner/pair binding
# first, and the actual genuine held Boot only after graceful idle yield.
function Get-CafePairedStarterBaselinePins {
    [pscustomobject]@{
        controller='22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb';
        companion='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';
        homeVersion='2026.12.24.20';homeSource='d908da6dbeb9c962c2d1527775086029d020bd01';
        agent='0b29c300fcb7b0da41c27694c6a1e20f9ba98de26401a2cff22d040898fd7acf';
        launcher='4dc1f9fdcd441fec67ab34a82ed2642954d73d3144f738605773bc93f7b6f466';
        version='2026.12.23.3';source='a01fc4b92ea37dda5bf5324fbcc933d8219d64e5';runId=51301180534L;runAttempt=1;artifactId=17648364868L;
        artifactSha256='ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737';
        manifestSha256='bacec86924eb817aa59fa3a6b73b395c86587c55fc8d70e86928bf6362107e20';
        packageSha256='f7aaf435c9d9e39900b5da7ada2dbeac5ef038adb646781c9afe1b491ba0612b';
        proofSha256='0c9f38cb10f9390a211c25b3275116f501063039cf777e3c29e836011ea07d8e'
    }
}
function Read-CafePairedStarterBaselineControllerResources([IO.FileStream]$Held){
    # Match the independently approved old Control Center's native resource
    # loader contract; do not execute the native controller image. Keep the
    # exact caller-provided verified image lease open throughout review.
    Set-StrictMode -Version Latest;$ErrorActionPreference='Stop'
    $pins=Get-CafePairedStarterBaselinePins
    if(-not $Held -or -not $Held.CanRead -or $Held.CanWrite -or $Held.Length -lt 1 -or $Held.Length -gt 8MB){throw 'Exact held .20 controller required.'}
    $sha=[Security.Cryptography.SHA256]::Create();$prior=$Held.Position
    try{
        $Held.Position=0
        if([BitConverter]::ToString($sha.ComputeHash($Held)).Replace('-','').ToLowerInvariant() -cne $pins.controller){throw 'Exact .20 controller digest mismatch.'}
        $Held.Position=0;$image=[byte[]]::new([int]$Held.Length)
        for($i=0;$i -lt $image.Length;$i+=$n){$n=$Held.Read($image,$i,$image.Length-$i);if($n -lt 1){throw 'Incomplete held controller.'}}
        $assembly=[Reflection.Assembly]::ReflectionOnlyLoad($image)
        $names=@($assembly.GetManifestResourceNames())
        if($names.Count -ne 41 -or 'CafeHomeController.CafeManagedGitHubHomeSignIn.psm1' -cnotin $names -or
           'CafeHomeController.Invoke-CafeManagedHomeController.ps1' -cnotin $names -or 'CafeHomeController.Maintenance.v2' -cnotin $names){throw 'Exact reviewed resource inventory required.'}
        $files=@{};$total=0L
        foreach($name in $names){
            if($name -cin @('CafeHomeController.Invoke-CafeManagedHomeController.ps1','CafeHomeController.Maintenance.v2')){continue}
            if($name -cnotmatch '\ACafeHomeController\.(Cafe[A-Za-z0-9]+\.psm1)\z'){throw 'Unexpected reviewed controller resource.'}
            $leaf=$Matches[1]
            if($files.ContainsKey($leaf)){throw 'Duplicate controller module resource.'}
            $stream=$assembly.GetManifestResourceStream($name)
            try{
                if(-not $stream -or $stream.Length -lt 1 -or $stream.Length -gt 2MB -or (($total+=$stream.Length) -gt 8MB)){throw 'Controller resource size mismatch.'}
                $bytes=[byte[]]::new([int]$stream.Length)
                for($at=0;$at -lt $bytes.Length;$at+=$n){$n=$stream.Read($bytes,$at,$bytes.Length-$at);if($n -lt 1){throw 'Incomplete controller module resource.'}}
                $files[$leaf]=[pscustomobject]@{Bytes=$bytes;Sha256=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
            }finally{if($stream){$stream.Dispose()}}
        }
        if($files.Count -ne 39){throw 'Unexpected reviewed module count.'}
        # This read-only result is not a Boot or an enrollment authorization.
        return $files
    }finally{$Held.Position=$prior;$sha.Dispose()}
}
function Test-CafePairedStarterBaselineBoot($Boot,$Trust,[string]$Local){
    # Only called after the genuine embedded controller's InspectOnly route
    # opener returned the held Boot under the existing handoff lock.
    try{
        $pins=Get-CafePairedStarterBaselinePins
        if(-not $Boot -or -not $Trust -or $Trust.Controller -cne $pins.controller -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or
           $Boot.Record.owner -cne $Trust.Owner -or $Boot.Record.controller -cne $pins.controller -or
           $Boot.HandoffLock -isnot [IO.FileStream] -or -not $Boot.HandoffLock.CanWrite -or
           $Boot.HandoffLock.Name -ine (Join-Path $Local 'CafeLauncher\Managed\github-home-handoff.lock') -or
           $Boot.StillOwnsRoute -isnot [scriptblock] -or -not (& $Boot.StillOwnsRoute) -or
           ($Boot.PSObject.Properties['ControllerReview'] -and $Boot.ControllerReview) -or ($Boot.PSObject.Properties['UpdateTrial'] -and $Boot.UpdateTrial) -or
           $Boot.Slot.Status -cne 'RetainedProofVerifiedHeld' -or $Boot.Slot.Family -cne 'Home' -or $Boot.Slot.Version -cne $pins.homeVersion -or $Boot.Slot.SourceSha -cne $pins.homeSource){return $false}
        $slot=Join-Path $Local ('CafeLauncher\GitHubRuntimeIntake\Home\cafe-home-runtime-'+$pins.homeVersion)
        foreach($item in @(@{Name='HomeRemote.ps1';Path=$Boot.Slot.AgentPath;Pin=$pins.agent},@{Name='cafe.bat';Path=$Boot.Slot.LauncherPath;Pin=$pins.launcher})){
            if($item.Path -ine (Join-Path $slot $item.Name)){return $false}
            $held=@($Boot.Slot.Handles|Where-Object {$_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $item.Path})
            if($held.Count -ne 1 -or $held[0].Length -lt 1 -or $held[0].Length -gt 16MB){return $false}
            $h=$held[0];$sha=[Security.Cryptography.SHA256]::Create();$pos=$h.Position
            try{$h.Position=0;if([BitConverter]::ToString($sha.ComputeHash($h)).Replace('-','').ToLowerInvariant() -cne $item.Pin){return $false}}
            finally{$h.Position=$pos;$sha.Dispose()}
        }
        return ((& $Boot.StillOwnsRoute) -eq $true)
    }catch{return $false}
}
