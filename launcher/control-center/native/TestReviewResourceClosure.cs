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
            Console.WriteLine("PASS: exact five embedded reviewed proof sources; mutation and foreign inventory refused. No source execution.");
            return 0;
        }
    }
}
