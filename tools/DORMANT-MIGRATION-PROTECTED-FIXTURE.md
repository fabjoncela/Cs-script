# Protected synthetic dormant migration journal fixture

The module is test-only and disarmed. It never uses a real account identifier,
path, pairing token, controller proof, receipt field or native controller
authority; only fabricated fixture data with a fixed schema. It has no file,
task or network access. It uses Windows CurrentUser DPAPI to test actual protected
serialization for six fabricated old/new byte streams.

The journal is bound to explicit synthetic root, owner, pair, route, old and new
controller and unique transaction identity. The separately DPAPI-protected marker
uses a distinct entropy domain and binds the exact journal ciphertext SHA-256.
The reader also requires an independently held expected **marker ciphertext**
digest, checked before DPAPI. This is not a real trusted anchor. The fixture
observed that a modified byte in a DPAPI envelope header can leave its decrypted
plaintext unchanged; therefore DPAPI alone must not be treated as an exact
ciphertext witness. Both envelope hashes and genuine separately protected
anchor/transaction identity must be held by a reviewed future native route.
Rollback of the anchor and both envelopes together by the same account is not
prevented by this model.

Canonical serialization is bounded and validated by exact reserialization:
all six entries in fixed order, exact old/new hashes and canonical Base64,
closed fields, distinct roles, no extra/missing/duplicate or altered bytes.
The fixture checks actual DPAPI roundtrip, independently held marker identity,
wrong binding/role, modified/swapped ciphertext, cross-journal marker, excessive
size and malformed authenticated plaintext. It refuses arbitrary non-fixture
bytes and returns no recovered byte streams when refused.

No real protected receipt rewrite or migration is implemented. A future native
route still requires independent authority, genuine owner consent, exact held
proof/bytes and protected anchor with explicit replay/rollback semantics, atomic
six-item recovery, old-reader refusal, fresh normal Agent check-in and preserved
dormant state. No enrollment or activation is permitted by this fixture.

Run on Windows PowerShell 5.1 only:
    powershell.exe -NoProfile -NonInteractive -File tools/Test-CafeDormantMigrationProtectedFixture.ps1
