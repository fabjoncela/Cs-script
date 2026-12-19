# Prepare a detached Home setup controller manifest

This is an offline preparation step for the fixed Windows Home migration controller, not an installer or a release. Use an isolated staging directory and the independently reviewed **CafeManagedUpdateHost.exe** from the intended release. Preparation neither executes the host nor validates its behavior. It performs a basic file format guard and binds the bytes you supply. Review the source/build and record its provenance before signing.

Import the checked-out preparation module in Windows PowerShell 5.1:

~~~powershell
Import-Module .\home-remote\managed\CafeHomeSetupControllerPackage.psm1
New-CafeHomeSetupControllerPackage -ControllerPath C:\Offline\Build\CafeManagedUpdateHost.exe -PublisherPath C:\Offline\Review\home-public.xml -Version 2026.12.19.7 -OutputDirectory C:\Offline\Review\home-controller-unsigned
~~~

Use the actual reviewed release version; the one above is illustrative. The output directory must not exist. Only the exact known public XML fingerprint is accepted, and no private key input is supported. The unsigned output contains exactly:

- **CafeManagedUpdateHost.exe**: exact supplied bytes (up to 32 MiB).
- **home-setup-publisher.xml**: exact public XML bytes (up to 8 KiB); production SHA-256 fingerprint **150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba**.
- **home-setup-controller.json**: BOM-free UTF-8 containing schema 1, scope CafeHomeMigrationController, release version, lowercase SHA-256 of the EXE, and literal byte length. This is the signing input. Record its SHA-256 from the result and confirm it again on the offline signing machine.

A separately authorized release owner must review and sign those **exact manifest bytes**, including their existing serialization, using the pinned RSA publisher. The detached **home-setup-controller.sig** must be the raw RSA PKCS#1 v1.5 SHA-256 signature, not hex, Base64, or Authenticode. This tool cannot sign, publish, install, or update the production publisher or any installed PCs. An unsigned output is not installable. The verified signed artifact is for the fixed **Managed\entry** controller location; activation is a separate step.

Run **Test-CafeHomeSetupControllerPackage.ps1** for the disposable local fixture. Its inert EXE bytes and placeholder publisher are never run, installed, or accepted by the exported production command.
