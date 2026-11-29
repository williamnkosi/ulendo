# Happy-path ride backend

File suffixes identify entry points: `_callable.ts` receives app commands,
`_trigger.ts` handles Firebase events, and `_helper.ts` is internal code.
Only exports in `src/index.ts` are deployed functions.

## App contract

- `requestRideFunction`: `{ pickup, dropoff }`, each containing numeric
  `latitude`, `longitude`, and a nonempty `address`. Returns `{ rideId, status }`.
- `acceptRideFunction`, `arriveAtPickupFunction`, `startRideFunction`, and
  `completeRideFunction`: `{ rideId }`, returning `{ rideId, status }`.
- All commands require authentication. Only the assigned driver can advance
  an existing ride. The rider identity comes from authentication.

Ride sequence: requested → offered → accepted → arrived → in_progress → completed.
Driver sequence: available → offered → busy → available.

RTDB stores `active_rides/{rideId}`, `riderState/{uid}/activeRideId`, and
`drivers/{uid}`. Driver matching expects `status: "available"`, no active ride,
and `location: { latitude, longitude, updatedAt }`. It selects the closest
available driver, without a distance limit; if none exist, the ride remains
requested. Candidate eligibility is rechecked inside the assignment transaction;
if the nearest driver becomes unavailable, another eligible candidate is chosen.
There is no automatic rematching after an offer has been committed.

An available candidate also needs a live `driver_presence/{uid}/connections`
entry with a heartbeat no older than 45 seconds and a location updated within
45 seconds. These checks run inside the same assignment transaction. Status
alone does not establish connection health.

Completion saves Firestore `rides/{rideId}` with numeric UTC millisecond times,
then removes the live ride and both pointers and makes the driver available.
Completion returns the completed status; clients must use the cleared pointer
or Firestore history because the live completed record is removed.

## Integration still required

### Driver identification

Drivers enter their display name, vehicle make/model/colour and number plate in
Driver app → Account → Driver and vehicle details. The source record is RTDB
`drivers/{uid}/identification`: `{ name, vehicleMake, vehicleModel, vehicleColor,
plate }`. These values are driver-supplied, not operator-verified. Owners can
edit their own record; riders cannot read the source profile.

Going online and matching require complete identification. Existing drivers must
save these details before receiving new offers after this backend update. Names
are limited to 100 characters, vehicle fields to 50 each, and plates to 20.

The assignment transaction allowlists these fields into
`active_rides/{rideId}/driverDetails` with the backend-selected `driverId`.
No phone, email or other profile data is copied. This snapshot remains fixed for
the trip and is preserved in completed history. The rider displays it after
acceptance; old trips or invalid optional snapshots show an unavailable message
without interrupting tracking. Deploy updated rules, backend and both apps
together. No deployment is performed by this source change.

The Flutter apps must use the contract above. Old
`lat`/`lng`, `userId`, rider-keyed rides, and legacy status values are unsupported
by these commands. Driver online/offline now have callable functions; location
remains a direct app write. See ../drivers/README.md for the availability API.
Rules must grant participant reads and restrict lifecycle/pointer writes to the
backend. Do not deploy as an isolated upgrade to the existing apps.

The former `findAvailableDriverFunction` and `onRideCompletedFunction` triggers
are no longer exported; remove those deployed triggers during coordinated
deployment so they cannot process the new schema. Matching and archiving now
run directly inside request and completion. No deployed resources were changed
by this source refactor.

Matching now uses an RTDB root transaction to commit driver and ride changes
together, preventing two rides from claiming one driver or overwriting an
offline command. Notifications are sent only after the winning commit. Other
lifecycle commands and rider request creation are not made transactional by
this change. Cancellation, offer expiry, and payments remain
outside this scope. See the [current driver guide](../../../docs/current/driver.md).

## Verification

From `functions/`, run `npm run build`, `npm run lint`, and
`node --test test/ride-journey.test.js`. The journey test mocks database and
messaging adapters; it covers the full sequence, closest-driver selection,
zero coordinates, no-driver behavior, authentication, ownership, invalid input,
and invalid transitions. It does not verify emulator rules or real services.
