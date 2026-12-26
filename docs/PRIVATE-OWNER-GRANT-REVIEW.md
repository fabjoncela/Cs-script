# Private owner witness to typed editor grant (disposable source review)

The production public Web Runner action session is anonymous; it must not
become editor identity. The existing private Home Remote dashboard uses an
owner-only identity from its trusted Tailscale Serve boundary, but that does
not authorize public profile writes or automatically sign editor requests.
This fixture tests **only** a hypothetical explicit private-owner handoff.
No deployed owner identity, Tailscale route, grant, secret, browser session,
HTTP handler or public mutation is created or accessed.

The fixture stands on the append-only SQLite review (#456) and the exact
shared strict draft catalogue. It uses a unique owned disposable DB and
ephemeral synthetic HMAC key; only a synthetic trusted-transport owner
sentinel can create a witness. The sentinel and MAC are not real authentication,
and the fixture does not install an HMAC key or propose trusting an arbitrary
public request header. A real implementation needs independently authenticated
private owner issuance, trusted proxy isolation/identity, actual session and
owner binding, explicit consent, a securely designed handoff, trusted server
clock, revocation and bounded retention. Do not copy the private Home Remote
cookie, public action session or a sync/publish credential.

The closed signed witness has a distinct domain, purpose and subject, exact
profile, revision and three base hashes, recipient editor session digest,
unique nonce, issue time and 30-second expiration. Canonical bytes and exact
MAC must match. A different session, scope, identity, purpose, revision,
hash, expiry, unknown field, malformed or duplicate JSON, or invalid signature
refuses without a write. A synthetic public recipient can only exchange a
valid owner witness assigned to its own distinct session.

One actual SQLite transaction consumes that nonce and creates the existing
fixture's one-use grant scoped to the exact base and remaining witness
lifetime. It revalidates the current stored canonical bundle and time. Fault
or expiration before commit rolls both records back. A second exchange of
the same witness cannot mint another grant even under concurrent connections.
Only hashed identities are retained, no bearer/key/signature plaintext. The
synthetic result includes a fabricated bearer solely to demonstrate the next
fixture operation; no real token or URL handoff is implemented. An uncertain
issuance must not be automatically retried; a real short-lived protected
handoff/receipt and revocation policy must be reviewed independently.

The existing append-only typed Save fixture consumes that grant only for
the exact same recipient session and base. Its lost-response receipt-only
lookup and idempotency preserve prior revisions without replay. All other
profiles remain untouched. A trusted-process clock wrapper refuses a
backward tick even after an observed expiry; this is not a durable
distributed clock across actual restarts. Real service expiry must never
resurrect a grant after clock rollback and must remain separate review work.

No Save or Apply UI is enabled. These are disposable source-only fixtures
and not actual owner authentication, live endpoint or deployment acceptance.
