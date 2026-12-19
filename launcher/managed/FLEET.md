# Centrally managed Internet Cafe rollout (review)

This is a user-context deployment, not a change to the public BAT updater. It
assumes an existing, independently trusted device-management or software
distribution channel. No production trust is enrolled by a download. Do not
copy the private signing key into a Cafe PC, deployment bundle, GitHub, or the
dashboard.

## Build and authenticate

1. Prepare a signed `InternetCafe` runtime and signed shared-entry generation
   with the existing release-owner tools. Both must use the same approved
   publisher key and compatible resolver. Use a clean, reviewed checkout.
2. Run `New-CafeFleetBundle.ps1` with those directories, the public key file,
   its independently approved SHA-256 pin, the exact release version, and a
   fresh output directory on a fixed drive. This only assembles a closed
   bundle; it verifies both signatures, version, distribution, and resolver.
   The packing receipt gives the exact per-file hashes and stable resolver
   SHA-256. Keep the receipt with the release review rather than using an
   unauthenticated sidecar as the trust source.
3. Approve and distribute the reviewed package through the central tool. The
   tool must authenticate the whole delivery, including installer code and
   release inputs, and set the intended user SID and approved pins separately.
   A mutable zip or a publisher fingerprint shipped only with that zip is
   not an authenticated deployment.

## Switch one pilot PC, then expand the same deployment

Run this **as the intended signed-in standard Cafe user**, not as SYSTEM or a
different admin account. A fleet using different Windows accounts targets each
intended account separately. Reset-protected PCs need a persistent profile or
an authorized maintenance-image build. Do not bypass reset protection.

- Setup entry: `launcher/managed/Install-CafeFleetCore.ps1`, with
  `-DeploymentApproved -ExpectedUserSid <SID> -IndependentPublisherPin <SHA-256> -ExpectedVersion <version>`.
  It creates the managed copy under the current profile and the Cafe desktop
  shortcut when the name is available. Leave original downloads and unrelated
  shortcuts alone. Home Mode and existing Home pairing are excluded.
- Follow-up entry: `launcher/managed/Update-CafeFleetCore.ps1`, with
  `-DeploymentApproved -ExpectedUserSid <SID> -IndependentPublisherPin <SHA-256> -StableResolverPin <SHA-256>`.
  Have the trusted controller invoke it only when needed, such as an idle
  signed-in maintenance window. It is one-shot, not a service or polling task.
  It discovers eligible immutable signed core releases, never uses the public
  Web Runner Latest asset, and defers without replacing the current version
  if the feed is offline or the launcher is busy. A new resolver generation
  must be preapproved and installed through the trusted generation path.
- Pilot the existing BAT before setup, the new Desktop shortcut after setup,
  a duplicate named `cafe (4).bat`, then a signed follow-up update and offline
  launch. Verify invalid signatures, no Home Agent or new task, an unrelated
  shortcut with the same name, and the old verified version remaining runnable
  on a rejected update. Use the maintenance image to check reboot persistence
  before expanding.
- Current scope: code and disposable-profile fixtures, no actual fleet
  connection, production signing identity, schedule, public Update → Yes
  bridge, or enrollment of the paired gaming PC. A management product with
  authorization for these PCs still needs to be named and configured.
