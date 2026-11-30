# Driver signup approval

Driver signup automatically grants the driver role and approval through the
authenticated backend callable `registerDriverFunction`. The driver app waits
for enrollment before exposing the authenticated session. Sign-in also resumes
enrollment after an interrupted signup. Rider signup does not call this endpoint
and remains unchanged. This is open enrollment: any authenticated account can
request driver enrollment; approval is not evidence of manual identity review.

The callable initializes or updates the profile and then grants RTDB authority.
Retries preserve profile edits and cannot override a revoked profile or an
explicit RTDB `false` revocation marker. If either write fails, the app reports
failure and signs out; the next sign-in retries enrollment.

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
Deploy `registerDriverFunction` before releasing the updated driver app.
Existing driver-app accounts enroll on their next sign-in unless revoked.
Previously client-written roles alone are not evidence of approval. Check
existing profiles have the four editable string fields (`firstName`, `lastName`,
`phoneNumber`, `profileImageUrl`); repair malformed legacy profiles through Admin.
Profile creation is performed by the Auth trigger; client creation/deletion is
denied. Client edits are limited to those four bounded string fields.

Driver clients may edit location, identification, geohash and notification-token
fields. Whole-record transactions must preserve `status` and `activeRideId`;
unknown fields and full-record deletion are denied. Token cleanup can continue
to use its existing conditional whole-record transaction.
