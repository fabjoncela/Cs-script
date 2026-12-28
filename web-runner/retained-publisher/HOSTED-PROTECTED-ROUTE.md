# Exact 0.7.18 protected retained publisher route (default off)

This source supersedes only the earlier **disarmed/no workflow** implementation
checkpoint in [native publisher review](NATIVE-PUBLISHER-REVIEW.md). It does
not change the retained 0.7.18 build, installed Runner, updater, browser
readiness configuration, Web Runner 0.7.17 Latest, or Home/Core routes.
Source/fixture success is not a production publication receipt.

The fixed owner-only `web-runner-retained-dispatch.yml` accepts only receipt
`e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd`
on reviewed main, attempt one, with repository variable
`CAFE_RUNNER_DISPATCH_ENABLED=true`. Its built-in token has only Actions
write and Contents read. It makes genuine environment/main/branch-policy
GETs, checks exact dedicated environment/reviewer/rule IDs and typed no-admin
bypass, refuses any prior dispatcher or publisher run, and makes one fixed
workflow dispatch with exact current publisher source and receipt. A failed or
uncertain dispatch is not retried. No release write, secret, policy change,
owner impersonation, or arbitrary workflow input is possible here.

The exact bot-only `web-runner-retained-publish.yml` starts only on main at
the dispatched SHA, and requires a real independent owner approval in
`cafe-web-runner-production`. It is separately disabled unless protected
environment `CAFE_RUNNER_PUBLISH_ENABLED=true` and
`CAFE_RUNNER_APPROVED_RECEIPT_SHA256` equals the exact receipt above.
The environment must retain sole owner reviewer fabjoncela, prevent
self-review, main-only custom branch policy and no administrator bypass.
The actual dedicated environment was independently provisioned separately;
no activation is performed by this source. A separate owner-created
fine-grained repository-only read credential must be stored privately as
`CAFE_RUNNER_POLICY_READ_TOKEN` in this environment (Administration: read,
Actions: read, Metadata: read). Never reuse Home/Core credentials or print
its value. The publisher job's built-in token has only Contents write and
Actions read. The read credential is removed from the process environment
before acquisition/verification subprocesses and passed only to the native
policy/transaction gate. Actual current policy and owner approval must be
read back, not asserted by configuration.

The exact original owner build 52159625225 and artifact 17996340348 are
retrieved by fixed numeric ID using the published independently pinned signed
CLI/root. The artifact inventory and exact native/attestation build steps,
exact original source ancestry and unchanged three compilation-input blob identities, raw ZIP hash/length, four closed entry hashes, manifest and receipt hash
must agree. The public verifier and root are independent pinned bytes, not
provided by the candidate. A private per-run ACL and native held directory/
leaf identity fence protect materialized bytes; all three genuine GitHub
proof subjects are checked before a single invocation of the separately
reviewed native protected transaction. A returned receipt must identify the
same exact immutable Latest release and all three numeric assets. No local
or paired installation, browser action, server acceptance or automatic
readiness flag change is authorized. The previous 0.7.17 remains admitted
until separate actual published .17-to-.18 acceptance and owner-approved
backend transition.

Both legacy and retained publishers use the same exclusive main Runner
sequence, without canceling an in-flight protected release; legacy .18+
publication remains closed. Neither workflow writes during pull requests.
The independent PR review workflow runs only synthetic dispatcher/refusal
and real disposable Windows ACL/path-fence fixtures. A separate local
read-only check retrieved the actual original artifact, validated exact
receipt bytes, and repeated genuine held three-subject proof. These are not
owner review or actual protected publication.
