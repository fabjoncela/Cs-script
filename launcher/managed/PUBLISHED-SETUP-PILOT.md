# First install for the managed Cafe pilot

This owner-approved route uses the immutable **2026.12.19.10** Internet Cafe
pilot. It is separate from **Update -> Yes**, Home Mode and the Web Runner.
It never uses a Windows code-signing certificate for the Cafe installer and
does not bypass Windows policy.

1. Get the operator script from the **reviewed, exact repository revision**.
   Verify its SHA-256 against the value delivered independently by the
   release owner before running it. Do not pipe a downloaded script into
   PowerShell, change PowerShell policy, or let the pilot release supply its
   own trusted script or hashes.
2. In ordinary, non-elevated Windows PowerShell run
   `powershell.exe -NoProfile -File .\Invoke-CafeManagedSetupPilot.ps1`.
   This only verifies the pinned release. For the same check without
   downloading, add `-BundleDirectory` pointing to the reviewed files.
3. On an **unpaired Internet Cafe account** only, run again with `-Install`
   and confirm the described installation. This creates the managed copy
   and attempts the Desktop shortcut. It will not replace an existing
   managed store. If the result is `InstalledWithoutShortcut`, leave any
   existing shortcut in place and investigate the conflict.
4. Open Cafe through the new shortcut and confirm the managed version. Check
   offline startup and a subsequent signed update before widening the pilot.

The operator script checks fixed artifact hashes and the GitHub workflow,
tag, source revision, issuer and Windows-signed GitHub CLI. It refuses
paired or Home Mode accounts before any install. Never use this route to
upgrade the paired Home Agent or its sign-in entry.
