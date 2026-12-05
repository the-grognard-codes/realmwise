# Triage labels

| Canonical role | Tracker label | Meaning |
| --- | --- | --- |
| `needs-triage` | `needs-triage` | Maintainer evaluation needed |
| `needs-info` | `needs-info` | Waiting for reporter information |
| `ready-for-agent` | `ready-for-agent` | Fully specified |
| `ready-for-human` | `ready-for-human` | Requires human implementation |
| `wontfix` | `wontfix` | Will not be actioned |

Use the tracker label mapped to each canonical role.

## Turn and tier labels

- Turn labels are `turn:codex`, `turn:claude`, and `turn:maintainer`. The maintainer adds `turn:codex` to start implementation. The dispatcher's `in-progress` label marks active work. See the [shared turn labels](https://github.com/the-grognard-codes/the-grognards-agent-configs/blob/main/agent-dispatch/README.md#turn-labels).
- Tier labels are `tier:complex` and `tier:light`. The default tier has no label. See the [shared tier labels](https://github.com/the-grognard-codes/the-grognards-agent-configs/blob/main/agent-dispatch/README.md#tier-labels).
