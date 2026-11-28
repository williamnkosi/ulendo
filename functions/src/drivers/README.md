# Driver availability

- `goOnlineFunction()` sets the authenticated driver to `available`.
- `goOfflineFunction()` sets the authenticated driver to `offline`.
- Both accept no payload (or `{}`) and return `{ driverId, status }`.
- Both require Firestore `users/{uid}.role` to contain `"driver"`.
- Both reject an existing activeRideId, offered status, or busy status.
- Online requires an existing valid `location` with numeric latitude,
  longitude, and updatedAt (UTC milliseconds). Publish it from the app first.
- Only status is written. Location, geohash, token, and pointers are preserved.

Location updates remain direct frontend RTDB writes. The Flutter switch must
call these functions instead of writing status. Updating the Flutter apps and
restricting status writes in database rules are still separate integration
tasks. Current rules do not yet enforce callable-only status changes. Driver
role assignment must be controlled by trusted provisioning, not by the client.

These commands follow the current happy-path backend: checks and writes are
sequential and do not provide concurrent matching/availability guarantees.
