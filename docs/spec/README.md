# Feature specs

Each file in this folder is one feature or improvement, written in the standard work item template below. A spec is mirrored as a GitHub issue (see [`docs/agents/issue-tracker.md`](../agents/issue-tracker.md)). The issue is where work is tracked and labeled; this folder keeps the spec reviewable next to the code.

Claude writes specs. Codex starts implementation when the maintainer adds `turn:codex` to the issue.

## Index

| Spec | Strength | Issue | Phase |
| --- | --- | --- | --- |
| [001 · Local catalog recovery](001-local-catalog-recovery.md) | Strong | #101 | Before UI |
| [002 · Sync session module](002-sync-session-module.md) | Strong | #102 | Before UI |
| [003 · Thin provider adapters](003-thin-provider-adapters.md) | Strong | #103 | Sync revision |
| [004 · Catalog record editing](004-catalog-record-editing.md) | Strong | #104 | Before UI |
| [005 · Catalog hierarchy model](005-catalog-hierarchy-model.md) | Worth exploring | #105 | With UI |
| [006 · Export to a chosen destination](006-export-destination.md) | Worth exploring | #106 | Before UI |
| [007 · External lookup by provider](007-external-lookup-by-provider.md) | Speculative (not recommended) | #107 | Deferred |
| [Shared dispatch handoff](https://github.com/the-grognard-codes/realmwise/issues/143) | — | #143 | Agent workflow |

Source for specs 001–007: the architecture review of `main` at `dd52f0d` (2026-11-10). Suggested order: 001 → 002 → 004 before the UI phase, 005 with the UI phase, 003 in the sync phase. Those specs are part of the overhaul map, #99.

Issue #143 serves as the spec for the update to the spec template and handoff docs, so its index entry links directly to GitHub.

## Handing an issue to Codex

1. Claude marks a fully specified issue `ready-for-agent` and proposes a tier. Record open dependencies with `Blocked by:` at the top of the issue and use `Part of #<map>` for tickets in a wayfinder map.
2. The maintainer checks that the blockers are closed, confirms the `tier:*` label, and adds `turn:codex` to start implementation.
3. Codex reads the issue and any local spec. If they disagree, follow the issue and report the difference for the PR. Implement the work, run the worker checks, and report which checks ran and which need the maintainer.
4. In a dispatched run, the dispatcher runs Codex, prepares the branch, commits, pushes, and opens the PR with `Closes #<n>`. In a manual session, Codex follows the same labels, creates a branch from `main`, commits and pushes, and opens the PR with `Closes #<n>` and the check results.

Follow the [shared handoff rules](https://github.com/the-grognard-codes/the-grognards-agent-configs/blob/main/agent-dispatch/README.md#handoff-rules) for review and subsequent turns.

## Template

Every spec uses these sections, in this order. Read top to bottom, they answer: What is it? → Why do we want it? → How does it work now? → What are we changing? → Exactly how should it behave? → How do we know we're done? → What rules must we obey? → Any hints about how to build it? → How should you prove it works?

```markdown
# Feature: Summary

**Tier: light or complex.** Give the reason for the tier.

## Abstract

## Objective

## Context / Existing Behavior

## In Scope

- In scope 1
- In scope 2

## Out of Scope

- Out of scope 1
- Out of scope 2

## Functional Requirements

- requirement 1
- requirement 2

## Acceptance Criteria

- [ ] ac 1
- [ ] ac 2

## Constraints

- Keep `validate`, `build-windows`, `build-linux` and `build-android` passing.
- Realmwise colors, typography, style, and themes shall be preserved. Reuse the existing theme (`lib/theme/app_theme.dart`), shared widgets (`lib/widgets/`), and other UI/UX scaffolding where appropriate.
- Use a new branch for this work.
- Preserve unrelated working-tree changes.
- Follow existing repository conventions.
- Deliver on a work branch through a PR that references this issue (`Closes #<n>`). In a dispatched run the dispatcher creates the branch, commits, pushes, opens the PR and adds `Closes #<n>` to its body. Do not merge the PR or enable auto-merge. Claude reviews every PR first, and the maintainer merges.

## Implementation Guidance

- freeform guidance 1

## Validation

- Create new or update existing regression tests as required.
- Worker checks:
  - `dart format --output=none --set-exit-if-changed .`
  - `flutter analyze`
  - `flutter test`
- Maintainer checks:
  - For UI changes, visually review affected catalog-open, sync, restore, and recovery paths and confirm assertions tied to changed appearance or timing are updated. Visual review requires running the app on a supported host OS.

## Completion Notes

- Unit, widget, and platform build tests should be performed after code changes are complete.
- Failures in these tests should prompt one or more debug session rounds until the code is clear, a roadblock is encountered, or user input is needed.
- State exactly which checks ran and list any checks that could not run, with the reason.
```

### Section notes

- **Abstract** is the one-paragraph "what is it". **Objective** is the "why".
- The **Tier** line must match the issue's `tier:*` label.
- **Context / Existing Behavior** cites code as `path:line` so a reviewer can check it.
- **Functional Requirements** say how the change must behave. **Acceptance Criteria** are checkable statements a reviewer ticks off.
- Keep the standard **Constraints**, **Validation**, and **Completion Notes** bullets in every spec, then add spec-specific bullets below them.
- The worker runs the Flutter checks under **Validation**. The required `build-windows`, `build-linux` and `build-android` CI jobs cover platform smoke builds.
- Use the domain terms in [`CONTEXT.md`](../../CONTEXT.md) (**work**, **owned copy**, **work candidate**).
