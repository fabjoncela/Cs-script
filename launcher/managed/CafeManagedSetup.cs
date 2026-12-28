using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Security.Principal;

internal static class CafeManagedSetup
{
    // The release build embeds only the verified, closed core bundle. No
    // installer arguments, network inputs, executable search, or elevation.
    private static int Main(string[] args)
    {
        if (args.Length != 0) return 20;
        using (var id = WindowsIdentity.GetCurrent())
        using (var self = Process.GetCurrentProcess())
        {
            if (!Environment.UserInteractive || self.SessionId == 0 || id.User == null ||
                id.IsSystem || new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator))
                return 20;
            return Install(id.User.Value);
        }
    }

    private static int Install(string sid)
    {
        string parent = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CafeLauncher");
        string stage = Path.Combine(parent, ".setup-" + Guid.NewGuid().ToString("N"));
        var files = new List<string>();
        var dirs = new List<string>();
        var assembly = Assembly.GetExecutingAssembly();
        try
        {
            if (!Directory.Exists(Path.GetDirectoryName(parent))) return 40;
            CheckDirectory(Path.GetDirectoryName(parent));
            Directory.CreateDirectory(parent);
            CheckDirectory(parent);
            if (Directory.Exists(stage) || File.Exists(stage)) return 40;
            Directory.CreateDirectory(stage);
            dirs.Add(stage);
            CheckDirectory(stage);
            foreach (string name in SetupPayload.Directories)
            {
                string dir = Path.Combine(stage, name);
                Directory.CreateDirectory(dir);
                CheckDirectory(dir);
                dirs.Add(dir);
            }
            var handles = new List<FileStream>();
            try
            {
                for (int i = 0; i < SetupPayload.Paths.Length; i++)
                {
                    string path = Path.Combine(stage, SetupPayload.Paths[i]);
                    using (var resource = assembly.GetManifestResourceStream("Cafe.Bundle." + i))
                    {
                        if (resource == null || resource.Length != SetupPayload.Sizes[i]) return 40;
                        using (var file = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                        {
                            files.Add(path);
                            resource.CopyTo(file);
                        }
                    }
                    var read = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
                    handles.Add(read);
                    using (var sha = SHA256.Create())
                    {
                        if (Hex(sha.ComputeHash(read)) != SetupPayload.Hashes[i]) return 40;
                    }
                }
                string exe = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
                var start = new ProcessStartInfo(exe,
                    "-NoLogo -NoProfile -NonInteractive -File \"" +
                    Path.Combine(stage, @"launcher\managed\Install-CafeFleetCore.ps1") +
                    "\" -DeploymentApproved -ExpectedUserSid " + sid +
                    " -IndependentPublisherPin " + SetupPayload.Publisher +
                    " -ExpectedVersion " + SetupPayload.Version +
                    (SetupPayload.ProvisionForeground ? " -ProvisionForegroundUpdate" : ""));
                start.UseShellExecute = false;
                start.CreateNoWindow = true;
                start.WorkingDirectory = stage;
                using (var child = Process.Start(start))
                {
                    if (child == null) return 40;
                    child.WaitForExit();
                    return child.ExitCode;
                }
            }
            finally { foreach (var handle in handles) handle.Dispose(); }
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("Cafe setup could not complete: " + ex.GetType().Name);
            return 40;
        }
        finally
        {
            // No recursive walks or deletion of preexisting user content.
            for (int i = files.Count - 1; i >= 0; i--)
            {
                try { CheckDirectory(Path.GetDirectoryName(files[i])); File.Delete(files[i]); } catch (IOException) {} catch (UnauthorizedAccessException) {}
            }
            for (int i = dirs.Count - 1; i >= 0; i--)
            {
                try { CheckDirectory(dirs[i]); Directory.Delete(dirs[i], false); } catch (IOException) {} catch (UnauthorizedAccessException) {}
            }
        }
    }

    private static string Hex(byte[] bytes)
    {
        return BitConverter.ToString(bytes).Replace("-", "").ToLowerInvariant();
    }

    private static void CheckDirectory(string path)
    {
        for (var dir = new DirectoryInfo(path); dir != null; dir = dir.Parent)
        {
            if (!dir.Exists || (dir.Attributes & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Invalid Cafe setup stage.");
        }
    }
}
