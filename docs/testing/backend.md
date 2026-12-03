# Backend testing

Run commands from the repository root. Tests use local dependencies and the
isolated configuration in [firebase.test.json](../../firebase.test.json).

## Tools and setup

The emulator harness requires Node **20.19+ within major 20** and Java **21+**.
The configured production Functions runtime is Node 22; passing this harness
does not establish production-runtime or deployed-service verification. Put the
selected Node and the actual JDK executable on `PATH`. The child environment
does not inherit `JAVA_HOME` or personal configuration.

Keep writable caches and temporary files inside the repository:

```sh
export npm_config_cache="$PWD/.cache/backend-tests/npm"
export TMPDIR="$PWD/.cache/backend-tests/tmp"
mkdir -p "$npm_config_cache" "$TMPDIR"
npm --prefix functions ci --ignore-scripts --no-audit --no-fund
```

Do not omit all optional packages: Firebase Admin's Firestore dependency is used
by compilation and tests. The runner checks its pinned Firebase CLI/client
versions. Emulator JARs must already exist under
`.cache/backend-tests/emulators/`, using the filenames and SHA-256 checksums in
`functions/node_modules/firebase-tools/lib/emulator/downloadableEmulatorInfo.json`.
Populate that repository-local directory with the specified binaries; the runner
rejects missing or corrupt files rather than treating setup as a passing test.

## Checks

```sh
npm --prefix functions run lint
npm --prefix functions run build
npm --prefix functions run test:fixtures
npm --prefix functions run test:guards
node --test functions/test/driver-availability.test.js \
  functions/test/driver-matching.test.js functions/test/driver-presence.test.js \
  functions/test/ride-journey.test.js functions/test/driver-registration.test.js \
  functions/test/user-initialization.test.js
node functions/scripts/run-emulator-tests.js
node functions/scripts/run-emulator-tests.js
```

Build before the helper tests: they import compiled `functions/lib` modules.
Run the emulator suite twice consecutively to verify teardown and data isolation.
The direct Node invocation uses the selected runtime rather than relying on a
globally installed Firebase CLI. Loopback ports must be available; sandbox
permission restrictions or missing prerequisites are blocked checks, not passes.

| Check | What it establishes |
| --- | --- |
| Fixtures | JSON examples in the archived v1 contract still match the committed fixture data; not conformance of current runtime behavior |
| Guards | Demo-project/endpoint enforcement, credential isolation, denial classification, and bounded subprocess cleanup |
| Helper tests | Availability, assignment, command journey, callback retries, health freshness, and grace boundaries using adapters/test doubles |
| Emulator suite | Current rules and location/work-item denials; concurrent ride reservation on independent RTDB connections; real disconnect hooks; offer reassignment and bounded search; completion recovery before history and before cleanup |

Auth, RTDB, and Firestore emulators start; the Functions emulator does not.
Auth claims in rule tests are synthetic. These tests do not establish real mobile
sign-in, FCM delivery, Cloud Scheduler execution, device background behavior, or
load capacity. Driver rules now preserve backend-owned status/pointers and deny
client approval writes. Matching requires the separate Admin-only approval record.

## Isolation and evidence

The runner uses only `demo-ulendo-rules` and fixed loopback endpoints: Auth 19099,
RTDB 19000, Firestore 18080, hub 14400, and logging 14500. It refuses conflicting
ambient project/host settings and occupied ports. Backend integration tests use
the CLI's `demo-ulendo-rules-default-rtdb` namespace; rule tests install current
rules in their own demo namespace.

Children receive an allowlisted environment, project-local npm/XDG/JVM caches,
and no inherited credentials. SDK imports in emulator tests follow endpoint
guards. The supervisor enforces a 180-second timeout and cleans up its owned
process group. Preserve these boundaries when changing the harness.

Each emulator run prints its evidence directory under
`.artifacts/backend-tests/<run-id>/`, including `harness.log` and CLI/JVM logs.
Record the command, runtime, revision/working-tree state, actual exit status,
and unresolved failures alongside local evidence. Keep individual run reports
and logs out of tracked behavior documentation. Deployment and device smoke
checks are separate from these local tests.

## Driver notification registrations

Updated drivers register each device through authenticated
`registerDriverDeviceFunction` / `unregisterDriverDeviceFunction` callables.
Firestore `driver_devices` is the sole offer-token source. Old app versions
must update to register; legacy RTDB fields are inert and cannot be created or
changed by clients (deletion remains allowed). There is no automatic backfill
or legacy dual-send.

The harness includes driver device canonical-record, ownership/session race,
conditional invalid-token cleanup and deny-all client rules tests. Focused
`driver-device-registration.test.js` and `driver-notification.test.js` helper
tests cover validation and bounded multi-device delivery without real FCM.
