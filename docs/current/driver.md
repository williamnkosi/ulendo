# Driver app and backend flow

This guide describes the implemented driver flow. For component boundaries, see
[architecture.md](../../architecture.md). For backend checks, see the
[testing guide](../testing/backend.md).

## Trip flow and recovery

After authentication and required permissions, the app follows the driver's
backend availability and active assignment. Startup shows “Synchronizing your
trip…” rather than assuming the driver is offline.

| Backend state | Driver screen |
| --- | --- |
| Offline, no assignment | Offline screen |
| Available, no assignment | Online location map |
| Offered | Ride offer details |
| Accepted | Route to pickup |
| Arrived | Passenger-waiting screen |
| In progress | Route to destination |
| Completed | Completed summary |

Restart and reconnect restore the current assignment without requiring FCM or
another go-online command. Reassignment replaces the previous listener; clearing
the assignment removes its controls. Late route, history, and callable results
cannot restore an older trip. Missing/malformed records and stream failures show
a synchronization retry. Trip action progress and errors are separate from
the confirmed trip phase: submitting, awaiting confirmation, and failure feedback
appear inline while the offer, route, or waiting screen stays visible. Feedback
survives location updates and clears when the trip changes phase or assignment.
An error can be dismissed without resetting the trip. Backend reconciliation
before retrying an uncertain action remains unfinished work.

The completion callable archives the ride in Firestore before removing live
records and pointers. When a known in-progress assignment disappears, the app
checks server history before showing completion. Missing data alone never proves
a successful trip. A cold start without an assignment restores availability,
rather than opening an arbitrary historical trip. A GPS failure keeps the known
trip visible with a waiting-for-location message.

## Availability and matching

The toggle shows “Going online…” or “Going offline…” with an animated spinner,
and blocks repeated taps until backend confirmation. Failures clear loading
while retaining acknowledged availability. Going online awaits presence
registration and an initial location upload before calling the backend.

Availability callables require authentication and a driver role in the Firestore
profile; going online also requires server-controlled approval. Driver signup
and sign-in automatically enroll accounts unless access has been revoked; see
[driver approval](../driver-approval.md). Clients cannot edit authority fields,
driver status, or assignment pointers. Callables reject an active assignment,
offered status, or busy status, and
preserve location, tokens, and other driver metadata. Availability changes use a
driver-record transaction. Matching commits the offer and driver reservation
together, rechecking candidate eligibility inside that transaction:

- If offline wins, matching skips that driver and can select another candidate.
- If assignment wins, offline is rejected without overwriting the offer.
- Two rides cannot reserve the same driver. Notification failure cannot undo
  the committed assignment; FCM is a delivery hint rather than the source of truth.
- Concurrent requests from one rider reserve one ride atomically. Retries with
  the same route return the active ride ID; a different route is rejected.
- Eligible drivers must be within 5 km of pickup. A search lasts 120 seconds
  and offers at most three distinct drivers; offers last 20 seconds. Declining
  or expiring an offer resumes that search while preserving the rider's slot,
  unless its deadline or offer budget has been reached.
- New requests and newly available drivers trigger matching. A minute-based
  sweep expires offers/searches and retries pending searches, so release after
  an offer deadline can lag by up to a scheduler interval. Late acceptance is
  rejected immediately. No driver is offered the same search twice.

Completion first records an immutable, server-only RTDB work item, then creates
Firestore history and conditionally releases matching participant pointers.
A database trigger and the minute-based sweep retry interrupted work without
requiring a phone to retry. Original completion timestamps are retained and old
work cannot clear newer assignments. Failed recovery is logged and retained for
retry; a conflicting live record needs operator investigation.

Raw driver locations are owner-only. Riders read the assigned driver's live
position through their authorized active ride, not another driver's record.

With the current separate driver/ride trees, assignment and health cleanup
transact at the RTDB root. Unrelated writes and heartbeat traffic can cause
retries. This is not a capacity guarantee; a smaller shared state boundary and
contention measurements are needed before scaling.

## Connection health

Connection health is separate from availability. The authenticated driver shell
publishes `driver_presence/{uid}` with `lastSeenAt` and per-connection
`connectedAt`/`heartbeatAt` timestamps. The app arms server disconnect cleanup
before publishing a connection. Each reconnect gets a new ID; removing an older
connection does not remove a newer one or another device's connection.

| Setting | Behavior |
| --- | --- |
| Heartbeat | Firebase server timestamp every 15 seconds, independent of GPS and availability |
| Matching freshness | At least one connection heartbeat and a driver location within 45 seconds; up to 5 seconds of future clock skew tolerated |
| Explicit disconnect | Server hook removes that connection and timestamps last-seen; it is immediately excluded once Firebase detects the disconnect |
| Offline grace | 60 seconds after explicit disconnect; a suspended open connection first exhausts its 45-second heartbeat window |
| Cleanup cadence | Every minute; status changes on the next run after grace, potentially up to another minute later |

A healthy second connection keeps the driver eligible if location is fresh.
Cleanup rechecks health and assignment atomically, marks only available,
unassigned drivers offline, and never clears offered/busy drivers or active trips.
Reconnection before grace ends preserves availability. After automatic offline,
the driver must choose to go online again. Missing/malformed legacy presence is
immediately ineligible and can be marked offline by the next sweep.

Presence rules restrict access to the owner, require server-time timestamps,
keep connection creation time immutable, and prevent a heartbeat from recreating
a removed connection. Heartbeats stop on disposal; failed cleanup/auth loss is
bounded by freshness expiry. Mobile background execution and network failure
detection are platform-dependent; this does not promise immediate detection or
continuous background GPS.

## Rollout and smoke checks

Release presence rules and an upgraded driver app before enabling stricter
matching and scheduled cleanup. Older apps do not publish the required presence.
The scheduled function creates a Cloud Scheduler job when deployed; local helper
tests do not establish deployed scheduler delivery. Check deployed versions
separately from source and emulator verification.

On devices, restart while available, accepted, arrived, and in progress; verify
the same trip and phase restore. Disconnect/reconnect before and after grace,
including during an active trip. Test multiple connections, GPS loss, assignment
removal/replacement, and completion with saved history. Confirm a disconnected
unassigned driver stops receiving new offers and later becomes offline.

## Remaining limitations

Real fares/payment arrangements, ratings, and verified background GPS remain
incomplete. Root transaction contention, unbounded terminal-record retention,
and production load limits still need measurement and a separate scaling and
retention design. Recovery/retry scans process at most 50 records per invocation;
monitor repeated failures and backlog age. The current bounded pilot design does
not establish production capacity. Deployment, Scheduler/trigger execution, FCM,
and real-device behavior require separate smoke tests.

Request deduplication covers the currently active trip. There is no durable
client request key that distinguishes a delayed retry after a terminal trip from
an intentional new trip on the same route; a versioned request-ID contract remains
future work. The rider restores its active pointer after an interrupted request.

Entry points: [driver BLoC](../../apps/driver_app/lib/rides/bloc/ride_management_bloc.dart),
[presence publisher](../../apps/driver_app/lib/services/driver_presence_service.dart),
[matching](../../functions/src/rides/matching_helper.ts), and
[health cleanup](../../functions/src/drivers/connection_health_helper.ts).
