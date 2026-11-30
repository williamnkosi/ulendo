# Driver signup approval

Firebase signup creates a signed-in account and a shared, neutral profile. The
Auth trigger sets no driver approval status and grants no role. Driver signup,
sign-in and restored sessions enter the registration gate before driver services.
An incomplete account enters Personal details, Driver and vehicle details, and
Review and submit. Names, phone, make, model, year, colour and plate are required.
The driver can edit before confirming, retry failures, or sign out.

Only submission calls `registerDriverFunction`. It validates the fields, saves
personal details, merges the driver role without dropping other roles, sets
automatic MVP approval, saves RTDB identification, grants RTDB driver authority,
and marks registration complete last. The databases cannot share a transaction:
partial failures remain incomplete and repeating submission repairs the writes.
No manual approval is required. Revoked/rejected accounts and explicit RTDB
`false` revocations remain blocked. Approval is not manual identity review.

`getDriverEnrollmentFunction` returns saved fields, current step, enrollment
readiness and active-ride recovery status. Both approval records and completion
are required for the normal Home route. Assigned rides remain recoverable.
`saveDriverEnrollmentDraftFunction` stores bounded, account-scoped partial fields
and step in Admin-only Firestore `driver_enrollments/{uid}`. The form autosaves
after 350 ms without typing and displays confirmation or failure. Only confirmed
server saves survive a process kill; offline edits remain in memory until saved.
Draft writes cannot overwrite completed enrollment. No passwords are stored.
All three requests include `accountUid`, which must match the authenticated UID
to prevent a delayed draft from being written under a switched account.

Callable contracts:
- Get: `{ accountUid }`.
- Save draft: `{ accountUid, fields, step }` (step 0–2).
- Submit: `{ accountUid, fields }`; all eight form fields are strings.
  Year must be between 1900 and next year. Unknown field names are rejected.
- Submit success: `{ enrolled: true }`. Failures keep the session and form.

The vehicle year is saved in the enrollment record; existing RTDB identification
and ride snapshot contracts remain unchanged. Existing drivers without a completed
registration are asked to complete setup (including year); active rides bypass
this gate. Rider setup and rider data contracts are unchanged.

Firestore profile roles are protected metadata; the Admin-only RTDB record
`driver_approvals/{uid} = true` is the matching authority. Going online requires
both the driver role and that authority. Matching checks authority within its
assignment transaction, including when a formerly approved driver remains available.
Revocation prevents new matches; it does not cancel a trip already assigned.

For operator overrides, run from `functions/` on a trusted operator machine
with Application Default Credentials:

```sh
node scripts/set-driver-approval.js PROJECT_ID DATABASE_URL USER_UID approve
node scripts/set-driver-approval.js PROJECT_ID DATABASE_URL USER_UID revoke
```

Pass the intended project and its exact RTDB URL explicitly. The script verifies
the Auth account and existing profile, sets RTDB authority to `false` first, updates
protected profile metadata, then grants authority only on approval. A partial
failure leaves the driver ineligible; fix the error and rerun. Serialize operator
decisions for the same driver. Never bundle these credentials with an app.

Deploy the Functions changes and both rule files together in a controlled release.
Deploy `onUserCreatedFunction`, `registerDriverFunction`,
`getDriverEnrollmentFunction` and `saveDriverEnrollmentDraftFunction` before
testing the updated driver app. This changes the registration request contract;
old driver clients that submit an empty enrollment payload must be updated.
Previously client-written roles alone are not evidence of approval. Check
existing profiles have the four editable string fields (`firstName`, `lastName`,
`phoneNumber`, `profileImageUrl`); repair malformed legacy profiles through Admin.
Profile creation is performed by the Auth trigger; client creation/deletion is
denied. Client edits are limited to those four bounded string fields.

Driver clients may edit location, identification, geohash and notification-token
fields. Whole-record transactions must preserve `status` and `activeRideId`;
unknown fields and full-record deletion are denied. Token cleanup can continue
to use its existing conditional whole-record transaction.
