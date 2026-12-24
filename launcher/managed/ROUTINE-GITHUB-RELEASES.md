# Routine managed Cafe release routing (opt-in)

The reviewed main version plan is **.github/cafe-routine-release.json**. It is independent of the portable BAT header and Web Runner Latest. A routine version bump consists of reviewing and merging a change to that plan together with the intended release source. Set one family and a new version, for example:

```json
{"schema":1,"family":"Core","version":"2026.12.25.1"}
```

The initial plan is None. Routine automation is disabled unless the repository owner explicitly enables the repository variable CAFE_ROUTINE_RELEASES_ENABLED=true. No release, tag, test PC installation or new secret is created by merging these files alone.

## Family boundaries

- **Core** - runs the existing Core tagged build-only checks; retains the runtime and setup separately. The exact protected standard-user receipt must still cover the current Windows setup/update/rollback pilot. Runtime publishes before Setup, both immutable non-Latest prereleases.
- **Home** - runs the existing Home tagged build-only checks. Publication uses the retained exact-build promoter and protected paired-pilot receipt; it does not enroll, switch, start or update the owner's PC itself.
- **Controller** - runs the existing Home-tag build-only workflow that retains the separately attested native controller. Never dispatches release publication or controller replacement. A new controller version must not reuse an existing Home release tag.
- **Starter** - runs the existing independent Starter tagged build-only workflow. Protected paired-pilot coordinates/source/run approvals remain required; the existing Starter publisher ships the retained artifact separately.
- **ControlCenter** - reserved until its own reviewed release family, proof, local lifecycle and pilot gates exist. No tag, build, or publication is attempted for this request.
- **None** - no requested release. The public Web Runner, portable Drive publishing and enrollment companion are not routed by this workflow.

## Normal release cycle

1. After a reviewed version-plan change merges to main, the router binds the request to the first-parent main commit that changed the plan, not an arbitrary branch or later documentation commit. It creates one exact lightweight version tag and dispatches the existing build-only workflow with the explicit publish flag false.
2. Wait for Windows fixtures, candidate attestation and retained artifact validation. A pending build is left alone; failed/expired/duplicate/conflicting runs or tags fail closed instead of silently rebuilding. A prior failed publication or partial draft is never overwritten or retried automatically.
3. Conduct the required real disposable Core or paired Home/Starter pilot for that exact artifact. Record the normal protected approval in the existing production environment using the tested receipt schema. After that approval, the authorized release/pilot process sets **CAFE_ROUTINE_PROMOTION_READY** to the exact routing pointer **Family|version|sourceSHA|buildRunId**. This is a non-secret pointer, not a substitute for the protected approval or proof. Do not set it merely because CI passed. Existing environment approvals, file digests, proof, exact retained build, immutability and draft inventory checks remain authoritative.
4. The router dispatches the existing protected promoter when the exact pointer matches its one current family's tested build. Core's second dispatch follows the successful Runtime publication, once the exact runtime exists; Setup still verifies that runtime's protected digest. Main workflow completion, hourly schedule, or manual router run handle progression without repeated manual dispatch. A stale pointer for another family/version/source/run is ignored. On a failed attempt, investigate and use the established reviewed recovery flow, not an automatic retry.
5. Existing publishers still verify exact assets, proof, repository release lock and published immutable state. Web Runner remains Latest. Existing README component metadata updates show build-only versus published versions.

The router does not initiate a paired pilot, change trusted-root or signing policy, create approval records, or turn a bare passing CI into permission to publish. Automating those evidence-producing pilots requires a separate supported deployment/test authority. The existing GitHub immutability read credential and protected environment configuration remain unchanged; no new secret, purchased Windows certificate, ProDesk private key or passphrase is needed. The owner can leave the feature off or choose a None plan at any time.
