#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

# Join only the three closed historical acquisition workers. The receipt
# says inputs are ready for the pre-existing independent proof checks, never
# that a candidate or an installation has been authorized.
function Wait-CafeCenterHostedArchiveJoin {
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Management.Automation.Job]$Job)
    $expected=@('home17','home19','independent20')
    $null=Wait-Job -Job $Job
    if($Job.State -ne 'Completed' -or $Job.ChildJobs.Count -ne $expected.Count -or
       @($Job.ChildJobs|Where-Object State -ne 'Completed').Count){throw 'Exact hosted archive acquisition worker failed.'}
    $results=@(Receive-Job -Job $Job -ErrorAction Stop)
    if($results.Count -ne $expected.Count){throw 'Exact hosted archive acquisition receipt inventory differs.'}
    foreach($receipt in $results){
        if($receipt -isnot [string] -or $receipt -cnotin $expected){throw 'Unexpected exact hosted archive receipt.'}
    }
    foreach($name in $expected){
        if(@($results|Where-Object {$_ -ceq $name}).Count -ne 1){throw 'Exact hosted archive acquisition receipt differs.'}
    }
}
Export-ModuleMember -Function Wait-CafeCenterHostedArchiveJoin
