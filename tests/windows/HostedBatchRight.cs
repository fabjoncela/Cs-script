using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

// Used only by the guarded disposable-VM fixture; no production references.
public static class HostedBatchRight
{
    [StructLayout(LayoutKind.Sequential)]
    private struct LsaObjectAttributes
    {
        internal uint Length;
        internal IntPtr RootDirectory, ObjectName;
        internal uint Attributes;
        internal IntPtr SecurityDescriptor, SecurityQualityOfService;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct LsaString { internal ushort Length, MaximumLength; internal IntPtr Buffer; }
    [DllImport("advapi32")] private static extern uint LsaOpenPolicy(IntPtr system, ref LsaObjectAttributes attrs, uint access, out IntPtr handle);
    [DllImport("advapi32")] private static extern uint LsaAddAccountRights(IntPtr handle, byte[] sid, [In] LsaString[] rights, int count);
    [DllImport("advapi32")] private static extern uint LsaRemoveAccountRights(IntPtr handle, byte[] sid, [MarshalAs(UnmanagedType.U1)] bool all, [In] LsaString[] rights, int count);
    [DllImport("advapi32")] private static extern int LsaNtStatusToWinError(uint status);
    [DllImport("advapi32")] private static extern uint LsaClose(IntPtr handle);
    public static void Change(byte[] fixtureSid, bool add)
    {
        if (Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT") != "github-hosted" ||
            Environment.GetEnvironmentVariable("CAFE_RUN_SCHEDULER_FIXTURE") != "1" ||
            Environment.GetEnvironmentVariable("GITHUB_REF") != "refs/heads/dot/home-scheduler-identity-fixture")
            throw new InvalidOperationException("Not the disposable hosted fixture.");
        var attrs = new LsaObjectAttributes { Length = (uint)Marshal.SizeOf(typeof(LsaObjectAttributes)) };
        IntPtr policy;
        uint status = LsaOpenPolicy(IntPtr.Zero, ref attrs, add ? 0x810u : 0x800u, out policy);
        if (status != 0) throw new Win32Exception(LsaNtStatusToWinError(status));
        const string right = "SeBatchLogonRight";
        IntPtr value = Marshal.StringToHGlobalUni(right);
        try
        {
            var rights = new [] { new LsaString { Length = (ushort)(right.Length * 2), MaximumLength = (ushort)((right.Length + 1) * 2), Buffer = value } };
            status = add ? LsaAddAccountRights(policy, fixtureSid, rights, 1) :
                LsaRemoveAccountRights(policy, fixtureSid, false, rights, 1);
            if (status != 0) throw new Win32Exception(LsaNtStatusToWinError(status));
        }
        finally { Marshal.FreeHGlobal(value); LsaClose(policy); }
    }
}