using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Principal;

namespace CafeLauncher.CenterNative {
    // Private, exact source closure scratch materialization. The only caller
    // currently is the inert fixture: there is no production host entry.
    // Never use a caller-supplied source dictionary or installed root.
    internal sealed class HeldReviewResources : IDisposable {
        readonly List<FileStream> holds = new List<FileStream>();
        readonly List<string> files = new List<string>();
        readonly List<string> directories = new List<string>();
        internal string Root { get; private set; }

        private static void ValidateDirectory(string path) {
            if (!Path.IsPathRooted(path) || Path.GetFullPath(path) != path || new DriveInfo(Path.GetPathRoot(path)).DriveType != DriveType.Fixed)
                throw new InvalidDataException("Unsafe native scratch path.");
            for (string item = path; item != null; item = Path.GetDirectoryName(item)) {
                var attributes = File.GetAttributes(item);
                if ((attributes & FileAttributes.ReparsePoint) != 0 || (attributes & FileAttributes.Directory) == 0)
                    throw new InvalidDataException("Unsafe native scratch ancestry.");
            }
        }

        private static DirectorySecurity PrivateDirectory(SecurityIdentifier owner) {
            var acl = new DirectorySecurity();
            acl.SetAccessRuleProtection(true, false);
            acl.AddAccessRule(new FileSystemAccessRule(owner, FileSystemRights.FullControl,
                InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit,
                PropagationFlags.None, AccessControlType.Allow));
            return acl;
        }

        internal HeldReviewResources(Assembly assembly) {
            var resources = ReviewResourceClosure.Read(assembly);
            using (var actor = WindowsIdentity.GetCurrent()) {
                if (!actor.IsAuthenticated || actor.User == null || actor.IsSystem) throw new InvalidDataException("Invalid native review owner.");
                string parent = Path.GetFullPath(Path.GetTempPath()).TrimEnd(Path.DirectorySeparatorChar);
                ValidateDirectory(parent);
                string root = Path.Combine(parent, "CafeCenterNativeReview-" + Guid.NewGuid().ToString("N"));
                if (File.Exists(root) || Directory.Exists(root)) throw new IOException("Native scratch collision.");
                Directory.CreateDirectory(root, PrivateDirectory(actor.User));
                Root = root;
                directories.Add(root);
                try {
                    ValidateDirectory(root);
                    foreach (string[] row in ReviewResourceClosure.Rows) {
                        string path = Path.Combine(root, row[0].Replace('/', Path.DirectorySeparatorChar));
                        if (!path.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("Resource escaped scratch.");
                        string directory = Path.GetDirectoryName(path);
                        var pending = new Stack<string>();
                        for (string p = directory; p != root; p = Path.GetDirectoryName(p)) {
                            if (p == null) throw new InvalidDataException("Missing private root.");
                            if (!Directory.Exists(p)) pending.Push(p);
                        }
                        while (pending.Count > 0) {
                            string p = pending.Pop();
                            Directory.CreateDirectory(p, PrivateDirectory(actor.User));
                            directories.Add(p);
                            ValidateDirectory(p);
                        }
                        ValidateDirectory(directory);
                        byte[] bytes = resources[row[0]];
                        using (var file = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                            files.Add(path);
                            file.Write(bytes, 0, bytes.Length);
                            file.Flush(true);
                        }
                        if ((File.GetAttributes(path) & (FileAttributes.Directory | FileAttributes.ReparsePoint)) != 0)
                            throw new InvalidDataException("Unexpected resource leaf.");
                        var held = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
                        holds.Add(held);
                        if (held.Length != bytes.Length) throw new InvalidDataException("Resource scratch length changed.");
                        var read = new byte[bytes.Length];
                        int offset = 0;
                        while (offset < read.Length) {
                            int count = held.Read(read, offset, read.Length - offset);
                            if (count == 0) throw new InvalidDataException("Truncated resource scratch.");
                            offset += count;
                        }
                        if (!ReviewResourceClosure.ExactBytes(read, bytes.Length, row[2])) throw new InvalidDataException("Resource scratch bytes changed.");
                        held.Position = 0;
                    }
                } catch { Dispose(); throw; }
            }
        }

        public void Dispose() {
            foreach (var hold in holds) hold.Dispose();
            holds.Clear();
            // Cleanup only generated, exact owned paths, without recursive
            // removal. Leave unknown files/directories alone.
            foreach (string path in files) {
                try {
                    if ((File.GetAttributes(path) & (FileAttributes.Directory | FileAttributes.ReparsePoint)) == 0) File.Delete(path);
                } catch (IOException) { } catch (UnauthorizedAccessException) { }
            }
            files.Clear();
            for (int i = directories.Count - 1; i >= 0; i--) {
                string path = directories[i];
                try {
                    if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) == 0) Directory.Delete(path, false);
                } catch (IOException) { } catch (UnauthorizedAccessException) { }
            }
            directories.Clear();
        }
    }
}
