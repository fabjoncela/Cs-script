# Disposable typed profile Save contract (review only)

This is an inert tool fixture, not an endpoint, actual authentication system,
browser integration, local apply action, or real profile store. It opens only
SQLite :memory: with fabricated catalogue profiles and opaque sample CFG. It
imports the existing strict shared draft reference and tests the exact pinned
backend pure validation bytes and catalogue. No actual owner, credential, cookie,
network, file-backed DB, dashboard, Windows process or mutation API is accessed.

The future Save route must first establish genuine owner authorization entirely
separate from the anonymous public action session/CSRF. A native owner-authenticated
or separately authorized server issuance flow may create a narrowly scoped,
short-lived per-profile editor grant with a revocation policy and bounded receipt
retention. The fixture models *only* that separation with an unforgeable-in-context
Python object identity sentinel and a fabricated bearer prefix. It provides no
production security guarantee: any importing test can access the sentinel.
No client can self-issue real grants, reuse a public action cookie or obtain the
private sync bearer. The delivery/session, CSRF/origin, anti-replay, secure transport,
owner binding, rate limiting, revocation and audit design require separate review.
Real grants should be opaque, high entropy, securely held, never logged, never
exposed to unauthenticated clients, and short-lived. The demonstration stores only
hashed fabricated bearer and request identities.

The typed request has exactly requestId, expectedRevision and the existing closed
draft contract (profileId, contractVersion, baseRevision, three base hashes, patch).
Authorization scope, trusted time, current canonical base, expected revision and
hashes must all match. Validate the patch against the independently obtained current
bundle, not a client-supplied full snapshot. Existing website/CFG URLs, voice bind,
credentials and arbitrary CFG commands are not editable; sensitivity alone uses the
existing one-token preserving validator. No local Apply is implied by remote Save.

The fixture serializes a real SQLite transaction and performs conditional update on
the exact prior row, appends one revision history row and marks mirror dirty in the
same transaction, consumes a one-use grant and records a bounded result receipt.
No-op consumes the grant without changing revision/history/dirty. The same request
on the same still-valid grant returns only its exact prior result, never repeats
the update; different request/spent grant, expired grant, stale revision/hash,
malformed/untyped/opaque patch, or changed profile scope fails closed. Time is
sampled again before commit; revision above the shared safe integer bound is not
rounded. Real backend persistence and history/dirty schema are not changed; a
production transaction must be adapted to its actual storage/mirror machinery,
including concurrent non-editor sync writers, bounded idempotency and fail-closed
failure uncertainty. Do not automatically retry an unknown result.

Targeted fixtures cover all catalogue validation cases, synthetic owner denial,
anonymous action-cookie denial, expiry, cross-profile/opaque/invalid requests,
duplicate JSON, exact rollback of fault between CAS and append, duplicate receipt
without replay, one winner across concurrent same-revision grants, revision
exhaustion, no-op, and unchanged unrelated profiles. SQLite is in-memory and a
single fixture lock serializes the same-connection test, not independent-process
production concurrency, restart durability, network failure or real owner auth.
No public Save or Apply control is enabled by these tests.
