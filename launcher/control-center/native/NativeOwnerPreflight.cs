#if CAFE_NATIVE_OWNER_PREFLIGHT
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;

namespace CafeLauncher.CenterNative {
    // Only the independently verified build-only host may be launched by a
    // future trusted installer. The resource closure cannot attest itself.
    // This fixed operation runs the exact reviewed VerifyOnly source; it
    // never requests consent or writes a production selection/receipt.
    internal static class NativeOwnerPreflight {
        internal static readonly string[] AdapterRow = {"launcher/control-center/native/NativeOwnerPreflightAdapter.ps1", "2121", "6f93a438862de927589c4cfd3668b20a5f98f1ef21b2589ca71de837e3967491"};
        private static string Quote(string value) {
            if (String.IsNullOrEmpty(value) || value.IndexOf('"') >= 0 || value.IndexOf('\r') >= 0 || value.IndexOf('\n') >= 0)
                throw new InvalidDataException("Unsafe fixed argument.");
            return "\"" + value + "\"";
        }

        private static string FixedPath(string root, string relative) {
            string path = Path.GetFullPath(Path.Combine(root,relative.Replace('/',Path.DirectorySeparatorChar)));
            if (!path.StartsWith(root + Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Resource path escaped.");
            return path;
        }

        private static void RequireSafeExecutable(string path) {
            if (Path.GetFullPath(path) != path || new DriveInfo(Path.GetPathRoot(path)).DriveType != DriveType.Fixed)
                throw new InvalidDataException("Unsafe fixed interpreter.");
            for (string current=path; current!=null; current=Path.GetDirectoryName(current)) {
                var attrs=File.GetAttributes(current);
                if ((attrs & FileAttributes.ReparsePoint)!=0 ||
                    ((attrs & FileAttributes.Directory)!=0)!=(current!=path))
                    throw new InvalidDataException("Redirected interpreter.");
            }
        }

        internal static int Run(Assembly assembly) {
            try {
                // Check fixed proof and source closure before asking anything
                // about the actual Windows owner or installed state.
                FirstAdoptionProofResources.Read(assembly);
                using (var owner=WindowsIdentity.GetCurrent()) {
                    var principal=new WindowsPrincipal(owner);
                    if (!Environment.UserInteractive || Environment.GetEnvironmentVariable("CAFE_LAUNCHER_TEST_MODE")=="1" ||
                        !owner.IsAuthenticated || owner.User==null || owner.IsSystem ||
                        principal.IsInRole(WindowsBuiltInRole.Administrator) || Process.GetCurrentProcess().SessionId==0) {
                        Console.WriteLine("NativeOwnerPreflightWrongSession");
                        return 69;
                    }
                }
                using (var held=new HeldReviewResources(assembly,FirstAdoptionProofResources.AllRows())) {
                    string root=held.Root;
                    string system=Environment.SystemDirectory;
                    string powershell=Path.Combine(system,"WindowsPowerShell","v1.0","powershell.exe");
                    RequireSafeExecutable(powershell);
                    string script=FixedPath(root,AdapterRow[0]);
                    string args="-NoProfile -NonInteractive -STA -File "+Quote(script);
                    var info=new ProcessStartInfo(powershell,args) {
                        WorkingDirectory=root,UseShellExecute=false,CreateNoWindow=true,
                        RedirectStandardOutput=true,RedirectStandardError=true
                    };
                    // Derive bounded Windows paths rather than preserve
                    // arbitrary inherited module, token, loader or test env.
                    string windows=Path.GetDirectoryName(system);
                    string programFiles=Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
                    var env=info.EnvironmentVariables;
                    env.Clear();
                    env["SystemRoot"]=windows;
                    env["WINDIR"]=windows;
                    env["SystemDrive"]=Path.GetPathRoot(windows).TrimEnd(Path.DirectorySeparatorChar);
                    env["ProgramFiles"]=programFiles;
                    env["ProgramData"]=Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
                    env["USERPROFILE"]=Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
                    env["LOCALAPPDATA"]=Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                    env["APPDATA"]=Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
                    env["TEMP"]=root;
                    env["TMP"]=root;
                    env["PATH"]=system+";"+windows+";"+Path.GetDirectoryName(powershell);
                    env["PSModulePath"]=Path.Combine(system,"WindowsPowerShell","v1.0","Modules")+";"+
                        Path.Combine(programFiles,"WindowsPowerShell","Modules");
                    using (var child=Process.Start(info)) {
                        var stdout=child.StandardOutput.ReadToEndAsync();
                        var stderr=child.StandardError.ReadToEndAsync();
                        if (!child.WaitForExit(120000)) {
                            // Stop only this exact private read-only child,
                            // never the tray/controller or any other process.
                            child.Kill();
                            child.WaitForExit(5000);
                            return 70;
                        }
                        if (!stdout.Wait(5000)||!stderr.Wait(5000)||
                            stderr.Result.Length!=0||stdout.Result.Length>4096) return 70;
                        // Never copy arbitrary child output to logs: accept
                        // only an exact matching status and exit code.
                        string response=stdout.Result.TrimEnd('\r','\n');
                        if (child.ExitCode==0 && response=="NativeOwnerPreflightEligibleNotActivated") {
                            Console.WriteLine(response); return 0;
                        }
                        if (child.ExitCode==71 && response=="NativeOwnerPreflightDeferredNotActivated") {
                            Console.WriteLine(response); return 71;
                        }
                        Console.WriteLine("NativeOwnerPreflightRefusedNotActivated");
                        return 72;
                    }
                }
            } catch { Console.WriteLine("NativeOwnerPreflightRefusedNotActivated"); return 72; }
        }
    }
}
#endif
