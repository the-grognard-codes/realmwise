---
name: Feature
about: Propose a Realmwise feature or improvement.
title: 'Feature: '
labels: needs-triage
---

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
