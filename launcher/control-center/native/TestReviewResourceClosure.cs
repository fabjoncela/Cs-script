using System;
using System.Reflection;
using System.IO;

namespace CafeLauncher.CenterNative {
    internal static class TestReviewResourceClosure {
        static int Main() {
            var resources = ReviewResourceClosure.Read(Assembly.GetExecutingAssembly());
            if (resources.Count != 5) throw new Exception("Expected exact five-source resource closure.");
            foreach (string[] row in ReviewResourceClosure.Rows) {
                var bytes = resources[row[0]];
                int len = Int32.Parse(row[1]);
                if (!ReviewResourceClosure.ExactBytes(bytes, len, row[2])) throw new Exception("Expected source pin.");
                bytes[0] ^= 1;
                if (ReviewResourceClosure.ExactBytes(bytes, len, row[2])) throw new Exception("Changed resource accepted.");
                bytes[0] ^= 1;
                if (ReviewResourceClosure.ExactBytes(bytes, len + 1, row[2])) throw new Exception("Wrong resource length accepted.");
            }
            bool rejected = false;
            try { ReviewResourceClosure.Read(typeof(string).Assembly); }
            catch (InvalidDataException) { rejected = true; }
            if (!rejected) throw new Exception("Foreign resource inventory accepted.");
            string root;
            using (var scratch = new HeldReviewResources(Assembly.GetExecutingAssembly())) {
                root = scratch.Root;
                foreach (var row in ReviewResourceClosure.Rows) {
                    string leaf = Path.Combine(root, row[0].Replace('/', Path.DirectorySeparatorChar));
                    if (!ReviewResourceClosure.ExactBytes(File.ReadAllBytes(leaf), Int32.Parse(row[1]), row[2]))
                        throw new Exception("Invalid held scratch copy.");
                    bool denied = false;
                    try { using (new FileStream(leaf, FileMode.Open, FileAccess.Write, FileShare.ReadWrite)) {} }
                    catch (IOException) { denied = true; }
                    if (!denied) throw new Exception("Scratch mutation not denied while held.");
                    denied = false;
                    try { File.Move(leaf, leaf + ".unexpected"); }
                    catch (IOException) { denied = true; }
                    if (!denied) throw new Exception("Scratch rename not denied while held.");
                }
            }
            if (Directory.Exists(root)) throw new Exception("Expected only owned scratch files and directories cleaned.");
            Console.WriteLine("PASS: exact five embedded reviewed proof sources; mutation and foreign inventory refused. No source execution.");
            return 0;
        }
    }
}
