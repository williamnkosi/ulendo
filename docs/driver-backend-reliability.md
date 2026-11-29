# Atomic driver assignment and availability (ULENDO-15)

Branch: `ULENDO-15/driver-backend-reliability`.

Availability changes now check the current driver and write its status in one
RTDB transaction. Matching queries available candidates, then rechecks their
status, assignment, and location in a transaction that writes the offered ride
and driver reservation together. It selects another candidate if a driver became
unavailable, and leaves the ride requested when none remain eligible.

If offline commits first, that driver cannot be selected. If matching commits
first, offline fails with `failed-precondition` and preserves the assignment.
Competing rides cannot both claim one driver. Transaction callbacks have no
external side effects; only the winning assignment sends FCM, after commit.
A notification failure leaves the database assignment intact. Replaying matching
for an already offered ride does not reserve another driver or resend its offer.

Callable payloads, responses, database paths, and app contracts are unchanged.
Optional database arguments on internal helpers permit independent emulator
connections; deployed callables continue to use their default database.

## Transaction scope and remaining work

Driver and ride records live in separate top-level trees. Their shared atomic
boundary is currently the database root. This preserves existing contracts and
avoids a partially published reservation if the process crashes between writes.
It also means unrelated RTDB traffic can cause retries, and transactions handle
the full root payload. This is a correctness fix, **not a capacity guarantee**.
Before scaling, colocate authoritative dispatch state under a smaller shared
transaction boundary and measure contention. SDK transaction exhaustion or
transport failures remain errors rather than successful assignments.

The initial atomic-assignment change did not implement connection health;
the follow-up is documented in [driver-presence.md](driver-presence.md).
Offer expiry, rider-request deduplication, transactional trip transitions, and
retry/reconciliation for failed request creation. Existing client permissions
on driver status/pointers still need hardening; these guarantees cover backend
commands, not malicious clients rewriting their own records. The initial fix
changed no rules or app code; the connection-health follow-up adds both. Neither
change has been deployed or written to production data.

## Verification

Checks ran from `functions/` with Node 20.20.2, per the existing harness. Java
23.0.2 and cached, checksum-verified emulator binaries were used. The configured
production runtime remains Node 22; it was not separately exercised here.

- TypeScript build and full ESLint check.
- Five focused Node tests: availability, matching, ride journey, and fixtures.
  Callback-replay cases cover stale/offline/busy candidates, uncached null,
  metadata preservation, no-driver behavior, and post-commit notification failure.
- The emulator runner includes six backend concurrency tests in addition to
  existing rules tests. Separate Admin SDK connections exercise both commit
  orders, 12 simultaneous offline/matching races, competing rides, repeated
  matching, and concurrent location publication. Runs use only the demo project.
- Two consecutive emulator passes verify teardown and repeatability.

Evidence: `.cache/backend-tests/driver-reliability/` (`build.log`, `lint.log`,
`unit.log`, `emulators-2.log`, `emulators-3.log`). The initial emulator run failed
because the test used a namespace without the configured index; its evidence
is retained in `emulators-1.log`. Corrected runs use the CLI's demo default RTDB
namespace. Production deployment and device smoke tests were not performed.
