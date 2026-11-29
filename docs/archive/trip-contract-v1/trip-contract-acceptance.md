# Trip contract v1 acceptance matrix

> Archived design target and decision evidence. This is not documentation of
> the current implementation or its runtime test results. Original decisions and
> examples are preserved; the contract examples remain fixture-test inputs.
> Start with [current documentation](../../README.md) for implemented behavior.

This is durable future acceptance work for the [normative contract](trip-contract-v1.md) and [approved decisions](trip-contract-decisions.md). Policies P01–P11/R01–R15/O01–O06 are user-approved with names/coverage deferred as pilot blockers. Implementation and pilot activation are not authorized.

Publication base cb660ca615e9bb04a47cde77de0252bac72b2023; original contract lineage dc0dd83662244ed543eeb5173451c154cdc8cf16. Cases consolidate the original lifecycle matrix and C01–C03 focused reviews. Those document reviews found no blocking wire gaps; their future executable scenarios are not runtime passes. This C04 whole-contract review is separate.

## Evidence and execution status

Every scenario below is **not executed** as a runtime test. Preserved JSON examples in the contract are conformance fixtures, not server executions. Fixture parsing and documentation inspection establish syntax/policy consistency only. Code, rules, emulator, device and load behavior remain unverified. C04 policy acceptance is not final pipeline-output acceptance; no whole-task human acceptance is recorded here.

Future execution categories:

| Layer | Owning path / future check |
| --- | --- |
| Backend/concurrency/clock/archive | functions test infrastructure supplied by F01, configured Auth/RTDB/Firestore/Functions emulators; no configured Functions test script claimed today |
| Rules/privacy | Root RTDB/Firestore rules emulator suites, including parent/list/delete and unrelated-account denials |
| Shared models | packages/ulendo_models/test; dart test; exact TypeScript/Dart JSON comparison |
| Shared transport/state | packages/ulendo_core/test; affected Flutter analyze/test; restart/retry/context/publisher/page fences |
| App business logic/widgets | apps/rider_app/test and apps/driver_app/test; affected flutter analyze and flutter test, bloc_test for changed workflows |
| Backend static checks | functions: Node.js 20, npm run lint and npm run build when implementation changes |
| Capacity/devices/release | F02 measured root/presence/lifecycle workload and admission limits; supported-device smoke, operations/retention rehearsal, staging cutover/rollback and explicit activation gate |

## Requirement trace

Each criterion points to final contract evidence and the future scenario group below. Historical task-scope notes are superseded by this final policy-approved publication; no criterion is used to claim runtime implementation.

| Criterion | Required acceptance outcome | Contract evidence / future cases | Runtime status |
| --- | --- | --- | --- |
| C01-A1 | Exact rider/driver restore requests and responses, role echo, missing/invalid role failures, idle state and role-safe terminal fields; both specialists agree | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C01-A2 | Same UID can log into both apps without ambiguous assignment; one opposite-role business occupancy prevents the other atomically, with stable failure/reconciliation behavior | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C01-A3 | Request versus dispatch and duplicate/multi-device commands have serial outcomes; receipt-first replay never reacquires a slot or destroys a newer resource | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C01-A4 | Self candidate filtering, claim and accept guards prevent riderId == driverId; unrelated accounts and eligibility/profile manipulation remain denied | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C01-A5 | Online-but-rider-active is not matchable; restoration and availability agree; reserving/offline/revoked assignment remains observable without auto-release | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C01-A6 | Reserved driver restores offer only; accepted driver restores trip; rider restores rider trip only; explicit safe outcome for dangling/corrupt pointers | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C01-A7 | Successive rider-role and driver-role terminal records/history remain distinct; same-role new active state wins over lastTerminal; offered-only drivers receive no participant history | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C01-A8 | Shared client contract scopes pending metadata/cache/listeners to uid/role, rejects stale role responses and notifications, preserves exact persisted command IDs/fingerprints | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C01-A9 | Immutable IDs, version/idempotency guards, privacy, archive and lifecycle/migration invariants preserved through C02/C03 and approved C04 retention. | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C01-A10 | Documents only; no branch/commits or runtime claims; role policy approved in decision registry and pilot gates explicit. | [Contract](trip-contract-v1.md#role-restoration); C01-T cases | not executed |
| C02-A1 | One named transport and exact versioned session/upload request, acknowledgement and failure shapes; auth/allowlist/bounds; both specialists agree | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C02-A2 | Publisher ownership and concurrent-device takeover have deterministic conditional ordering; old sessions and delayed acquisition/upload cannot revive or overwrite the current session | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C02-A3 | Sequence start/reset/range/persistence, duplicate/different-payload/out-of-order handling, gaps and overflow explicit; replay never advances trusted freshness | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C02-A4 | Trusted receipt time and fresh-location/heartbeat predicates explicit, including exact threshold boundaries, future capture time and delayed old samples; no false measurement-time attestation | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C02-A5 | Restart/lost response/reconnect follow one agreed session recovery and sample retry/backlog policy; lifecycle command durability/idempotency unchanged | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C02-A6 | Heartbeat loss excludes new offers but preserves assignment; GPS never sets online/eligibility/lifecycle; matching freshness transaction check and advisory races explicit | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C02-A7 | Projection includes sufficient ordering across session resets, rechecks current publisher/ride association, cannot expose private tokens or recreate access after terminal | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C02-A8 | Invalid/auth/eligibility/role/session/sequence failures and no-token case have exact safe client outcomes without disabling saved offer discovery | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C02-A9 | Exact fixtures cover first sample, same-sample replay, changed duplicate, lower sequence, replacement session, stale-session upload, restart/lost ack, freshness boundary/heartbeat loss and denied writes | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C02-A10 | C01 policy and fixtures preserved; C03 completed separately; C04 approved policies/publication and unfulfilled pilot gates explicit. | [Contract](trip-contract-v1.md#telemetry); C02-T cases | not executed |
| C03-A1 | Exact online request/success/failure shapes; requiredness, no-op semantics, offline withdrawal and cross-role/accepted-assignment preservation; both specialists agree | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C03-A2 | Receipt replay preserves original result/timestamps and cannot toggle current intent or withdraw a newer offer; original availability clearly distinguished from fresh restore/current observation | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C03-A3 | Client order/reconciliation handles stale responses and newer cross-device toggles; any control revision is fully specified and distinct from ride version | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C03-A4 | Exact history request/page envelope, role echo/filter, terminal items, integer limit default/range and empty/last-page semantics | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C03-A5 | Total order and exclusive keyset/tie behavior, opaque cursor scope/security/expiry/limit-change semantics and invalid cursor recovery explicit | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C03-A6 | Archive lag, concurrent newer/tied/older insertions, page replay and deletions have truthful outcomes; refresh resolves documented best-effort limits; lastTerminal/getRide recovery preserved | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C03-A7 | Exhaustive C03 callable error/reason/retry table protects membership and separates empty success from loading failure; no mutation receipt applied to a read | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C03-A8 | Exact fixtures cover online first/replay/no-op/offline effects, history first/next/last/empty, endedAt ties, bad/foreign/wrong-role/expired cursor, invalid limit and archived-late refresh | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C03-A9 | Shared models/core agreement and uid/role/traversal callback/cache guards prevent stale page/online results or terminal history displacing active state | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C03-A10 | C01/C02 accepted semantics and fixtures preserved; approved C04 policies published; runtime/capacity/operations and pilot gates remain unfulfilled. | [Contract](trip-contract-v1.md#online-history); C03-T cases | not executed |
| C04-A1 | Explicit user decision evidence approving/replacing all behavioral/default and retention entries; no proposal silently relabeled approved | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |
| C04-A2 | Complete numeric/semantic registry includes section 10 plus command/replay windows, matching cadence, projection cadence, cursor TTL/default limits and protocol bounds; no conflicting old pending wording | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |
| C04-A3 | Bounded retention categories with timestamp anchors, archive/receipt/safety exceptions and cleanup/replay protections; no ordinary history held indefinitely by vague policy deferral | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |
| C04-A4 | Accountable operations owner role and actual name/coverage disposition; interruption and revocation safe handling has no fabricated terminal state, direct DB edits or newly invented privileged mutation | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |
| C04-A5 | Durable contract/decision/acceptance docs exist in working tree, self-contained, valid links and provenance; previous runs preserved | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |
| C04-A6 | All accepted C01–C03 schemas/fixtures/guards preserved or explicitly specialist-reviewed changes; shared Flutter layer boundaries retained | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |
| C04-A7 | Future acceptance scenarios/criteria mapped with current nonexecuted runtime status and actual document-check evidence; no missing concurrency/authorization/replay/restart/history cases | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |
| C04-A8 | Implementation planning readiness distinguished from F02/capacity, recovery tooling, named pilot staffing, emulator/device/migration and activation gates; no pilot authorization implied | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |
| C04-A9 | Reviewer assesses whole final contract and original review gap closure, not just prose delta; any outstanding C04 decision is clearly blocking closure | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |
| C04-A10 | Documents only, main/base unchanged, no implementation/test commits, parent-only truthful telemetry and separate policy acceptance/review approval/pilot decision | [Policy](trip-contract-v1.md#approved-policy), [gates](trip-contract-v1.md#release-gates), decision registry; C04-T cases | not executed |

## Original lifecycle and recovery

[Final normative contract](trip-contract-v1.md#lifecycle). Expected outcomes and test layers are preserved from the reviewed scenario lineage. Scope-history notes do not reopen resolved C01–C03 interfaces.

| ID | Scenario | Required result / future layer | Runtime status |
| --- | --- | --- | --- |
| BASE-T01 | requestRide / 1–5 | Authenticated rider gets searching v1; generated rideId survives response, paths, notification, history. Backend emulator/models. | not executed |
| BASE-T02 | issueOffer / 2,4 | Eligible online unassigned driver reserved, own offer visible; searching trip retained; offer rideVersion matches trip. Backend/rules. | not executed |
| BASE-T03 | acceptOffer / 4 | Exact driver/IDs/version before both deadlines: accepted, acceptedAt, accepted offer, on_trip assignment, offer pointer cleared. Backend/apps. | not executed |
| BASE-T04 | rejectOffer / 4 | Offer rejected, reservation released, trip remains searching with dispatch intent; driver gets limited resolved offer. Backend/rules. | not executed |
| BASE-T05 | expireOffer / 4 | At expiry acceptance fails even before worker runs; resolve once, retry or terminate search. Controlled-clock backend. | not executed |
| BASE-T06 | withdrawOffer/offline / 2,4 | Offline-first blocks claim; claim-first withdrawn by offline command. Accepted trip preserved. Backend concurrency. | not executed |
| BASE-T07 | arriveAtPickup / 4 | Assigned driver: accepted → arrived with arrivedAt; rider observes saved result. Backend/BLoC. | not executed |
| BASE-T08 | startRide / 4 | Assigned driver: arrived → in_progress with startedAt, never local-only success. Backend/BLoC. | not executed |
| BASE-T09 | completeRide / 4,7 | Assigned driver: in_progress → completed; matching pointers released; history preserves ID/version/time. Backend/integration. | not executed |
| BASE-T10 | rider cancellation / 4 | Parameterize searching/accepted/arrived and allowed reasons; pending offer withdrawn, terminal actor/time saved. Backend/apps. | not executed |
| BASE-T11 | driver cancellation / 4 | Parameterize accepted/arrived; cancelled with no implicit reassignment; rider can request new trip. Backend/apps. | not executed |
| BASE-T12 | exhaustSearch / 4 | No candidates/declines reach no_driver_found at deadline; pending offer resolved. Controlled-clock backend. | not executed |
| BASE-T13 | forbidden transitions / 4 | State × command × actor table rejects reversed/skipped/terminal transitions, rider arrival/start/completion, offered-driver cancellation, in_progress cancellation. Backend. | not executed |
| BASE-T14 | availability / 2 | Online + fresh + no assignment = available; assignment = reserved/on_trip; offline/stale preserves assignment and visible trip. Backend/restore/BLoC. | not executed |
| BASE-T15 | telemetry / 2,8 | Zero/boundary coordinates valid; invalid/nonfinite/out-of-order samples rejected/ignored; telemetry never changes lifecycle/online intent. Backend/models. | not executed |
| BASE-E01 | duplicate requests / 1,2,5 | Same-command lost-response retry creates one trip; distinct concurrent requests for one rider admit one. Backend concurrency. | not executed |
| BASE-E02 | competing riders / 2 | One driver has at most one reservation/assignment; no dangling pointers. Backend concurrency. | not executed |
| BASE-E03 | accept/cancel/expiry race / 4,6 | Valid serial outcome; losing stale action changes nothing; versions/pointers agree. Backend fault tests. | not executed |
| BASE-E04 | command fingerprint / 5 | Exact retry after later states/archival replays original result; changed payload/operation/version with same ID fails. Backend. | not executed |
| BASE-E05 | bounded retry / 5 | Receipt-first replay within 30d; absent receipt with >24h-old or >5min-future UUIDv7 fails; pruned old ID never reexecutes. Backend clock tests. | not executed |
| BASE-E06 | bootstrap/clock/restart / 5,9a | Restore without command ID bootstraps time; durable UID-scoped exact command survives restart; skew/expiry reconciles without automatic replacement ID. Shared repository. | not executed |
| BASE-E07 | dispatch faults / 6 | Missing token, FCM failure/duplicate, worker crash/restart and lost lease cannot duplicate assignment; stale lease cannot acknowledge. Backend fault tests. | not executed |
| BASE-E08 | outage / 6 | Offer expires semantically despite cleanup delay; recovery releases/reconciles. No wall-clock cleanup promise during outage. Backend. | not executed |
| BASE-E09 | missed/stale FCM / 6,9a | Restore/stream discovers offer; prior ride/offer hint cannot mutate newer trip or duplicate navigation. Repository/widget. | not executed |
| BASE-E10 | archive outage/replay / 7 | Live terminal retained until acknowledgement and 24h; no changed business timestamps; new trip permitted while archive pending. Backend. | not executed |
| BASE-E11 | delayed cleanup / 7 | Old cleanup cannot clear newer assignment/pointers; successive rides retain separate history docs. Backend concurrency. | not executed |
| BASE-E12 | restore/listener race / 7,9a | Restore-subscribe-reconcile discovers interleaving updates; null pointer reconciles; missing live fetches history; missing both never invents terminal. Repository. | not executed |
| BASE-E13 | versions/schema / 7,9a | Lower versions ignored; unknown schema/status disables mutation; pending offer version matches trip or resolves atomically. Models/repository. | not executed |
| BASE-E14 | app ownership / 9a | Pending/error/reconnecting preserves authoritative ID/status; logout/disposal cancels listeners and invalidates callbacks; GPS/replays do not reopen routes. BLoC/widget. | not executed |
| BASE-E15 | reads / 8 | Unauthenticated/unrelated accounts denied ride/offer/location/history; offer-only driver sees limited own offer; no parent/list privileges. Rules/callables. | not executed |
| BASE-E16 | privileged writes / 8 | Direct lifecycle/pointer/history/projection writes, deletes, parent writes and role/eligibility manipulation denied; profile fields allowlisted. Rules. | not executed |
| BASE-E17 | location privacy / 8 | Token/private presence not exposed; current participant/status authorizes projection; terminal revokes reads despite delayed deletion. Rules/backend. | not executed |
| BASE-E18 | history / 8 | Participant-filtered bounded pagination and stable ordering; tampered cursor/role cannot reveal another account. Callable. | not executed |
| BASE-E19 | migration / 9 | Legacy writers disabled before v1; stale UID-as-rideId rejected; corrupt history marked without invented records; rollback avoids mixed writers. Staged runbook. | not executed |
| BASE-E20 | capacity / 2 | Benchmark rolling retained state, contention/retries, candidate scans; establish admission limits and release thresholds or redesign. Load tests, not proven by documents. | not executed |

## C01 role restoration and concurrency

[Final normative contract](trip-contract-v1.md#role-restoration). Expected outcomes and test layers are preserved from the reviewed scenario lineage. Scope-history notes do not reopen resolved C01–C03 interfaces.

| ID | Scenario | Required result / future layer | Runtime status |
| --- | --- | --- | --- |
| C01-T01 | Same UID restores idle rider and eligible fresh online idle driver. | Exact respective envelopes; rider has no driver fields, driver has required availability, role echoed; no resource created by restore/login. Backend/model fixtures. | not executed |
| C01-T02 | Restore with missing, null, unknown role, extra field or commandId. | invalid_session_role for missing/null/unknown role; malformed/allowlist rejection for disallowed fields. No eligibility change. Backend/model validation. | not executed |
| C01-T03 | Rider-active UID restores both roles, driver online intent true. | Rider gets own trip; driver gets offline plus blockedByRole:rider, no rider IDs/snapshot. Candidate cannot be reserved. Backend/restore/shared repository. | not executed |
| C01-T04 | Driver has reserved offer, then accepted/arrived/in_progress assignment; restore both roles. | Driver sees only pendingOffer for reservation or only activeTrip for accepted assignment; rider sees blockedByRole:driver with no opposite-role IDs. Backend/models. | not executed |
| C01-T05 | Ineligible/revoked/offline/stale driver retains valid reservation/assignment. | Driver restore still exposes owned resource with offline availability; driver command eligibility remains enforced; no silent release. Backend/BLoC. | not executed |
| C01-T06 | Concurrent new rider request and dispatch reservation for same UID, force each transaction order. | Request-first prevents claim; claim-first makes request fail cross_role_busy without rideId. Exactly one occupancy; losing dispatch may seek another bounded candidate. Backend concurrency. | not executed |
| C01-T07 | Two devices send distinct rider requests; competing dispatch claims target one driver. | One rider trip and one permitted driver reservation respectively; loser sees active_ride_exists for own trip or skips claimed candidate. Same-role devices restore identical resource. Backend concurrency. | not executed |
| C01-T08 | Valid driver reservation/assignment exists; new request is submitted. | cross_role_busy, retryable:false, no resource change or opposite-role rideId leakage; selected-role client reconciles without automatic cancellation/replacement action. Backend/repository. | not executed |
| C01-T09 | Candidate UID equals riderId; force filter bypass then transactional claim; inject self-offer and attempt accept. | Candidate excluded at both stages; accept returns self_match_forbidden before cross_role_busy, no self participant or notification/history loop. Other corrupt associations return reconciliation_required. Backend fault/authorization tests. | not executed |
| C01-T10 | Exact old successful command retry after terminal and new opposite-role occupancy; retry changed operation/payload with same ID. | Original success replays without reacquisition or clearing newer slot; changed fingerprint gets command_id_reused. Client treats replay as historical acknowledgement and restores current state. Backend/repository. | not executed |
| C01-T11 | Race prior-resource release with opposite-role admission; run delayed cleanup after new resource. | Admission succeeds only after exact release; old terminal/replay/cleanup cannot clear later role's occupancy. Backend concurrency/fault tests. | not executed |
| C01-T12 | Online true while rider-active, then terminal, with each online/eligibility/freshness combination. | Online intent alone never occupies slot or grants matchability; availability recalculates from retained controls, never forces intent true. Offline command preserves accepted trip. Backend availability tests; C03 result envelope is defined in final §5c. | not executed |
| C01-T13 | Dangling active pointer, simultaneous roles, missing/mismatched assignment/offer, self-assignment or terminal held in active pointer. | Restore returns reconciliation_required and no success snapshot; mutation makes no changes; internal dispatch skips/signals. Client retains only validated role-scoped stale state and disables mutations. Backend/repository. | not executed |
| C01-T14 | Same UID finishes rider trip then driver trip; each role has different lastTerminal; new selected-role active trip exists. | Separate immutable history documents and role pointers; role-selected history uses correct immutable membership field; opposite-role terminal never substitutes; active/blocked state takes precedence. Backend/history/repository/widget. | not executed |
| C01-T15 | Offered-only driver rejects/expires/withdraws; unrelated UID or role spoof requests trip/history. | Limited own offer view only, no participant history; role field cannot grant membership/eligibility; unrelated reads denied. Rules/callables. | not executed |
| C01-T16 | Terminal live data cleaned; archive present, then both live/history absent. | getRide history fallback preserves role/identity; missing both yields explicit unavailable/not-found, never invented completion. Backend/repository. | not executed |
| C01-T17 | Delayed rider restore/stream/history/callable arrives after role switch, logout, account switch or disposal. | Generation invalidated before detach; no stale state emission/navigation; mismatched role response rejected as protocol failure. Shared repository/model/BLoC tests. | not executed |
| C01-T18 | Restart with pending rider command while driver role selected, then return to rider role. | Other-role command preserved but not sent/rendered; matching-role fresh restore precedes reconciliation; exact uid/role/ID/operation/payload retained, never cloned or rewritten. Shared repository persistence tests. | not executed |
| C01-T19 | Rider/driver history caches share UID; stale/opposite-role offer/ride push delivered. | History/cache isolation holds; offer hint only reconciles driver; ride hints require selected-role authorized identity lookup; no opposite-role route/action. Repository/widget tests. | not executed |
| C01-T20 | Restore-subscribe interleaving, missing pointer snapshot, newer stream then old replay, unknown schema/status. | Reconcile after attaching; resolving/stale states preserve known identity; older result cannot regress state; schema mismatch disables mutations/update-required. Shared repository/models/BLoC/widget tests. | not executed |

## C02 telemetry, ordering and freshness

[Final normative contract](trip-contract-v1.md#telemetry). Expected outcomes and test layers are preserved from the reviewed scenario lineage. Scope-history notes do not reopen resolved C01–C03 interfaces.

| ID | Scenario | Required result / future layer | Runtime status |
| --- | --- | --- | --- |
| C02-T01 | Inspect absent state, acquire generation 1, upload sequence 1 with zero coordinates and no token. | Exact allowlisted envelopes; session persisted before upload; no token prerequisite or lifecycle success. Backend/models/repository. | not executed |
| C02-T02 | Lose acquire response; exact retry before/after process restart; sample already accepted before acquire retry. | Same session/generation, replayed:true, current sequence retained; no sample/freshness reset. Backend/repository persistence. | not executed |
| C02-T03 | Two devices acquire same expectedGeneration, then losing acquisition retries; replay old winner after later takeover. | One CAS winner; explicit decision after conflict; old acquisition cannot revive a superseded publisher. Backend concurrency/repository. | not executed |
| C02-T04 | Current acquisitionId reused with changed publisher/payload; resume from wrong publisher/session/generation. | acquisition_id_reused or stale_telemetry_session as specified; no disclosure or slot mutation. Backend auth/validation. | not executed |
| C02-T05 | Close races upload/replacement; exact lastClosedSession replay after a later acquire; other stale close. | Serializable result, no late old write/close of newer publisher; high-water generation retained; exact replay harmless. Backend concurrency. | not executed |
| C02-T06 | Sequence gaps, exact latest duplicate after capture expiry, changed duplicate, older accepted sample replay. | Gaps accepted; duplicate fixed original ack/deadlines/token; changed duplicate sequence_reused; lower sequence out_of_order_sample. Backend/models. | not executed |
| C02-T07 | Numeric maximum sequence/generation, malformed negative/fraction/overflow values. | No wrap; max accepted sequence omits nextSequence and requires sequenceExhausted:true; explicit new acquisition; generation exhaustion operationally fails. Backend/models/repository. | not executed |
| C02-T08 | Capture T-C, T-C-1, T+F, T+F+1; transaction retries cross a capture-age boundary. | Inclusive admission, exact error beyond bounds, recomputed attempt time; T-C sample acknowledged but immediately unmatchable. Controlled-clock backend. | not executed |
| C02-T09 | Same GPS delivered late, retry lost ack, repeated cached OS fix. | Original capturedAt retained; duplicate never refreshes; rejected old payload discarded; higher sequence requires fresh fix without relabeling measurement time. Backend/repository. | not executed |
| C02-T10 | Match at locationValidUntil-1 and exactly locationValidUntil; heartbeat at H-1/H, no sample/session. | Strict deadlines, nonnegative receipt-age predicate; no received liveness alone can authorize stale location. Backend controlled clock. | not executed |
| C02-T11 | Token omitted/null/string; changed token operation on same sequence; invalid token/body/accuracy/coordinate/UUID/unknown fields. | Retain/clear/update private token only on accepted sample, fingerprint distinguishes operations, invalid payload rejected before comparison; no token projection. Backend/rules/models. | not executed |
| C02-T12 | Revocation races pre-call eligibility check; unauthenticated/rider-role/forged UID/ride/status/direct database writes. | Exact failures and server-only data; in-flight sample grants no authority; dispatch/projection recheck current eligibility; retained C01 trip remains readable. Backend/rules. | not executed |
| C02-T13 | Heartbeat/location loss during reservation and accepted/in-progress assignment; fresh upload resumes. | New reservations excluded while stale; existing assignment preserved, offer deadlines remain enforced; upload never changes intent/status. Backend/apps. | not executed |
| C02-T14 | Dispatch reads sample then session replacement occurs before trip_state claim. | Recheck sampled time/deadlines every attempt and C01 guards atomically; document-approved advisory presence race remains bounded by offer expiry. Backend concurrency. | not executed |
| C02-T15 | Restart with saved allocation above server accepted, lost sample ack, saved unacknowledged acquisition or lost installation identity. | Discard GPS, exact saved acquisition or session resume, next allocation above max; no automatic takeover or lifecycle payload loss. Shared repository persistence. | not executed |
| C02-T16 | Many fixes while one upload unresolved; transport loss then definitive old/clock/order rejection. | Latest-unsent coalescing, immutable sent request/token operation, higher fresh allocation after definitive rejection; no backlog timestamp refresh. Repository. | not executed |
| C02-T17 | Logout/role switch/account change/permission loss/background/offline with late acquire/upload/close responses. | Invalidate observation context before disposing resources; late callbacks cannot restart publication, close newer publisher, update trip or freshness. Repository/BLoC. | not executed |
| C02-T18 | Current generation sequence 900 versus replacement generation sequence 1; duplicate/lower tuple; different ride/driver. | Identity check precedes lexicographic tuple order; no global sequence/ride-version comparison; duplicate cannot refresh tracking. Models/repository/widget. | not executed |
| C02-T19 | Projection job races new sample/takeover/terminal/new ride/eligibility change; stale cleanup races newer projection. | Root transaction fences source+association+destination; only newer valid tuple writes, original deadlines copied; rules revoke terminal access; stale job/cleanup cannot overwrite/delete newer data. Backend/rules concurrency. | not executed |
| C02-T20 | Lost projection hint, worker retry/outage, many active publishers and lifecycle transactions. | Bounded reconciliation/coalescing recovers latest sample without extending freshness; F02 measures root/per-driver/trip_state conflicts, retained size, retries and pilot admission limits or requires redesign. Backend fault/load (unverified). | not executed |
| C02-T21 | C01 dual-app request/reservation/self-match/history/replay matrix with telemetry active, and FCM absent. | C01-A1–A10 still hold; GPS cannot obtain business occupancy; restore/stream discovers offers without token; telemetry ack never implies online or trip success. Backend/shared repository/apps. | not executed |

## C03 online and history

[Final normative contract](trip-contract-v1.md#online-history). Expected outcomes and test layers are preserved from the reviewed scenario lineage. Scope-history notes do not reopen resolved C01–C03 interfaces.

| ID | Scenario | Required result / future layer | Runtime status |
| --- | --- | --- | --- |
| C03-T01 | New eligible online toggle; malformed flag/schema/command/body/unknown fields. | Exact result or deterministic typed failure; UID/role/availability cannot be supplied as authority. Backend/models. | not executed |
| C03-T02 | Lost response/restart then exact old replay after newer cross-device toggle, new offer and eligibility revocation. | Original committed bytes/timestamps/withdrawn offer preserved; no toggle, withdrawal, revision or telemetry refresh; only matching command bookkeeping completes. Backend/repository. | not executed |
| C03-T03 | Fresh-ID same-intent no-op; initial/baseline normalized control; maximum revision; malformed revision/time combinations. | Receipt gets new committedAt, intent revision/time and side effects unchanged; valid baseline handled, exhaustion/reconciliation fail safely. Backend/models. | not executed |
| C03-T04 | Offline command races claim/accept/expiry; offline with reservation, accepted assignment or rider occupancy. | Exact pending offer withdrawn once with matching pointers/ride version/work; accepted assignment retained; rider occupancy never cleared; contradictory offline reservation fails reconciliation. Backend concurrency. | not executed |
| C03-T05 | Older/higher/equal conflicting control stream revisions; missing optional restore control; newer eligibility/freshness/assignment observations. | Resolve owner control, never infer intent from availability; lower ignored, equal mismatch fails closed; revision never orders unrelated observations. Repository/BLoC. | not executed |
| C03-T06 | History defaults and limits 1/50, null/fraction/0/51; missing/invalid role and disallowed commandId/filter/UID. | Exact envelopes/errors and deterministic role/limit/cursor validation; failed load never becomes empty success. Backend/models. | not executed |
| C03-T07 | Rider and assigned-driver histories after revoked eligibility; unassigned cancelled/no_driver_found and offer-only driver. | Immutable membership filter; no role escalation or offered-only history; full supported terminal snapshots only, corrupt v1 data fails data-loss. Backend/rules. | not executed |
| C03-T08 | First/next/last/empty pages with endedAt ties, ID byte order, exact exclusive boundary and deleted boundary document. | No duplicate boundary; limit+1 hasMore and cursor iff true; document name ordering matches Firestore. Backend pagination. | not executed |
| C03-T09 | Malformed/tampered/unknown/foreign/wrong-role/query-version cursors, changed limit and own expiry at exact deadline; TTL deletion. | Generic invalid cursor protects identities; own expired error only after scope validation; no silent page-one fallback; inherited limit/upper bound/TTL. Backend authorization/clock tests. | not executed |
| C03-T10 | Cursor registry commit fails; query/storage/internal fault; exact read retry with changing archive. | Unavailable/internal typed retry, no unusable cursor/false empty; same request may return different content/token without business mutation. Backend/repository. | not executed |
| C03-T11 | Late archive ahead/behind consumed key including tied ID; older insertion after exhaustion; endedAt above traversal upper bound. | Documented best-effort misses/visibility; refresh gets a new upper bound and can reveal available late archives, never promises archive completeness. Backend archive races. | not executed |
| C03-T12 | Archive lag/outage or retention deletion while known terminal/active trip exists. | Empty/failed list leaves activeTrip/lastTerminal recovery intact; getRide live/history fallback; no invented completion/legacy history. Backend/repository/apps. | not executed |
| C03-T13 | Duplicate next loads, transient retry, refreshed traversal with late prior page, account/role change. | Coalescing/exact request retry, traversal guards, stale cache retained on failed refresh and replaced on success; foreign-context items cleared. Repository/BLoC/widget. | not executed |
| C03-T14 | Unknown/malformed page, role echo mismatch, conflicting immutable duplicate, cursor expiry. | Fail closed; deduplicate only validated rideId/version; explicit refresh required, no history-to-active promotion. Models/repository. | not executed |
| C03-T15 | C01 role/occupancy/self-match/receipt/history plus C02 publisher/freshness/projection matrix under online/history activity. | Previously accepted behavior preserved; telemetry cannot toggle, history cannot mutate lifecycle; F02 includes root conflicts and capacity/admission remains unverified. Backend/shared apps. | not executed |

## C04 policy, retention and release gates

[Approved policy](trip-contract-v1.md#approved-policy), [release gates](trip-contract-v1.md#release-gates) and [decision evidence/clarifications](trip-contract-decisions.md).

| ID | Scenario | Required result / future layer | Runtime status |
| --- | --- | --- | --- |
| C04-T01 | Approved policy/disposition | Check P01–P11, R01–R15 and O01–O06 against actual user approvals; names/coverage stay deferred blockers, no inferred whole-task acceptance. Document/release review. | not executed |
| C04-T02 | Receipt and command retention boundary | Receipt-first original result before 30d; no receipt at/after prune cannot reexecute old UUID; exact age/future boundaries and no auto replacement. Backend clock/repository. | not executed |
| C04-T03 | Ninety-day history expiry and late archive | At endedAt+90d ordinary history unavailable/excluded despite physical lag/cursor; delayed archive/retry cannot resurrect it. Prior acknowledgement permits only conditional cleanup. Backend/read/rules/archive. | not executed |
| C04-T04 | Never-archived safety exception | At 90d with sole unacknowledged live terminal retain snapshot/work, raise monitored incident, do not fabricate ack/delete sole evidence; separately reviewed exceptional recovery required. Backend/operations. | not executed |
| C04-T05 | Raw coordinate cleanup with exact duplicate | After acceptedAt+30min coordinates/sample/projection removed; retain original ack/digest/sequence/generation. Exact latest duplicate returns original ack with no refresh/token write/republish; changed/lower sequence still rejected. Backend/freshness. | not executed |
| C04-T06 | Stale tracking versus read authorization | Current nonterminal participant can show readable old position as stale until cleanup; cannot use as fresh tracking or change trip. Terminal revokes read immediately even if projection remains. Rules/repository. | not executed |
| C04-T07 | Category retention and copies | Verify R01–R15 timestamp anchors, conditional terminal/offer/lastTerminal/work cleanup, token/local-cache/log/incident/backup expiry and fences; source cleanup does not imply permitted retained copies vanish. Backend/client/operations. | not executed |
| C04-T08 | Account deletion and backup restore fencing | Disable old authentication before fence removal; restore reapplies deletion/expiry and cannot revive commands/session/history. No unreviewed deletion endpoint or reset of live UID generation/revision. Future guarded workflow/operations. | not executed |
| C04-T09 | Interrupted trip and pre-start cancel | Operator guides authorized pre-start participant cancel; in-progress retains occupancy; truthful eligible participant completion only where existing guards permit; no impersonation/direct DB fix. Backend/operations rehearsal. | not executed |
| C04-T10 | Revoked assigned driver and unrecoverable trip | Retained own state/history readable; no new driver mutation/telemetry/match/projection authority; pre-start rider cancel or escalation, no fake reinstatement/completion. Pilot blocked pending reviewed/tested recovery. Backend/operations. | not executed |
| C04-T11 | Capacity and staffing release gates | F02 measures root/lifecycle/presence contention and sets/reviews admission limits; named operator/backup/maintainer/contact/coverage and safe-recovery rehearsal must exist before pilot. Load/device/operations. | not executed |
| C04-T12 | Durable documentation and full contract review | All links/40 criteria/57 fixtures/scenario groups consistent and self-contained; code unchanged; tests are future, approvals distinct; reviewer evaluates complete contract and user alone decides future activation. Document/release review. | not executed |

## Current release disposition

Product policy is approved. Durable documents are written in this working tree and remain uncommitted. A whole-contract reviewer verdict is separate from these facts and from user acceptance of the finished pipeline.

Pilot activation is blocked by named staffing/support coverage explicitly deferred by the user, unimplemented/unproven safe unrecoverable-trip/revoked-driver recovery, F02 feasibility/admission, runtime/rules/device checks, retention/backup safeguards and operations/cutover evidence. No scenario above is marked runtime passed. A later implementation task requires its own issue, pipeline and authorized code scope.
