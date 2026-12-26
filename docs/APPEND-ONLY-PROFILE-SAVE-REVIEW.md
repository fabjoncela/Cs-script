# Append-only typed profile Save qualification (source only)

This is the next disposable storage fixture for the shared typed draft
contract, not a server endpoint or real owner authorization. It opens only
an exclusively created temporary SQLite file with synthetic profiles. It
has no caller-selected DB path, network, public Save/Apply control, real
grant issuer, credentials, live profile, deployed service or configuration.

## Exact backend witness

Read Git-pinned backend 05b73517bea0fbd7af519ac177c267e795cd7341
server and pure validation blobs with replacement objects disabled, Git
redirection environment removed and SHA-256 verification. Extract only
the actual profile_revisions append-only table, its index,
github_mirror_state table, initial generation row, the existing
latest-profile SELECT and append INSERT SQL, and pure _json_bytes /
_mark_github_mirror_dirty AST functions. Do not import or initialize the
actual server. The backend validation bytes are identical to the earlier
strict draft reference. Synthetic grant/receipt tables are deliberately
new fixture-only names and are not a production migration.

## Transaction and failure boundaries

Every operation uses its own SQLite connection, WAL, and BEGIN IMMEDIATE
when writing. No Python writer lock serializes the tests. A fabricated
owner identity object is only a test marker, not an authentication method.
It issues a short-lived, one-use synthetic grant bound to the exact profile,
current revision and three base hashes, and separate synthetic editor
session. Tokens/session values are stored hashed, never returned to an
anonymous action cookie or public UI. Verify grant identity and trusted
fixture clock, exact revision/current canonical profile/graphics/CFG bytes,
and existing strict draft validation inside the same write transaction.

Save appends a new immutable profile revision (no overwrite of old rows),
marks the actual mirror generation dirty, consumes the grant and records
the exact bounded result in one commit. No-op consumes the grant/receipt
without appending or changing the mirror generation. Revision exhaustion,
incorrect identity or base, noncanonical/malformed/opaque requests, expired
grant and changed concurrent revision refuse. The synthetic draft never
permits credentials, website URLs, arbitrary CFG or voice bind; only the
existing typed fields and one existing sensitivity token.

The fixture injects failures after append, dirty generation, spend and
receipt and checks exact rollback. A simulated lost response after COMMIT
is Unknown; a separate query-only connection reads the exact correlated
receipt without automatically retrying Save. On hosted Linux a separate
forked process with no inherited open SQL connection reopens the owned DB
and reads the receipt; the same fixture on Windows tests independent
connections (not a full service restart). Only the exact same spent grant,
session and request digest returns the old receipt, not a second append.
Receipt lookup after expiry refuses. Separate independent SQLite
connections compete for one revision both between two editors and a
synthetic ordinary sync writer using the exact existing SQL, proving one
winner and the loser refuses, with previous revisions retained. This is
not real network/HTTP concurrency, power-loss durability, production
connection lifecycle, or an actual owner-issued grant.

Cleanup checks the exclusive temporary root/file identities and closed
inventory, never recursively deletes unknown files or manually deletes
SQLite sidecars. A foreign sentinel causes refusal and remains unchanged.
No configuration, existing file or real database is read or written.

## Required before production

Separately review a genuine private owner grant issuer, explicit scoped
per-profile authorization, bounded high-entropy grant/session/receipt
retention and revocation, trusted server clock/expiry, strict same-origin
CSRF and transport, redacted logs, rate limits and actual multi-process
ordinary sync integration. The public anonymous action session or a
private sync/publish bearer must not provide editor authority. Do not
automatically replay an uncertain Save. Keep Save entirely disarmed until
the owner approves and actual deployed route acceptance passes; local
Windows Apply remains a separate existing authority and feature.
