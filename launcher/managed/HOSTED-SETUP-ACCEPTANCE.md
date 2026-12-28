# Disposable Windows acceptance for Cafe Managed Setup .14

This test-only workflow admits only the named same-repository review branch against main and independently approved immutable .14 digests. It has no production environment or write permissions. The fixture rejects missing or mismatched release metadata, attestation, or hashes before starting the installer. It does not release, sign, or run on an attached user's PC.

An interactive hosted Windows VM and a fresh, non-admin real Windows profile are required. A desktop, profile, or policy restriction is a test blocker, not permission to override it. The native installer exit code, confirmed core version, current-user Cafe shortcut, and absence of Home Agent files and tasks are checked. The VM is disposable.

This does not click the regular launcher GUI's **Update -> Yes**, test that consent handoff, launch Cafe through the shortcut, prove SmartScreen on a consumer desktop, or test subsequent updates. Those are separate acceptance cases.