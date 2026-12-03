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
2. The maintainer checks that the blockers are closed, confirms the tier, and adds `turn:codex` to start implementation.
3. Codex reads the trusted issue body and any local spec. If they disagree, follow the issue and report the difference for the PR. Implement the work, run the worker checks, and report which checks ran and why any were unavailable.
4. The dispatch contract's delivery rule applies to dispatched runs. In those runs, the dispatcher runs Codex, prepares the branch, commits, pushes, and opens the PR with `Closes #<n>`. In a manual session, Codex follows the same labels, creates a branch from `main`, commits and pushes, and opens the PR with `Closes #<n>` and the check results.

Follow the [shared handoff rules](https://github.com/the-grognard-codes/the-grognards-agent-configs/blob/main/agent-dispatch/README.md#handoff-rules) for review and subsequent turns.

## Rules

- In project copies, keep the sections, standard bullets, and dispatch contract unchanged. Fill in only the project-profile placeholders. In each work item, add item-specific bullets after the standard ones.
- Context / Existing Behavior cites code as `path:line` so a reviewer can check it.
- Acceptance Criteria are checkable statements a reviewer can tick off.
- When a project has no documented template, add this one to the project before writing its first spec.
- If the project files issues on GitHub, mirror its copy's work item body as `.github/ISSUE_TEMPLATE/feature.md` with Markdown issue template frontmatter. Keep the `##` section headings the review reads.
- `ready-for-agent` marks a fully specified work item. Implementation starts only when the maintainer adds `turn:codex`. Neither label authorizes merging. See the [turn labels](https://github.com/the-grognard-codes/the-grognards-agent-configs/blob/main/agent-dispatch/README.md#turn-labels).

### Dispatch contract

- Include checkable Functional Requirements and Acceptance Criteria.
- Match the tier line to the issue's tier label. The default tier has no label.
- List only checks a worker container can run under Worker checks.
- Only the maintainer or trusted agent identities may write or edit the issue body. An edit by anyone else makes it untrusted.
- Leave delivery to the dispatcher. It owns Git and all GitHub writes.

## Template

Every spec uses these sections, in this order. Read top to bottom, they answer: What is it? → Why do we want it? → How does it work now? → What are we changing? → Exactly how should it behave? → How do we know we're done? → What rules must we obey? → Any hints about how to build it? → How should you prove it works?

```markdown
# Feature: Summary

**Tier: default | light | complex.** <one-line reason>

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
- Preserve unrelated working-tree changes.
- Follow existing repository conventions.
- Deliver on a work branch through a PR that references the originating issue. In a dispatched run, the dispatcher owns Git and all GitHub writes. It creates the branch, commits, pushes, and opens the PR. Do not merge the PR or enable auto-merge. The maintainer merges after review.

## Implementation Guidance
- freeform guidances 1

## Validation
- Create new or update existing regression tests as required.

**Worker checks:** Run every check the worker supports. Report which ran and why each unavailable check could not run.

- `dart format --output=none --set-exit-if-changed .`
- `flutter analyze`
- `flutter test`
- For UI changes only, run the affected widget regression tests and update assertions tied to changed appearance or timing.

**Maintainer checks:** List only checks that require access, credentials, a real device, or a host OS unavailable to the worker. Give the reason for each.

- None.
<!-- For UI changes only, replace the default with the applicable maintainer check and its reason:
- Visually review affected catalog-open, sync, restore, and recovery paths. Visual review requires running the app on a supported host OS with a graphical session.
-->

## Completion Notes
- Run the project's test and build suites after code changes are complete.
- Failures in these tests should prompt one or more debug session rounds until the code is clear, a roadblock is encountered, or user input is needed.
```

### Section notes

- **Abstract** is the one-paragraph "what is it". **Objective** is the "why".
- The **Tier** line must match the issue's `tier:*` label. Use `default` when the issue has no tier label.
- **Context / Existing Behavior** cites code as `path:line` so a reviewer can check it.
- **Functional Requirements** say how the change must behave. **Acceptance Criteria** are checkable statements a reviewer ticks off.
- Keep the standard **Constraints**, **Validation**, and **Completion Notes** bullets in every spec, then add spec-specific bullets below them.
- The worker runs the Flutter checks under **Validation**. The required `build-windows`, `build-linux` and `build-android` CI jobs cover platform smoke builds.
- Use the domain terms in [`CONTEXT.md`](../../CONTEXT.md) (**work**, **owned copy**, **work candidate**).
