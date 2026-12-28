# Review-only observer of pure existing local graphics and CFG sensitivity parsers.
# Never runs launcher startup, reads user files, calls a sync API or applies settings.
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$lines=[IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
if($marker -lt 0){throw 'Missing launcher marker.'}
$code=[string]::Join([Environment]::NewLine,[string[]]$lines[($marker+1)..($lines.Length-1)])
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($code,[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw 'Launcher syntax invalid.'}
$packed=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Expand-CafeFeatureSource'},$true))
if($packed.Count -gt 1){throw 'Duplicate packed feature decoder.'}
if($packed.Count -eq 1){. ([scriptblock]::Create($packed[0].Extent.Text))}
foreach($name in @('ConvertTo-CafeGraphicsPreset','ConvertTo-CafeCS2Sensitivity','Get-CafeCS2CfgSensitivity')){
    $nodes=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    if($nodes.Count -ne 1){throw ('Missing or duplicate pure observer function: '+$name)}
    . ([scriptblock]::Create($nodes[0].Extent.Text))
}
$fixture=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'fixtures\shared-schema-v1.json')) | ConvertFrom-Json
$results=[Collections.Generic.List[object]]::new()
foreach($c in $fixture.cases){
    if($c.kind -ceq 'profile'){continue} # Existing importer is not a strict pure save validator.
    $result=$null
    if($c.kind -ceq 'graphics'){
        $script:GamingProfiles=[ordered]@{}
        foreach($name in @('FabMode','ArliMode','BrileMode','ArmlMode','OliMode','Provmode')){$script:GamingProfiles[$name]=[pscustomobject]@{ScalingMode=[int]$c.profileScaling}}
        try{$value=ConvertTo-CafeGraphicsPreset -ProfileName $c.profile -Preset $c.input;$result=[ordered]@{status='accept';value=$value}}
        catch{$result=[ordered]@{status='reject'}}
    }elseif($c.kind -ceq 'cfg'){
        try{$value=Get-CafeCS2CfgSensitivity -Content ([string]$c.input);$result=[ordered]@{status='accept';value=[string]$value}}
        catch{$result=[ordered]@{status='reject'}}
    }else{throw ('Unexpected fixture kind: '+$c.kind)}
    $results.Add([ordered]@{id=$c.id;observed=$result})
}
ConvertTo-Json -InputObject @($results.ToArray()) -Depth 20 -Compress
