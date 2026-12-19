# Private Home Starter release preparation (review only)

This creates and verifies a **first-install artifact tree** for the legacy Home Agent. It does not install or activate the Starter, change the current launcher pin, run either executable, register a task, read pairing, toggle Settings, or contact the ProDesk. Do not run it against the installed Cafe directory. Do not include a receiving account's policy in a public Git or release artifact.

Run these commands in 64-bit Windows PowerShell 5.1 from the frozen review checkout. Use two fresh paths below an existing, protected offline staging directory. Run one native build identity per PowerShell invocation.

    $issuerSha = '150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
    $agent = (Resolve-Path .\home-remote\start-broker-review\pilot-agent\HomeRemote.ps1).Path
    $agentSha = (Get-FileHash -LiteralPath $agent -Algorithm SHA256).Hash.ToLowerInvariant()
    # Compare $agentSha with the independently reviewed exact commit's raw bytes before proceeding.
    $native = & .\home-remote\start-broker-review\native\Build-CafeHomeStartBroker.ps1 -OutputDirectory $newNativeBuildDir -IndependentPublisherPin $issuerSha -ReviewedAgentDigest $agentSha -StarterVersion $approvedPilotVersion
    $nativeSha = (Get-FileHash -LiteralPath $native.Executable -Algorithm SHA256).Hash.ToLowerInvariant()
    # Independently approve the exact native file and its resulting SHAs, not only the source.
    Import-Module .\home-remote\start-broker-review\CafeHomeStarterPilotPackage.psm1
    New-CafeHomeStarterPilotPackage -ReviewedHomeAgent $agent -IndependentAgentSha256 $agentSha -ReviewedExecutable $native.Executable -IndependentExecutableSha256 $nativeSha -PublisherPublicKey $approvedPublicRsaXml -Version $approvedPilotVersion -OutputDirectory $newUnsignedBundle -IndependentlyReviewed

The output holds raw pinned HomeRemote as HomeRemote-<sha>.ps1; StartBroker contains the fixed native EXE, the public-only RSA XML, the unsigned capability input, both exact canonical module closures and an empty UsedRequests ledger. Packaging the same frozen binary, agent, public key, module bytes and version twice produces identical files. The legacy compiler does not promise a byte-identical rebuilt PE. Do not substitute a recompiled or different executable after review. Staging verifies the literal build, agent and issuer values in reflection-only mode without running it.

The preflight requires two **independent detached approvals** under StartBroker (raw RSA/SHA-256 signatures, not Authenticode):

1. starter-capability.sig over the exact generated starter-capability.json bytes.
2. starter-settings.json and starter-settings.sig, exact schema 1 and eight keys: schema, scope (CafeHomeStarterSettings), ownerSid, pairTag (SHA-256 of exact current Device.json bytes), origin (exact canonical private Serve HTTPS authority, not Funnel), version, agentSha256, starterSha256. A trusted local/owner-specific approval procedure has to verify and produce these facts. Never put a token, credential, hostname or real owner-specific policy into a public artifact. This tool never accesses the pair to derive the values.

Only after both approvals exist, run verification with separately verified receiving values:

    Confirm-CafeHomeStarterPilotPackage -SignedOfflinePackage $unsignedBundleAfterDetachedSignatures -IndependentAgentSha256 $agentSha -IndependentExecutableSha256 $nativeSha -Version $approvedPilotVersion -ExpectedInteractiveOwnerSid $ownerFromPrivateApproval -ExpectedPairTag $pairTagFromPrivateApproval -IndependentlyVerifiedPrivateServeOrigin $originFromPrivateApproval -OutputDirectory $newVerifiedBundle -IndependentlyReviewed

The installer-readiness stage validates a closed tree, verifies both signatures and exact receiving identity/bindings, rehashes the copied files under a fresh sibling stage, and publishes only that stage using a same-volume directory rename. An occupied ledger, extra files, invalid signature, wrong exact bytes, pre-existing output, or unknown verification result cannot produce the final stage. Status VerifiedStagedNotInstalled is not authorization to copy these files into a live profile, activate anything or launch a second worker. The future authenticated installer must still reverify into the receiving protected tree, check live local consent and exact live identity/pairing, preserve prior state and replay receipts, and separately prove the same-session listener and safe rollback in a paired pilot. Existing Starter state is not an upgrade target for this first-install verifier.

See [the separate candidate launcher and legacy sign-in review](PILOT-TRANSITION-REVIEW.md)
for the unchanged ordinary .15 pin, the explicit pilot-settings lane, and the
read-only transition plan. No live installer is supplied by that review.

Local disposable test:

    powershell.exe -NoProfile -NonInteractive -File home-remote/start-broker-review/Test-CafeHomeStarterPilotPackage.ps1

It builds but never runs the exact production-shaped native entry with an ephemeral fixture publisher, signs only disposable inputs, confirms exact staged bytes and expected identity, and rejects unsafe/cross-bound cases. Dedicated hosted Windows also tests exported Open-CafeHomeStartBroker against the artifact prepared with the disposable ordinary owner. No real pair, real publisher key, scheduler, backend, credentials, or managed-rollout files are involved.
