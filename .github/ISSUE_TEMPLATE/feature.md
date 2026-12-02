---
name: Feature
about: Propose a Realmwise feature or improvement.
title: 'Feature: '
labels: needs-triage
---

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
