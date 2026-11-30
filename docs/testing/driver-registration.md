# Driver registration verification

Branch: `ULENDO-19/auth-refine`. See [enrollment contracts](../driver-approval.md).

## Local checks

| Check | Working directory | Result | Evidence |
| --- | --- | --- | --- |
| `npm run lint` | `functions` | Exit 0 | `.artifacts/auth-registration/backend-lint.log` |
| `npm run build` | `functions` | Exit 0 | `.artifacts/auth-registration/backend-build.log` |
| `node --test test/driver-enrollment.test.js test/driver-registration.test.js test/user-initialization.test.js` | `functions` | Exit 0; 8 passed | `.artifacts/auth-registration/backend-tests.log` |
| Targeted Dart analysis (registration, auth repository, router and tests) | `apps/driver_app` | Exit 0; no errors, 7 informational style notices | `.artifacts/auth-registration/driver-analysis.log` |
| Targeted Flutter tests (registration and auth repository) | `apps/driver_app` | Blocked before execution by tool filesystem access | `.artifacts/auth-registration/driver-tests.log` |

Backend checks ran on available Node 20.20.2; the configured deployment runtime
is Node 22. Verification on Node 22 and against Firebase emulators is outstanding.
Tests use injected database doubles; they do not prove deployed transaction or
rule behavior. No Firebase deployment or device smoke test was performed.
All paths above are relative to the repository root. Logs are ignored locally.

## Required deployment and device checks

Deploy the changed Auth trigger and all three enrollment callables together
before running the updated client:

```sh
firebase deploy --project ulendo-dev --only functions:onUserCreatedFunction,functions:registerDriverFunction,functions:getDriverEnrollmentFunction,functions:saveDriverEnrollmentDraftFunction
```

Run `flutter test test/account/driver_registration_test.dart test/services/driver_auth_repository_test.dart`
from the driver app using a writable Flutter installation.

- Fresh signup creates only the neutral profile and opens Personal details.
- Invalid phone/year and missing fields prevent continuation/submission.
- Enter personal and vehicle details; review and edit without premature enrollment.
- After “Progress saved”, kill and reopen the app; restore the correct step and fields.
- Confirm submission; check Firestore role/approval, enrollment completion and year,
  plus RTDB identification and `driver_approvals/<uid> == true`.
- Simulate a partial backend failure; retain session and entries, retry successfully.
- Denied enrollment never starts the driver shell, permissions or notifications.
- Test sign-out during unfinished setup and account switching; no draft crosses UIDs.
- Test completed-driver sign-out cleanup and assigned-ride sign-out restrictions.
- Existing drivers without the new completion marker complete setup once; an active
  assignment remains recoverable even before completing that migration.
- Rider signup remains neutral and an existing rider role survives driver enrollment.
