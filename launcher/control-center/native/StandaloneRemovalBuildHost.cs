// Build-only native subject. No production registration or removal admission.
using System;
using System.IO;
using System.Reflection;
using System.Text;
namespace CafeLauncher.CenterStandalone {
    internal static class StandaloneRemovalBuildHost {
        static int Main(string[] args){
            if(args.Length!=1)return 64;
            if(args[0]=="--verify-fixed-bundle"){
                try{
                    var image=Assembly.GetExecutingAssembly();
                    string[] names=image.GetManifestResourceNames();
                    if(names.Length!=1||names[0]!="CafeCenterStandaloneRemoval.Policy")return 66;
                    using(var input=image.GetManifestResourceStream(names[0])){
                        if(input==null||input.Length<1||input.Length>8192)return 66;
                        byte[] bytes=new byte[(int)input.Length];int done=0;
                        while(done<bytes.Length){int n=input.Read(bytes,done,bytes.Length-done);if(n<1)return 66;done+=n;}
                        if(input.ReadByte()!=-1||ExactFileLease.Sha(bytes)!=StandaloneRemovalPolicyPin.Sha)return 66;
                        var text=new UTF8Encoding(false,true).GetString(bytes);
                        if(!text.Contains("\"productionAdmission\":false")||!text.Contains("\"retainedGenesisBinding\":\"Unavailable\""))return 66;
                    }
                    Console.WriteLine("StandaloneRemovalBundleVerifiedReviewOnly");return 0;
                }catch{return 66;}
            }
            if(args[0]=="--remove-standalone-center"){
                // Independent helper/companion and persistent owner genesis
                // binding, actual register/removal admission are not yet
                // implemented. Fail closed before any local observation.
                Console.WriteLine("StandaloneRemovalAuthorityUnavailable");return 75;
            }
            return 64;
        }
    }
}
