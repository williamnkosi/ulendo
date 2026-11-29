# Documentation

Start with the current guides. They describe repository source behavior, not
which version is deployed. The [architecture](../architecture.md) remains at
the repository root because repository instructions and agents reference it.

| Location | Purpose |
| --- | --- |
| [current/driver.md](current/driver.md) | Driver flow, synchronization, availability, connection health, limitations, and rollout checks. |
| [current/mvp-launch-checklist.md](current/mvp-launch-checklist.md) | Open MVP launch work and deferred locked-screen/background device verification. |
| [testing/backend.md](testing/backend.md) | Supported tools, commands, emulator isolation, and what the tests establish. |
| [workflows/pipeline-handoffs.md](workflows/pipeline-handoffs.md) | Agent report formats; retained because repository and agent instructions reference them. |
| [workflows/pipeline-observability.md](workflows/pipeline-observability.md) | Telemetry for explicitly requested agent-pipeline runs. |
| [archive/trip-contract-v1/](archive/trip-contract-v1/) | Historical design target, approved decisions, acceptance matrix, and original backlog. |

The agent workflow references do not require using agents for ordinary work.
The archive is reference material, not documentation of the implemented system
or a claim that its acceptance cases have passed.

## Archived material retained

- [Contract](archive/trip-contract-v1/trip-contract-v1.md): its JSON examples
  remain inputs to the contract-fixture test.
- [Decisions](archive/trip-contract-v1/trip-contract-decisions.md): preserves
  previously approved product-policy evidence.
- [Acceptance matrix](archive/trip-contract-v1/trip-contract-acceptance.md):
  explains the design target's intended coverage; it is not a runtime report.
- [Original action plan](archive/trip-contract-v1/action-plan.md): historical
  backlog and dependencies, not the current work queue.

## Keeping documentation useful

Update the relevant current guide when behavior changes. Keep test commands in
the testing guide, and implementation details next to their owning code where
appropriate. Avoid a new tracked document for each branch or issue. Commit/PR
descriptions carry change summaries; ignored project-local artifacts carry
individual test logs and pipeline reports. Label future designs explicitly and
keep them separate from implemented behavior.
