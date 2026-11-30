# MVP launch checklist

Recorded on 2026-11-29. These items remain open after the driver reliability
work. Track completion here as each item is addressed; the existing automated
checks do not establish launch readiness or locked-screen tracking reliability.

## Open launch items

- [ ] **Verify offer-expiry cleanup timing for the pilot.**
  Offers have a 20-second acceptance deadline, while scheduled cleanup runs
  once per minute. Expired offers must remain unacceptable, but releasing the
  driver and trying another driver can lag behind the displayed deadline.
  Verify the actual delay and make the UI consistent with it. Record whether
  the pilot accepts this limitation; tighter scheduling can follow later.

- [ ] **Deploy and verify backend ride recovery and matching changes.**
  Implemented locally: atomic rider reservation, same-route active-request
  retries, durable completion work with trigger/scheduled recovery, owner-only
  raw driver locations, a 5 km pickup radius, and retrying searches with at most
  three distinct offers over 120 seconds. A decline or expired offer resumes
  searching until the bound is reached. Deploy the new matching/completion
  triggers and updated scheduled sweep along with the rules. Confirm actual
  trigger delivery, scheduler operation, recovery alerts, and both app flows.
  Monitor recovery backlog age; repeated failures need operator attention.

- [ ] **Define scaling, retention, and delayed-request retry policy.**
  Root-level assignment/recovery transactions still contend with unrelated
  writes. Measure pilot load and choose a smaller shared state boundary before
  scaling; do not infer capacity from correctness tests. Terminal RTDB records
  are retained, so agree on retention and archival before automated deletion.
  Active requests are deduplicated, but retries after a trip has ended need a
  durable client request-ID contract to distinguish them from a new request.
  Treat this retry protection separately from the later scaling redesign:
  before unattended use, verify that a delayed retry cannot accidentally book
  another ride after the original trip ends.

- [ ] **Remove placeholder fare, distance, duration, and earnings figures.**
  The driver offer currently displays `8.2 km`, `15 mins`, and `KES 450` in
  [ride_details_page.dart](../../apps/driver_app/lib/rides/ride_details_page.dart).
  Completion displays `KES 0` earnings in
  [ride_completed_screen.dart](../../apps/driver_app/lib/home/widgets/ride_completed_screen.dart).
  Show real values where available; otherwise hide the fields. Do not build an
  earnings dashboard for this MVP.

- [ ] **Enforce approved-driver eligibility on the backend.**
  Implemented locally: protected profile fields, backend-owned driver lifecycle
  state, and server-controlled approval checks for going online and matching.
  Current signup policy automatically grants the driver role and approval
  through backend enrollment; manual review is not required. Deploy and verify
  that direct availability/assignment writes cannot bypass eligibility, revoked
  drivers cannot self-enroll again, and driver signup completes with both role
  and approval before closing this item.

- [ ] **Define and display the MVP fare and payment arrangement.**
  Deferred rider work: the trip screen currently displays neither a fare nor a
  supported payment method. The ride request and ride model also do not record
  the payment method.

  Before implementation, agree on the single supported payment method, fare
  calculation and currency, whether the displayed amount is an estimate or a
  fixed fare, and when/how the rider pays. No method or pricing policy is
  selected by this document.

  Minimum implementation: show a clear fare and payment arrangement before the
  rider confirms a request, retain the agreed method and relevant fare data in
  the backend ride contract, and display them on the rider trip screen. Enforce
  the supported method on the backend. Clearly distinguish an estimate from a
  final amount; do not use placeholder prices or imply payment was collected
  without confirmation. Show the final amount at completion when available.

  Verify that the request, restored active ride, and completed ride show
  consistent fare/payment details, and that unsupported methods are rejected.
  Additional payment methods, receipts, refunds, and disputes remain out of
  scope unless separately agreed.

- [ ] **Deploy the new backend changes and smoke-test both apps together.**
  Deploy the required functions, rules, indexes, and scheduled cleanup to the
  intended environment. Verify an approved driver can receive, accept, arrive,
  start, and complete a rider's request. Also check cancellation, decline,
  expiry, interrupted responses and retries, restart recovery, offline/sign-out
  behavior, notification cleanup, and permission/tracking recovery. Record the
  deployed revision, environment, devices, results, and unresolved failures
  before closing this item. Repository commits alone do not prove deployment.

## Deferred rider permission functionality

Recorded on 2026-11-30 for ULENDO-20. Permission explanations and requests are
implemented; the following functionality remains open for later work.

- [ ] **Use rider device GPS to help select pickup.**
  The rider app can request location access, but does not currently read device
  GPS to populate pickup. Riders enter pickup and destination manually. The ride
  map uses saved trip locations and the driver's position, so rider GPS is not
  required to follow a ride. Add an explicit “Use my current location” action,
  with permission rationale and handling for denied access, disabled location
  services, and failed lookups. Preserve manual entry. Revisit requesting
  location during setup while no device-location feature consumes it.

- [ ] **Register rider devices for push notifications.**
  The rider app can request notification access, but does not yet register the
  rider's device with the backend for push alerts. Granting permission alone
  does not deliver driver-arrival notifications. Add authenticated device-token
  registration, token-refresh handling, account-switch/sign-out cleanup, and
  backend delivery for the intended ride events. Verify delivery and navigation
  on supported phones in foreground, background, and terminated states; preserve
  in-app ride progress when notification access is denied.

## Deferred driver onboarding work

- [ ] **Driver email verification — deferred until after MVP.**
  Send an email verification link after account creation and let the driver
  return to the app to refresh verification status. Include resend and
  change-email options, with clear handling for expired or invalid links.
  Email verification is not an MVP signup or launch requirement. Decide when
  verification should gate access before implementing enforcement.

- [ ] **Manual driver review and approval — deferred until after MVP.**
  MVP policy: automatically approve drivers through `registerDriverFunction`
  after reviewed registration details are submitted, updating both Firestore
  profile metadata and RTDB driver authority. No admin review or pending-approval
  wait is required for
  ordinary MVP enrollment. Explicit access revocations remain enforced.

  Current policy grants approval and the driver role automatically on driver
  registration submission. If manual review is introduced later, a driver must be told
  what approval requires before going online or receiving rides. Present the requirements, steps to complete them, and how
  to submit information or contact the reviewing operator. Agree on the exact
  identity, vehicle, and document requirements before implementation; this item
  does not select a verification policy or require automated document uploads.

  Show pending approval after signup, distinguish missing requirements from an
  application awaiting review, and explain the next step if approval is refused
  or revoked. Keep requirements and approval status accessible from Account.
  Approval must remain server-controlled; signup must not grant eligibility.
  The current automatic enrollment and operator override process is documented in
  [driver-approval.md](../driver-approval.md).

  Verify that a new driver sees the requirements and next steps, remains unable
  to go online while unapproved, and can proceed after operator approval.
  Preserve onboarding and approval state across app restarts.

## Deferred device verification

This verification remains outstanding, not evidence that background operation
works. Complete it before launch if normal use includes locked screens or
background operation. A supervised foreground-only demo must explicitly retain
that restriction.

- [ ] **Verify active-trip tracking on real phones with the screen locked and
  the app in the background.**
  Tracking code exists, but reliable background operation has not been
  confirmed. On each supported Android/iOS platform, verify that the rider
  continues receiving fresh driver locations during an active trip in both
  conditions. Check recovery after returning to the app. Record device and OS,
  permission settings, test duration, update gaps, and results. Address any
  platform configuration or implementation gaps the tests reveal before marking
  background tracking complete. Automated tests do not close this item.

## Reliability work already addressed in code

- ULENDO-18: released driver offers no longer require reading the rider's
  continuing search. Drivers recover availability and can receive another offer;
  late decline replies cannot replace a newer offer. Commit `eec879f`.
- ULENDO-18: missing rider snapshots expose outcome retry instead of indefinite
  loading, retain the ride identity, and recover live or completed trips after
  retry. Commit `797abbb`.
  Verification: 122 driver tests and 135 rider tests passed. Rider analysis
  reported 16 informational findings; driver analysis reported 46 informational
  findings, with no warnings or errors. Logs: `.cache/driver-trip-sync/ulendo18-tests-final.log`,
  `.cache/driver-trip-sync/ulendo18-analyze.log`,
  `.cache/rider-search-timeout/ulendo18-tests.log`, and
  `.cache/rider-search-timeout/ulendo18-analyze.log`.
- Active-trip recovery, synchronization, rider cancellation, and offer expiry.
- Trip action loading, repeated-tap protection, safe retries, and duplicate
  transition protection; route failures do not block trip actions.
- Backend decline, offline/sign-out guards, stale-offer cleanup, and notification
  registration cleanup.
- Working Settings controls, permission rechecks on return, visible tracking
  failures, and retention of confirmed trip controls during connection loss.

These implementation results remain subject to the deployment and device checks
above. Deferred features remain deferred: automated onboarding/document uploads,
ratings, earnings dashboards, in-app chat, advanced navigation, receipts, and
disputes.
