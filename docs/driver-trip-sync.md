# Driver trip synchronization (ULENDO-15)

The driver app restores availability and the active trip from Firebase, without
requiring a push notification or another go-online command. Live snapshots own
the displayed phase; callable responses cannot overwrite newer assignments.

The driver-session repository joins the driver's status/pointer with its trip,
replaces old subscriptions on assignment changes, and resubscribes on reconnect.
Missing/malformed records and read errors show a synchronization retry screen.
Assignment removal clears trip controls; only participant-validated, server-read
Firestore history confirms completion. A cold start with no assignment restores
availability rather than reopening an arbitrary historical trip.

The availability toggle shows animated progress with “Going online…” or
“Going offline…” and disables repeated taps until the backend confirms the
change. Failed requests exit loading and retain the acknowledged status.

The existing shared `ActiveTrip` model validates ride data. Firebase schema,
rules, functions, and rider behavior are unchanged. The backend currently has no
cancellation or expiration status; this change handles removal/reassignment and
does not introduce cancellation/decline commands.

## Generated code

Following the repository's generated-file convention, Freezed output is ignored.
After resolving workspace dependencies, generate the driver's states/events:

```sh
cd apps/driver_app
dart run build_runner build --build-filter='lib/rides/bloc/ride_management_bloc.freezed.dart'
```

## Verification

The complete driver suite passed 76 tests. Coverage includes startup phases,
reconnect, assignment replacement/removal, malformed/foreign records, history
validation, delayed route/history/callable responses, and synchronization UI.
The obsolete counter-template widget test was replaced with driver UI checks;
location-test doubles now provide the reference paths used by existing logging.
Logs are under `.cache/driver-trip-sync/logs/`.

Device/Firebase smoke testing remains to be done:

1. Restart the driver app while available, accepted, arrived, and in progress;
   verify its availability and trip phase resume without another command.
2. Disconnect/reconnect during a trip; verify controls recover to the latest phase.
3. Clear or replace an assignment; verify the previous offer/route disappears.
4. Complete a trip; verify the archived summary and return to availability.

Background GPS reliability, permission recovery, full action-error UX, and real
decline/cancellation are separate roadmap stages.
