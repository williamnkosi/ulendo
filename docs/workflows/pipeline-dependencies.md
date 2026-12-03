# Dependency gate and reusable log

The parent runs this gate before each agent dispatch. It is separate from feature
planning and behavioral testing. It does not require spawning another agent.

## Scope per stage

| Stage | Required prerequisites |
| --- | --- |
| Planner | Available named agent, readable assigned inputs, architecture and relevant source; writable project-local spec destination. No build SDK unless its assignment actually needs one. |
| Firebase coder | Applicable spec/handoffs, project-required Node/npm, installed packages matching the lockfile, required lint/compiler tools, writable assigned paths and Git metadata for commits. For assigned emulator checks, also verify the harness's runtime constraints, Firebase CLI, Java, required emulator artifacts and local execution permissions. |
| Flutter coder | Applicable specs/handoffs, required Flutter/Dart SDKs, resolved workspace packages and generated inputs, writable assigned paths and Git metadata. Platform toolchains/devices are required only for assigned platform builds or device checks. |
| Tester | Applicable specs/changes, runtimes, packages, fixtures and services needed by its exact test commands, test-output and Git permissions when adding tests; emulator/device prerequisites when assigned. |
| Reviewer | Required reports, original Git base and readable complete diff/source. Add execution dependencies only for targeted reruns actually assigned. |

Use checked-out manifests, lockfiles, toolchain pins and test harness requirements
as the source of truth. Do not copy old runtime numbers from historical reports.
Conflicting constraints block affected commands until reconciled; do not silently
substitute another runtime or treat diagnostic execution as acceptance.

## Cache format and reuse

Check Context7 tool availability for dependency-related assignments. Follow
AGENTS.md's documentation lookup rule and pass applicable findings downstream.
Record missing access and verified official/source fallbacks in the stage input;
unresolved API assumptions block affected work.

Maintain one JSON object at `.cache/pipeline-dependencies.json`, with
`schema_version: 1` and an `entries` object keyed by prerequisite and scope (for
example `functions/node` or `flutter/workspace-packages`). Create it on the first
real gate. Never seed successful checks from assumptions.

Each entry records:

- Required capability and owning scope; `passed`, `blocked`, `failed` or `unknown`.
- Actual UTC observation time, command/probe, cwd, exit status and concise outcome.
- Resolved executable path and version, applicable manifest/lockfile/config content
  digests, and relevant installation identity (package installation, SDK or emulator
  artifact path and existence/state). Record only non-secret environment selectors.
- Execution context: sandbox/network policy and relevant project/output/Git write
  permissions, plus any expiry or revalidation condition.
- Blocker and next action, or None. Keep only the latest observation per key;
  preserve the original observation time when reusing it.

Before reuse, compare the relevant fingerprints and confirm required executables,
installations and artifacts still exist. An unchanged Git commit is insufficient.
Reuse expensive successful setup probes only when these inputs and execution
context match. Inspect package-manager installation metadata when validating that
installed dependencies match the lockfile; a lockfile alone proves no installation.
Missing or unclear evidence requires a fresh scoped probe.

Recheck when requirements, executable resolution, SDK/packages, configuration or
permissions change, installations disappear, or an observed failure contradicts
the cache. Always freshly check transient requirements such as service readiness,
ports and connected devices immediately before commands that need them. Cached
permission evidence is not authorization and does not bypass approval controls.
Use non-destructive probes; create temporary probe files only inside the project
and remove them. Never log credentials or require writes outside the project.

Reuse blocked results too: do not retry the same failing command without evidence
of a relevant change. Report what needs resolving. Installation/download actions
must respect current permissions; do not dispatch the stage while waiting for them.

## Dispatch and recovery

Local emulator execution has standing user authorization for an unsandboxed
execution request under AGENTS.md. Request that context on the first applicable
probe/test command, including required scoped port/process checks. A sandboxed
probe cannot certify readiness for a different execution context. Managed approval
still applies: a denied request is a blocker, not permission to bypass controls.
When parent execution is necessary, record it as parent-executed evidence rather
than claiming the specialist ran the command.

Record the role's gate result and applicable cache keys in its checkpoint and
stage input. If required prerequisites are unresolved, mark the stage blocked
before dispatch, record the reason in telemetry, and report it. Once resolved,
update only affected entries and resume that stage; never restart the planner
solely because setup failed. Update inputs when a stage changes dependencies.

The log establishes setup readiness, not passing tests. Existing verification
evidence rules still govern lint, build, behavioral checks and required repeated
emulator runs. Unexpected runtime failures remain possible and must update the log.
Accepted-task cleanup deletes run artifacts but retains this single dependency
file. Remove obsolete keys when their scope or prerequisites no longer exist;
do not accumulate snapshots, archives or per-task dependency histories.
