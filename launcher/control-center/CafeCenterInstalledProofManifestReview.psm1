#Requires -Version 5.1
# Pure, private structural review seam. No production admission, executable,
# evidence capture, authority or IO. A caller-supplied manifest/digest is not
# an independently attested host. Do not import this module on a live host.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Test-CafeCenterInstalledProofManifestReview([string]$Manifest,[string]$ExpectedManifestSha256){
    # The future trusted, independently attested host binds the expected hash
    # to its exact embedded manifest, never to CLI/local/server self-report.
    # This fixture checks the shape/digest only. It returns no verified identity.
    $refused='InstalledProofManifestRefusedReviewOnly'
    try{
        if($Manifest.Length -gt 8192 -or $ExpectedManifestSha256 -cnotmatch '\A[a-f0-9]{64}\z'){return $refused}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash([Text.UTF8Encoding]::new($false,$true).GetBytes($Manifest))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($actual -cne $ExpectedManifestSha256){return $refused}
        $v='[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}'
        $s='[a-f0-9]{40}'
        $h='[a-f0-9]{64}'
        # Fixed ordered closed ASCII JSON; no duplicate, unknown, escaped or
        # alternate-case fields. No path inputs, executable names, commands,
        # privilege grants, network endpoints, pair data or callback fields.
        $pattern='\A\{"schema":1,"capability":"InstalledProofOnlyV1","operationAuthority":"None","controlsEnabled":false,'+
            '"repository":"fabjoncela/Cs-script","workflow":"\.github/workflows/cafe-managed-github-release\.yml",'+
            '"controllerVersion":"(?<cv>'+$v+')","controllerRef":"refs/tags/cafe-github-home-v(?<cr>'+$v+')","controllerSource":"'+$s+'","controllerExeSha256":"'+$h+'","controllerProofSha256":"'+$h+'",'+
            '"runtimeVersion":"(?<rv>'+$v+')","runtimeRef":"refs/tags/cafe-github-home-v(?<rr>'+$v+')","runtimeSource":"'+$s+'","runtimeManifestSha256":"'+$h+'","runtimeZipSha256":"'+$h+'","runtimeProofSha256":"'+$h+'",'+
            '"agentSha256":"'+$h+'","launcherSha256":"'+$h+'","verifierSha256":"'+$h+'","trustedRootSha256":"'+$h+'","hostClosureSha256":"'+$h+'"\}\z'
        if($Manifest -cnotmatch $pattern){return $refused}
        if($Matches.cv -cne $Matches.cr -or $Matches.rv -cne $Matches.rr){return $refused}
        foreach($n in @($Matches.cv,$Matches.rv)){
            $date=$n.Substring(0,10);$parsed=[datetime]::MinValue
            if(-not [datetime]::TryParseExact($date,'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$parsed)){return $refused}
        }
        return 'InstalledProofManifestShapeAndDigestReviewOnly'
    }catch{return $refused}
}
# No public status, independent proof, activation or operation entry point.
Export-ModuleMember -Function @()
