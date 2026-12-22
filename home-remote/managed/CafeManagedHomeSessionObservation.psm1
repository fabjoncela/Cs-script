#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Test-CafeObservedInteractiveSession($Rows,[int]$CurrentId){
    if($CurrentId -le 0 -or $Rows -isnot [array] -or $Rows.Count -lt 1 -or $Rows.Count -gt 512){return $false}
    $found=$false
    $seen=[Collections.Generic.HashSet[int]]::new()
    foreach($row in $Rows){
        if($null -eq $row -or $row.Id -isnot [int] -or $row.State -isnot [int] -or
           $row.Id -lt 0 -or $row.State -lt 0 -or $row.State -gt 9 -or -not $seen.Add($row.Id)){return $false}
        if($row.Id -eq $CurrentId){
            if($row.State -ne 0){return $false}
            $found=$true
        }elseif($row.Id -ne 0 -and $row.State -notin @(6,7,8,9)){
            # Treat another connected or disconnected desktop as ambiguous.
            # Do not query or reveal the name of its user.
            return $false
        }
    }
    return $found
}

function Get-CafeObservedInteractiveSession {
    [CmdletBinding()]
    param()
    # This is read-only corroboration, not authentication, worker exclusion,
    # or proof that sessions withheld by OS permissions cannot exist.
    try{
        if(-not [Environment]::UserInteractive){return 'Unverified'}
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{$id=$self.SessionId}finally{$self.Dispose()}
        if($id -le 0){return 'Unverified'}
        if(-not ('CafeHomeObservedSessions' -as [type])){
            Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
public static class CafeHomeObservedSessions {
    [StructLayout(LayoutKind.Sequential)]
    private struct SessionInfo { public int Id; public IntPtr Name; public int State; }
    public sealed class Row { public int Id; public int State; }
    [DllImport("wtsapi32.dll", ExactSpelling=true, SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool WTSEnumerateSessionsW(IntPtr server, int reserved, int version, out IntPtr data, out int count);
    [DllImport("wtsapi32.dll", ExactSpelling=true)]
    private static extern void WTSFreeMemory(IntPtr data);
    public static Row[] Read() {
        IntPtr data=IntPtr.Zero;
        int count=0;
        try {
            if (!WTSEnumerateSessionsW(IntPtr.Zero,0,1,out data,out count))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            if (data==IntPtr.Zero || count<1 || count>512)
                throw new InvalidOperationException("Unexpected session inventory.");
            var result=new Row[count];
            int size=Marshal.SizeOf(typeof(SessionInfo));
            for (int i=0;i<count;i++) {
                var item=(SessionInfo)Marshal.PtrToStructure(IntPtr.Add(data,checked(i*size)),typeof(SessionInfo));
                result[i]=new Row { Id=item.Id, State=item.State };
            }
            return result;
        } finally { if (data!=IntPtr.Zero) WTSFreeMemory(data); }
    }
}
"@
        }
        $a=@([CafeHomeObservedSessions]::Read())
        if(-not (Test-CafeObservedInteractiveSession $a $id)){return 'Unverified'}
        $b=@([CafeHomeObservedSessions]::Read())
        if(-not (Test-CafeObservedInteractiveSession $b $id)){return 'Unverified'}
        $one=@($a|ForEach-Object {"$($_.Id):$($_.State)"}|Sort-Object) -join ','
        $two=@($b|ForEach-Object {"$($_.Id):$($_.State)"}|Sort-Object) -join ','
        if($one -cne $two){return 'Unverified'}
        return 'SingleObservedInteractiveSession'
    }catch{return 'Unverified'}
}
Export-ModuleMember -Function Get-CafeObservedInteractiveSession
