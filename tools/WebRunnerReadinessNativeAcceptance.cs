using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Reflection;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using Microsoft.Win32;

// Hosted disposable integration: exact production-built binary and registration
// method, actual Windows ShellExecute, a loopback-only HTTPS proxy. This does not
// prove an interactive browser external-protocol permission or production API.
internal static class WebRunnerReadinessNativeAcceptance
{
    private static void Check(bool ok, string message) { if (!ok) throw new Exception(message); }
    private static string Line(Stream stream)
    {
        var data = new List<byte>();
        for (int i = 0; i < 8192; i++)
        {
            int b = stream.ReadByte(); Check(b >= 0, "Unexpected EOF.");
            if (b == 10) return Encoding.ASCII.GetString(data.ToArray()).TrimEnd('\r');
            data.Add((byte)b);
        }
        throw new Exception("Header exceeded fixture limit.");
    }
    private static Dictionary<string,string> Headers(Stream stream)
    {
        var result = new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
        for (int i = 0; i < 32; i++)
        {
            string line = Line(stream); if (line.Length == 0) return result;
            int colon = line.IndexOf(':'); Check(colon > 0, "Malformed header.");
            result.Add(line.Substring(0, colon), line.Substring(colon + 1).Trim());
        }
        throw new Exception("Too many headers.");
    }
    private static void Write(Stream stream, string value)
    { byte[] bytes = Encoding.ASCII.GetBytes(value); stream.Write(bytes, 0, bytes.Length); stream.Flush(); }

    private static void Observe(TcpListener listener, X509Certificate2 cert, string authority, string capability, string version, bool accept)
    {
        using (TcpClient client = listener.AcceptTcpClient())
        {
            client.ReceiveTimeout = 5000; client.SendTimeout = 5000;
            using (NetworkStream tcp = client.GetStream())
            {
                Check(Line(tcp) == "CONNECT " + authority + " HTTP/1.1", "Unexpected proxy target.");
                Headers(tcp);
                Write(tcp, "HTTP/1.1 200 Connection Established\r\n\r\n");
                using (var tls = new SslStream(tcp, false))
                {
                    tls.AuthenticateAsServer(cert, false, SslProtocols.Tls12, false);
                    Check(Line(tls) == "POST /v1/actions/readiness/ack HTTP/1.1", "Unexpected native request.");
                    var headers = Headers(tls);
                    Check(headers["Host"] == authority && headers["Authorization"] == "Bearer " + capability &&
                          headers["User-Agent"] == "CafeLauncher-WebRunner/" + version &&
                          headers["Content-Type"] == "application/json; charset=utf-8", "Unexpected native ACK metadata.");
                    int length; Check(Int32.TryParse(headers["Content-Length"], out length) && length > 0 && length < 256, "Unexpected ACK body size.");
                    if (headers.ContainsKey("Expect")) Write(tls, "HTTP/1.1 100 Continue\r\n\r\n");
                    byte[] body = new byte[length];
                    for (int n = 0; n < length;) { int read = tls.Read(body, n, length - n); Check(read > 0, "Truncated ACK."); n += read; }
                    var payload = new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(Encoding.UTF8.GetString(body));
                    Check(payload.Count == 2 && (int)payload["protocolVersion"] == 1 && (string)payload["runnerVersion"] == version, "ACK body outside closed shape.");
                    Write(tls, accept ? "HTTP/1.1 204 No Content\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                                      : "HTTP/1.1 409 Conflict\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                }
            }
        }
    }
    private static int Launch(string uri)
    {
        using (Process process = Process.Start(new ProcessStartInfo(uri) { UseShellExecute = true }))
        {
            Check(process != null, "ShellExecute did not return the native process.");
            if (!process.WaitForExit(12000)) { process.Kill(); process.WaitForExit(3000); throw new Exception("Native check timeout."); }
            return process.ExitCode;
        }
    }
    private static int Main(string[] args)
    {
        string runner = Path.GetFullPath(args[0]), authority = args[2], version = args[3];
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        try
        {
            int port = ((IPEndPoint)listener.LocalEndpoint).Port;
            // Exact binary is unmodified. Only this isolated application's standard
            // .NET proxy configuration routes HTTPS to the loopback fixture.
            File.WriteAllText(runner + ".config", "<?xml version=\"1.0\"?><configuration><system.net><defaultProxy enabled=\"true\" useDefaultCredentials=\"false\"><proxy usesystemdefault=\"false\" proxyaddress=\"http://127.0.0.1:" + port + "\" bypassonlocal=\"false\"/></defaultProxy></system.net></configuration>");
            var type = Assembly.Load(File.ReadAllBytes(runner)).GetType("CafeLauncherWebRunner", true);
            var register = type.GetMethod("WriteProtocolRegistration", BindingFlags.NonPublic | BindingFlags.Static);
            Check(register != null && (int)register.Invoke(null, new object[] { runner, false }) == 0, "Native registration failed.");
            Console.WriteLine("Fixture native registration returned.");
            using (RegistryKey key = Registry.ClassesRoot.OpenSubKey(@"cafelauncher-check\shell\open\command"))
                Check(key != null && (string)key.GetValue(null) == "\"" + runner + "\" \"%1\"", "Exact Windows protocol not registered.");
            using (var store = new X509Store(StoreName.My, StoreLocation.CurrentUser))
            {
                store.Open(OpenFlags.ReadOnly);
                var matches = store.Certificates.Find(X509FindType.FindByThumbprint, args[1], false);
                Check(matches.Count == 1 && matches[0].HasPrivateKey, "Missing temporary fixture TLS certificate.");
                string capability = new string('A', 43);
                string uri = "cafelauncher-check://v1/check/" + capability;
                Console.WriteLine("Fixture starting first OS protocol launch.");
                Task first = Task.Factory.StartNew(() => Observe(listener, matches[0], authority, capability, version, true));
                Check(Launch(uri) == 0, "Native check did not acknowledge.");
                Check(first.Wait(10000), "First ACK not observed.");
                Console.WriteLine("Fixture first ACK observed.");
                Task second = Task.Factory.StartNew(() => Observe(listener, matches[0], authority, capability, version, false));
                Check(Launch(uri) == 1, "Rejected/replayed ACK incorrectly succeeded.");
                Check(second.Wait(10000), "Rejected ACK not observed.");
                Check(!listener.Pending(), "Unexpected native network retry.");
                Console.WriteLine("Fixture second ACK rejected.");
                Check(Launch(uri + "?bad=1") == 1 && !listener.Pending(), "Malformed check URI performed a request.");
            }
            Console.WriteLine("PASS: exact native registration, Windows ShellExecute, fixed TLS POST/closed ACK body, 204 success, rejected ACK and malformed URI fail closed.");
            return 0;
        }
        finally { listener.Stop(); }
    }
}
