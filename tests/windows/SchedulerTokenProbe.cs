using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Threading;

internal static class SchedulerTokenProbe
{
    [StructLayout(LayoutKind.Sequential)]
    private struct Luid { internal uint Low; internal int High; }
    [StructLayout(LayoutKind.Sequential)]
    private struct UnicodeString { internal ushort Length, MaximumLength; internal IntPtr Buffer; }
    [StructLayout(LayoutKind.Sequential)]
    private struct SessionData
    {
        internal uint Size;
        internal Luid LogonId;
        internal UnicodeString UserName, LogonDomain, AuthenticationPackage;
        internal uint LogonType, Session;
        internal IntPtr Sid;
        internal long LogonTime;
    }
    [DllImport("advapi32", SetLastError = true)]
    private static extern bool GetTokenInformation(IntPtr token, int kind, [Out] byte[] buffer, int length, out int required);
    [DllImport("secur32")]
    private static extern uint LsaGetLogonSessionData(ref Luid id, out IntPtr data);
    [DllImport("secur32")]
    private static extern uint LsaFreeReturnBuffer(IntPtr buffer);

    // No credentials, owner paths, or desktop actions are accessible through this probe.
    private static int Main(string[] args)
    {
        if (args.Length == 1 && args[0] == "--self-test")
        {
            Console.WriteLine(Observe());
            return 0;
        }
        if (args.Length != 1) return 64;
        string role = args[0];
        if (role != "scheduled" && role != "direct") return 64;
        string root = Path.GetDirectoryName(typeof(SchedulerTokenProbe).Assembly.Location);
        if (!Path.GetFileName(root).StartsWith("CafeSchedulerFixture-", StringComparison.Ordinal)) return 64;
        string data = Path.Combine(root, "data");
        try { File.WriteAllText(Path.Combine(data, role + ".tmp"), Observe()); }
        catch (Exception error)
        {
            // Diagnostics only, no stack, paths or OS error text from the fixture account.
            string message = error is InvalidOperationException ? error.Message : error.GetType().Name;
            File.WriteAllText(Path.Combine(data, role + ".error"), message);
            return 66;
        }
        File.Move(Path.Combine(data, role + ".tmp"), Path.Combine(data, role + ".json"));
        string stop = Path.Combine(data, role + ".stop");
        for (int i = 0; i < 600 && !File.Exists(stop); i++) Thread.Sleep(100);
        return 0;
    }

    private static string Observe()
    {
        using (WindowsIdentity identity = WindowsIdentity.GetCurrent())
        using (Process process = Process.GetCurrentProcess())
        {
            // TOKEN_STATISTICS starts with TokenId then AuthenticationId (two native LUIDs).
            var stat = new byte[128];
            int required;
            if (!GetTokenInformation(identity.Token, 10, stat, stat.Length, out required) || required < 16)
                throw new Win32Exception(Marshal.GetLastWin32Error());
            var authentication = new Luid { Low = BitConverter.ToUInt32(stat, 8), High = BitConverter.ToInt32(stat, 12) };
            IntPtr ptr;
            uint status = LsaGetLogonSessionData(ref authentication, out ptr);
            if (status != 0 || ptr == IntPtr.Zero) throw new InvalidOperationException("Cannot read own LSA session: " + status);
            try
            {
                var session = (SessionData)Marshal.PtrToStructure(ptr, typeof(SessionData));
                if (session.Size < Marshal.SizeOf(typeof(SessionData)) || session.LogonId.Low != authentication.Low ||
                    session.LogonId.High != authentication.High ||
                    session.Sid == IntPtr.Zero || identity.User != new SecurityIdentifier(session.Sid) || session.LogonTime <= 0)
                    throw new InvalidOperationException("Invalid native LSA record: " +
                        String.Format("size={0}, luid={1}, sid={2}, start={3}", session.Size >= Marshal.SizeOf(typeof(SessionData)),
                            session.LogonId.Low == authentication.Low && session.LogonId.High == authentication.High,
                            session.Sid != IntPtr.Zero && identity.User == new SecurityIdentifier(session.Sid), session.LogonTime > 0));
                var tokenSession = new byte[4];
                if (!GetTokenInformation(identity.Token, 12, tokenSession, tokenSession.Length, out required) ||
                    required != tokenSession.Length || BitConverter.ToInt32(tokenSession, 0) != process.SessionId)
                    throw new InvalidOperationException("Current token desktop session and current process disagree.");
                return String.Format(System.Globalization.CultureInfo.InvariantCulture,
                    "{{\"pid\":{0},\"session\":{1},\"sid\":\"{2}\",\"luid\":\"{3:x8}{4:x8}\",\"type\":{5},\"startedFileTime\":{6},\"lsaSession\":{7}}}",
                    process.Id, process.SessionId, identity.User.Value, authentication.High, authentication.Low, session.LogonType, session.LogonTime, session.Session);
            }
            finally { LsaFreeReturnBuffer(ptr); }
        }
    }
}
