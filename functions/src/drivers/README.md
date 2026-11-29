# Driver availability

- `goOnlineFunction()` sets the authenticated driver to `available`.
- `goOfflineFunction()` sets the authenticated driver to `offline`.
- Both accept no payload (or `{}`) and return `{ driverId, status }`.
- Both require Firestore `users/{uid}.role` to contain `"driver"`.
- Both reject an existing activeRideId, offered status, or busy status.
- Online requires an existing valid `location` with numeric latitude,
  longitude, and updatedAt (UTC milliseconds). Publish it from the app first.
- Availability is checked and changed in a driver-record transaction. Location,
  geohash, token, pointers, and other metadata are preserved.

Location updates remain direct frontend RTDB writes. The Flutter switch must
call these functions instead of writing status. Restricting direct status writes
in database rules remains separate work. Current rules do not yet enforce
callable-only status changes. Driver
role assignment must be controlled by trusted provisioning, not by the client.

Matching commits the driver reservation and offered ride together in a root
transaction. If going offline wins, matching skips that driver. If matching
wins, the availability command rejects the assigned driver without changing it.
See ../../../docs/driver-backend-reliability.md for verification and limits.
