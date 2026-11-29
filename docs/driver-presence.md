# Driver connection health (ULENDO-15)

Availability (`available`, `offline`, `offered`, `busy`) remains on the driver
record. Connection health is stored separately:

```text
driver_presence/{uid}/lastSeenAt
driver_presence/{uid}/connections/{connectionId}/connectedAt
driver_presence/{uid}/connections/{connectionId}/heartbeatAt
```

The driver app registers an atomic server `onDisconnect` operation **before**
publishing each connection. That hook removes only its connection and records
`lastSeenAt` with Firebase server time. Every reconnect creates a new ID, so a
late disconnect cannot erase a newer connection or another device's connection.
Presence starts with the authenticated driver shell. Heartbeats use server
timestamps every 15 seconds, independently of GPS and availability. They
continue while the driver is manually offline and stop when the feature is
disposed. Going online waits for initial presence registration before GPS and
the availability callable. Availability itself is never written by this service.

Rules allow only the owner to access their presence record, require server-time
timestamps and an immutable `connectedAt`, and reject unexpected fields. Updating
a heartbeat cannot recreate a removed connection. Backend matching and cleanup
use Admin access; other clients cannot list driver presence.

## Matching and grace

Matching rechecks all of these inside its assignment transaction:

- Available, unassigned driver with valid coordinates.
- At least one connection with a heartbeat within 45 seconds.
- Driver location updated within 45 seconds (5 seconds of clock skew tolerated).

After Firebase detects a socket disconnect, the server hook removes that socket
from eligibility immediately. This does not mean a network failure is detected
instantaneously. A missing/stale heartbeat also excludes the driver, even if a
suspended app leaves its socket open. A healthy second connection keeps the
driver eligible; the separate GPS freshness check still applies.

`expireDisconnectedDriversFunction` runs every minute. Once no connection is
healthy, an explicit disconnect receives 60 seconds of grace. An open connection
with stale heartbeats receives the 45-second freshness window plus 60 seconds
of grace. The status update occurs on the next scheduled run, up to another
minute later. Missing/malformed legacy presence is ineligible immediately and
can be marked offline at the next sweep.

Cleanup atomically rechecks current health and availability, skipping any active
ride pointer and all offered/busy drivers. It never clears trips. Reconnecting
before grace ends preserves availability; reconnecting after automatic offline
does not silently opt the driver back online. Active trips restore normally.

## Deployment and limits

Deploy the updated rules and upgraded driver app before enabling the stricter
matching function and scheduled cleanup. Older apps do not publish presence and
will be excluded by matching. Deploying the scheduler creates a Cloud Scheduler
job; its delivery was not exercised by these local tests. No deployment was
performed. Mobile background execution is platform-dependent; suspension safely
expires heartbeats rather than claiming the driver is reachable. Auth loss or a
failed disconnect hook is likewise bounded by heartbeat expiry.

Matching and cleanup still transact at the shared RTDB root under the existing
schema. Added heartbeat traffic reinforces the need to measure contention and
narrow that boundary before scaling. Existing driver status/pointer permission
hardening, offer expiration, and production/device smoke tests remain separate.

## Verification

- Backend TypeScript build, full ESLint, and nine focused Node tests passed.
- Two consecutive emulator runs passed 28 tests each: real server disconnect
  hooks, timestamp/ownership rules, stale-health matching, grace boundaries,
  preserved active trips, and the earlier assignment-race checks.
- Driver suite passed 81 tests, including registration-before-publication,
  heartbeats, reconnect IDs, safe disposal, retry, and go-online gating.
- Flutter analysis passed with informational notices.

Evidence: `.cache/backend-tests/driver-reliability/presence-*.log`,
`.cache/backend-tests/driver-reliability/emulators-3.log`, and
`.cache/driver-trip-sync/logs/tests-full.log` / `flutter-analyze.log`.
The harness used Node 20.20.2 and Java 23.0.2, with only demo emulator endpoints;
the production runtime remains Node 22. Scheduler cadence and device background
behavior have not been verified against deployed services.

[Firebase presence primitives](https://firebase.google.com/docs/database/flutter/offline-capabilities#managing_presence)
describe the server disconnect hooks used here.
