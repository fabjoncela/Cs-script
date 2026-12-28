# Separate retained-byte Web Runner publisher review (NO AUTHORITY)

This is a **default-off, in-memory design fixture only**, separate from
the existing Core, Home and Starter publishers. It has no network/CLI
adapter, no token or secret access, no workflow, no real environment
registration, no release mutation, and no server or PC actions. Synthetic
proof and policy transcripts are not operational authorization. Runner
0.7.17 remains the accepted production version until a separately verified
rollout. The .18 candidate proof does not itself authorize publication.

## Prerequisites before an actual publisher exists

1. A dedicated **cafe-web-runner-production** environment must be genuinely
   configured and independently inspected by an authorized repository
   administrator: exact sole owner `fabjoncela` (ID 99296979) as required reviewer,
   independent of the actual GitHub Actions bot initiator (`github-actions[bot]`,
   ID 41898282), prevent self-review, main-only deployment branch policy,
   no administrator bypass, separate default-off enablement, and exact
   owner-approved candidate receipt. Actual authenticated environment GET
   in December 2026 exposes the typed `can_admins_bypass` setting, so a
   future live reader can require literal false; missing/true/non-boolean
   must refuse and caller-provided flags remain non-authoritative. This is
   a review-only identity model: a
   future independently reviewed automated dispatcher may use the repository
   job-scoped GITHUB_TOKEN with only Actions write and necessary reads; no
   owner impersonation, new broad credential or release write authority in
   the dispatcher. No such workflow or environment existed at this model-only checkpoint. The later [default-off hosted route](retained-publisher/HOSTED-PROTECTED-ROUTE.md) reviews that separate implementation; actual dedicated protection was provisioned separately, not activated by the model.
   An environment name alone does not establish protection; GitHub may
   create an unconfigured environment. Neither create one from this review
   nor reuse Core/Home environments or credentials.
2. Keep all writes behind that gate, on fixed reviewed main, first attempt,
   exact source and one exclusive Runner release sequence. The production
   workflow must retain a fresh independent read-only check (bounded,
   initially 60 seconds; re-evaluate immediately before each mutation) of
   the actual repository immutable-release policy and actual environment
   protection. A separately approved least-privilege read credential may
   later be needed; no credentials are created or read here. Do not accept
   a caller-declared approval boolean, arbitrary environment string or
   GitHub workflow status alone as evidence. Confirm trusted deployment
   history/reviewer for this run, with no bypass and exact approval receipt.
3. Exact successful build-only workflow run ID, first attempt, owner and
   triggering actor, fixed repo/head repo, main source/ref and reviewed
   workflow path; native tests, closed candidate attestation/readback
   passed. Pin the retained artifact ID/name/run/source/digest/byte count
   and full exact receipt SHA, independently reviewed before approval.
   Download the *numeric* artifact identity over authorized HTTPS; verify
   closed ZIP inventory (three exact public files plus the proof bundle),
   path/link/size/hash restrictions, exact binary file version .18,
   SHA-list and release-manifest parity. Independently cryptographically
   verify every subject against a separately trusted verifier/root,
   exact repo/source/ref/workflow/signer digest/OIDC/predicate and
   GitHub-hosted execution. Hold exact bytes throughout the promotion;
   synthetic transcripts are fixture notation, not valid proof.
4. Independently pin exact current immutable public Latest .17 release
   ID 498859513, fixed tag and exact three asset IDs/digests/sizes; verify
   live numeric readback, exact typed immutable/public flags and published timestamp, version/tag source as an
   independently retained check, and Latest identity under the exclusive
   sequence. If target release or target tag already exists, or absent
   cannot be positively established by authenticated exact 404 **and a complete paginated authenticated release inventory including private drafts**, stop. Recheck that complete absence after tag creation and before the new draft.
   No fallback to a tag-name upload, a conflicting draft or a new build.

## Proposed narrowly closed transaction

- Create only the exact new .18 lightweight source tag after confirming
  absence; verify the returned source and exact ref. Then create the one
  new .18 draft with exact target source, fixed name, non-prerelease,
  *make_latest=false*. Verify positive numeric ID, empty inventory and
  retained .17 Latest. Never reuse an old/ambiguous draft or tag.
- At each mutation recheck current gate/policy, exclusive sequence, exact
  target tag/source, numeric draft identity, expected already-uploaded
  subset and .17 Latest. Transport must follow the independently reviewed
  held-byte numeric-ID upload pattern from the Core pair, adapted in a
  **separate** Runner module rather than broadening Core. Upload only
  three existing public filenames (held exact bytes) to fixed
  **uploads.github.com** repository/release numeric-ID path and exact
  filename, no redirect, no retry, no arbitrary upload URL, no replacement
  or tag upload fallback. Read back returned positive numeric asset ID and
  exact name/state/hash/size, then independently download by numeric
  identity and verify exact bytes. Do not publish the review bundle as a
  fourth public updater asset; retain it as independent review evidence.
- With all three assets closed and independently checked, publish the
  exact numeric draft **without making it Latest** (draft false,
  prerelease false, make_latest false). Re-read exact immutable release,
  immutable tag/asset inventory and bytes by numeric identity, check
  exact manifest and SHA-list and prove .17 is still Latest.
- Only after that verified immutable readback may the approved protected
  transaction set the same numeric release ID to **make_latest=true**.
  GitHub documents that immutable releases still permit editing the
  Latest designation; this does not authorize modifying assets or tags:
  [Managing releases](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository).
  The actual API must be reviewed against the fixed provider response:
  [Release API](https://docs.github.com/en/rest/releases/releases?apiVersion=2022-11-28).
  Verify exact Latest release ID, immutable tag/reference, all closed
  asset IDs/digests/bytes and Latest manifest values. Do not claim success
  from the write response alone. No Home/Core or other release change.
- Any uncertain response, partial upload, changed prior/gate/tag/asset,
  missing immutable readback, or timeout stops the transaction without
  retry, overwrite, delete, permission bypass or rollback mutation.
  Before final switch .17 must remain Latest; a partial draft or
  confirmed non-Latest immutable .18 remains evidence for a new explicit
  review, not a retry target. If final switch is ambiguous, actual
  Latest is Unknown until independently re-read; contradictory or missing Latest response must never be described as confirmed .17 based on a cached numeric ID. Do not automatically
  make .17 Latest again or claim an uncertain client is downgraded.

## After the genuine protected publication

Publication as Latest permits existing ordinary Runner clients to update;
this is a user-visible release gate, not a disposable build step. Plan a
short exclusive release window and actual hosted .17-to-.18 acceptance
immediately afterward using the separately pinned fixture prepared in #511.
Its approved receipt binds exact .18 source, immutable release and three
public asset identities plus retained proof digest; no ad-hoc receipt or
detached install. Verify actual binary adoption, both registry views,
missing/previous/tampered/foreign/partial registrations. Server must keep
explicit .17 readiness admission until actual .18 acceptance and separate
approval; a version mismatch is Unknown, not a reason to loosen the gate
or launch a browser protocol. Ordinary public actions remain independently
authorized. User decides any subsequent Latest rollback after a failure;
already-updated clients do not automatically downgrade. No paired PC,
private Home, editor, pairing, or readiness flag is changed by the publisher.

This original source-only fixture does not supply an actual proof verifier, held
Windows file/ACL check, authenticated GitHub numeric transport, protected
environment/reviewer proof, exclusive release lock, or operational
publication. Those distinct steps require review and genuine approval.
