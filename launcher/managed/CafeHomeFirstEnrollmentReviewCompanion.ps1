# This payload is embedded only in an independently delivered review companion.
# The builder supplies exact reviewed bytes and approved pins as data. It does
# not include the first-switch operator or any activation entry point.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Invoke-CafeHomeEnrollmentReviewCompanion($Plan,$Pins,$SourceLeaves,[string]$InputDirectory){
    function Hash([byte[]]$Bytes){$sha=[Security.Cryptography.SHA256]::Create();try{[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}}
    $required=@(
      'launcher/managed/CafeManagedGitHubHomeFirstEnrollmentBuild.psm1',
      'launcher/managed/CafeManagedInstallerAttestation.psm1',
      'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1',
      'launcher/managed/CafeManagedGitHubReleaseLocator.psm1',
      'launcher/managed/CafeManagedGitHubHomeControllerInstall.psm1',
      'home-remote/managed/CafeManagedCore.psm1',
      'home-remote/managed/CafeManagedGitHubStarterLegacyFence.psm1'
    )
    if($SourceLeaves.Count -ne $required.Count){throw 'Unexpected trusted reviewer source inventory.'}
    $source=@{}
    foreach($leaf in $SourceLeaves){
        if($leaf.name -cnotin $required -or $source.ContainsKey($leaf.name) -or $leaf.sha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Unreviewed trusted source leaf.'}
        $bytes=[Convert]::FromBase64String([string]$leaf.base64)
        if($bytes.Length -lt 1 -or $bytes.Length -gt 2MB -or (Hash $bytes) -cne $leaf.sha256){throw 'Trusted review source bytes differ.'}
        $source[$leaf.name]=$bytes
    }
    $dir=[IO.Path]::GetFullPath($InputDirectory)
    if($dir -cnotmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$' -or ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($dir))).DriveType -ne [IO.DriveType]::Fixed){throw 'Expected fixed local review folder.'}
    $base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    for($p=$base;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $attrs=[IO.File]::GetAttributes($p)
        if($attrs -band [IO.FileAttributes]::ReparsePoint -or -not ($attrs -band [IO.FileAttributes]::Directory)){throw 'Unsafe review scratch parent.'}
    }
    $work=Join-Path $base ('CafeHomeFirstReview-'+[Guid]::NewGuid().ToString('N'))
    if([IO.Directory]::Exists($work)){throw 'Unexpected scratch collision.'}
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl=[Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($sid);$acl.SetAccessRuleProtection($true,$false)
    $rule=[Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl',('ContainerInherit, ObjectInherit'),'None','Allow')
    $acl.AddAccessRule($rule)
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    $written=[ordered]@{}
    $dirs=[Collections.Generic.List[string]]::new()
    try{
        $null=New-Item -ItemType Directory -Path $work -ErrorAction Stop
        $dirs.Add($work)
        Set-Acl -LiteralPath $work -AclObject $acl -ErrorAction Stop
        foreach($name in $required){
            $target=Join-Path $work ($name.Replace([char]47,[char]92))
            $parent=[IO.Path]::GetDirectoryName($target)
            $missing=[Collections.Generic.List[string]]::new()
            for($p=$parent; -not [IO.Directory]::Exists($p);$p=[IO.Path]::GetDirectoryName($p)){
                if(-not $p.StartsWith(($work+'\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Review source escaped private scratch.'};$missing.Add($p)
            }
            for($i=$missing.Count-1;$i -ge 0;$i--){$null=New-Item -ItemType Directory -Path $missing[$i] -ErrorAction Stop;$dirs.Add($missing[$i])}
            for($p=$parent;$p;$p=[IO.Path]::GetDirectoryName($p)){if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected review source.'}}
            $bytes=$source[$name]
            $f=[IO.FileStream]::new($target,'CreateNew','Write','None')
            $written[$target]=Hash $bytes
            try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
            $held=[IO.FileStream]::new($target,'Open','Read','Read');$handles.Add($held)
            $copy=[byte[]]::new([int]$held.Length);$offset=0
            if($copy.Length -ne $bytes.Length){throw 'Unexpected materialized source size.'}
            while($offset -lt $copy.Length){$n=$held.Read($copy,$offset,$copy.Length-$offset);if($n -le 0){throw 'Truncated review source.'};$offset+=$n}
            if($held.ReadByte() -ne -1 -or (Hash $copy) -cne (Hash $bytes)){throw 'Materialized trusted source mismatch.'}
            $held.Position=0
        }
        # Trust is supplied by the independently authenticated companion, not
        # the downloaded archive. Inputs remain separate, and no code from
        # that archive is extracted, imported or executed.
        $module=Join-Path $work 'launcher\managed\CafeManagedGitHubHomeFirstEnrollmentBuild.psm1'
        $reviewModule=Import-Module $module -PassThru -DisableNameChecking
        $params=@{ArchivePath=(Join-Path $dir 'setup\cafe-home-first-enrollment-build.zip')
          ProofPath=(Join-Path $dir 'setup\home-first-enrollment-build-proof.jsonl')
          ApprovedPlan=$Plan;ApprovedWorkflowSha=$Pins.workflowSha
          VerifierPath=(Join-Path $dir 'trust\gh.exe');TrustedRootPath=(Join-Path $dir 'trust\trusted-root.jsonl')
          IndependentVerifierSha256=$Pins.verifierSha256;IndependentRootSha256=$Pins.rootSha256
          ApprovedArchiveSha256=$Pins.archiveSha256;ApprovedProofSha256=$Pins.proofSha256
          RuntimeDirectory=(Join-Path $dir 'runtime')
          ControllerPath=(Join-Path $dir 'controller\CafeManagedUpdateHost.exe')
          ControllerProofPath=(Join-Path $dir 'controller\controller-proof.jsonl')}
        $result=& $reviewModule {param($p) Test-CafeHomeFirstEnrollmentBuildProof @p} $params
        if($result.Status -cne 'HomeFirstEnrollmentDeliveryProofVerifiedNotAuthorized' -or $result.ActivationAuthorized -ne $false -or -not $result.RuntimeControllerProofIndependentlyVerified){throw 'Unconfirmed Home delivery review.'}
        return $result
    }finally{
        foreach($h in $handles){$h.Dispose()}
        # Delete only the exact files we created under the unique private root;
        # never remove unknown contents or recursively follow redirected paths.
        function Test-PrivateReviewPath([string]$Path){
            if($Path -cne $work -and -not $Path.StartsWith(($work+'\'),[StringComparison]::OrdinalIgnoreCase)){return $false}
            for($cursor=$Path;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
                if([IO.File]::GetAttributes($cursor) -band [IO.FileAttributes]::ReparsePoint){return $false}
            }
            return $true
        }
        foreach($path in @($written.Keys)){
            try{if((Test-PrivateReviewPath $path) -and (Hash ([IO.File]::ReadAllBytes($path))) -ceq $written[$path]){[IO.File]::Delete($path)}}catch{}
        }
        for($i=$dirs.Count-1;$i -ge 0;$i--){try{if(Test-PrivateReviewPath $dirs[$i]){[IO.Directory]::Delete($dirs[$i],$false)}}catch{}}
    }
}
