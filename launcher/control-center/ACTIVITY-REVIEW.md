# Local Control Center Activity (#22)

Source-only combined UI helper, not a published companion. The reviewed new companion pin includes the Activity source; installed files are unchanged.

- The Control Center passes its fixed CafeLauncher root and named local action to `Write-CafeCenterActivity -Root $Root -Action $Key -Outcome $Outcome`. Use `-Failed` in the catch path without passing an exception or its text. The return value is a Boolean for diagnostic persistence only; never use it to authorize, retry, or infer an action succeeded. Do not block a verified local action if logging fails.
- `Get-CafeCenterActivity -Root $Root` returns newest-first validated rows with `Utc`, `Component`, `Action`, `Outcome`, `Stage`, `Build`. Only exact known action/outcome pairs can produce Confirmed or Requested; unexpected results remain Unconfirmed, and blocked/deferred/failed are distinct. Confirmation here describes the verified local action response, not remote readiness, completed update or external effect.
- Build defaults to `Not verified`. Pass an independently verified semantic release or an existing verified build marker from the status provider only. A syntactically valid string is not proof. No raw exceptions, network data, account/device IDs, job IDs, pairing digests, tokens, paths, credentials, or arbitrary text enter records. Use separate safe static messages when the UI needs detail.
- The existing ControlCenter directory is required. `activity.v1.json` is local-only, capped at 48 KiB and 60 entries. Rows older than 30 days are omitted on read and pruned on next successful append. Exclusive lock file and fixed disposable staging file avoid concurrent lost updates and unbounded staging files; write failure is nonfatal, contents are never authority. Reparse paths and malformed records are refused; corrupt/oversized history is not shown and a successful new append starts a safe bounded history. No upload, network, scheduled task, or automatic replay.
- Native disposable fixture: `powershell.exe -NoProfile -NonInteractive -File launcher/control-center/Test-CafeControlCenterActivity.ps1`. Covers exact requested vs confirmed, mismatch and unknown/error redaction, invalid action, contention, size/count, age, invalid rows, corrupt recovery, interrupted staging and junction refusal. It cannot demonstrate the future integrated UI or a released companion.

UI integration: optional explicit Activity root passed only by the verified standalone/embedded entry, not inferred from arbitrary command-line arguments; no write for legacy tests without an explicit fixture root. Capture `Key` in existing named action callback; project only exact return values, pass `-Failed` on catch, display safe records on read. There is no raw diagnostics export or Sentry upload. Add the native test to combined CI when the coherent companion source and proof pins are reviewed.

## Genuine hosted Core acceptance (2026-12-25)

Test-only PR #328 merged at 543bdf10fa3a44416f7e629ea3c863f9d9e47740 (tree 1b65d478f108693d2b13377f7d81bac1423c89bf). Manual run [51784377507](https://github.com/fabjoncela/Cs-script/actions/runs/51784377507), standard-user job 160091174265, succeeded after independently resolving exact immutable Core .24.6 and unpublished verified Home-family companion .24.19 (source a3323f66df81db23c45a3857ba7a2725e009bb72; artifact 17801700544; archive SHA-256 f5ac972b430c398c91c34cdfa9f3b2cee36e57980a8fd446e3b7197c25771de3; script SHA-256 362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be; proof SHA-256 0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db).

Actual disposable standard-user output:

    PASS: public immutable Core release enrolled, Desktop shortcut created and verified Cafe window opened.
    PASS: actual Core 24.6 fast entry, deep retained version, stale refusal and one Core row.
    PASS: actual disposable Core create-only repair callback, foreign conflict, Activity blocked and confirmed, no Home controls.
    PASS: offline retained proof, tampered payload refusal, exact restoration and no Home state creation.

The actual hidden native WinForms repair callback blocked a foreign shortcut, repaired a missing shortcut via the fixed verified Core action, confirmed Activity records, and restored the exact original owned shortcut. This is genuine hosted Core #21/#22 acceptance, not a human click, paired Home acceptance, release, installed UI upgrade, or authorization to activate independent Control Center selection. No live owner PC changed.
