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

### Bounded read-only release inventory acceleration (review source)

The fixed native transaction still re-reads the complete bounded release
inventory at every original preflight and mutation boundary. Only the
inventory's independent numbered HTTPS GETs can overlap: after a first full
page, issue up to four consecutive page requests, consume each in page-number
order, drain all responses and close requests before the next cohort. The
unchanged page size (four), 64-KiB response cap and 100-page scan limit remain.
Duplicate IDs, invalid JSON/metadata, missing or failed reads, contradictory
nonempty pages after a short terminal page, destination ambiguity or a changed
closing first-page identity refuse without retry. The additional first-page
recheck detects common concurrent insertion/deletion/tag changes; it is not a
claim of an atomic GitHub listing snapshot. There is no cached policy or
inventory, no parallel release mutation, and no changed tag/draft/upload/
immutable-non-Latest/Latest or genuine owner approval/byte-proof order.

Read-only authenticated GitHub inventory evidence on December 29 showed 88
release rows in 22 full pages and a serial CLI scan took 8.472 s, excluding the
native scanner's necessary final empty page. The original retained candidate
workflow took 52 s total (run 52159625225); branching off its one-second build
would add runner setup/checkout overhead, while the protected publisher and
published acceptance had not yet run. The native no-socket fixture exercises
23 original serial reads (including the terminal empty page) against the same
logical inventory, up to three harmless terminal-tail reads and one additional
first-page closure check. It measures simulated per-request delay, verifies
four outstanding GETs, and runs the original full seven-write transaction
sequence plus multi-page/duplicate/head-change/failure/pagination negatives.
Actual hosted publication time has not been established. This is source/local
fixture work only; it does not arm or dispatch the 0.7.18 protected release.

### Exact already-reviewed pre-POST source-change recovery

The actual original owner dispatcher run `52411996350`, attempt 1, source
`26e4c4a9ee930d570d8fe572b03402167e3b5686`, stopped with the fixed
`main-source-changed` refusal before the sole POST. Exact failed job
`162126804112` and its five closed step results were read back; the actual
masked raw log was retrieved twice (16,568 bytes, SHA-256
`969d7bcde7067c47b08971daf1b90787fc0eca9f6f8cd5f3145ee8201926c508`), contained
exactly one refusal and no acknowledged dispatch. The two source checks with
that failure are both before the sole POST. Publisher history was empty,
target tag/release/draft absent, and previous immutable Latest .17 intact.
Both scoped enable flags were disarmed; the approved receipt and secret remain.

This source-only recovery strictly admits one newly owner-dispatched run
(with `recovery_failed_run=52411996350` and the same reviewed receipt) only
when both exact filtered and all-ref histories contain exactly that known
failed owner run and this current first-attempt owner run. It confirms actual
prior run/job/steps/source blobs and the fixed log digest through one dedicated
same-token official CLI GET with no raw output; generic API redirect policy
is unchanged. It verifies original candidate run/artifact/source/input blobs,
absent target tag and complete bounded available release inventory, unchanged
immutable Latest, and zero publisher histories before the unchanged single final POST.
All existing exact current-main and genuine protected policy/owner checks stay
in force. The protected publisher repeats authoritative contents-write draft
and target absence checks; the dispatcher only reads its available inventory. Any other prior attempt, missing/changed log, extra run, ambiguous
POST, failed preflight, or source movement refuses: no generic replay and no
new release/activation/approval authority. Do not arm/dispatch until reviewed;
serialize main changes until the child enters genuine owner review.


### Exact empty-draft continuation after observed protected refusal (review source)

Actual protected child `52413818344`, attempt 1 at source
`cfcaed314b24f11dd67ec779273ef57afad10a2d`, failed during job
`162132193494` step 3 with `Runner release inventory ambiguous.` at native
line 634. Its original tag is present at the exact fixed build source,
its exact numeric draft `501645908` has zero assets, and immutable Latest
is still 0.7.17. No upload or release finalization is established. The
actual provider's historical failed run, sole job and approval were read
back; the dispatcher independently verifies the exact prior failed log
and complete history. Do not delete or repeat CreateTag/CreateDraft.

Independent current provider observations show 89 unique typed rows in
22 full pages plus one terminal row and empty following pages. Both
parallel and sequential reads agree, and the actual WinPS5.1 native page
parser accepted all 89. The original failing line could be duplicate ID
or invalid typed row; the precise historical listing is not retained.
GitHub advertises private max-age=60, making just-created draft visibility
and mixed offset snapshots plausible, not proven. No claim that parallel
reads alone caused the refusal.

The new input `continuation_failed_publish_run=52413818344` is fixed and
requires a newly and separately reviewed protected child, never rerunning
an old job. Native code reads the exact prior run, sole job, failed step
and real historical owner approval using the independently authorized
policy GET path. Historical approval is not current authority: every
actual mutation still requires the unchanged fresh current-job provider
policy and genuine owner review. It independently verifies the actual
pristine numeric draft, original source/tag, complete bounded inventory,
exact fixed author, title and creation coordinate, and the unchanged
0.7.17 Latest and three prior asset bytes before any mutation. Existing
held retained archive/receipt and all proof subjects remain mandatory.
The normal route still requires target absence and performs its original
seven fixed writes. The continuation has no create, delete or general
resume surface: only the previously reviewed three exact uploads,
immutable non-Latest publication and final Latest selection, all with
unchanged actual readback/policy fences. A nonempty draft or changed
history/source/tag/identity refuses before a write.

Only this continuation can discard a duplicate-ID or changed-head listing
and perform one entirely new sequential no-cache GET observation including
the closing first-page comparison. The cache request is advisory; the
same closed row/type, unique ID, exact target, response and 100-page
bounds still apply and no rows are merged across snapshots. Persistent
ambiguity, malformed rows, wrong target, HTTP failure or uncertain
mutation remains a refusal. No write is retried. This remains source-only
until exact independent review, hosted fixture checks and a new actual
protected owner approval; never claim publication from the native synthetic
fixture. Existing flags remain disarmed and no actual continuation is run.
