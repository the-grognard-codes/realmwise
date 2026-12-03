## Roles

Codex implements by writing code and tests. Claude writes specs and tickets on GitHub Issues and reviews branches and PRs. Claude's instructions are in `CLAUDE.md`. The module map is in `docs/architecture.md`.

Feature and improvement specs live in `docs/spec/` and are mirrored as GitHub issues. Only the maintainer adds `turn:codex` to an issue to start implementation. Implement against the issue and its local spec when one exists. Follow [Handing an issue to Codex](docs/spec/README.md#handing-an-issue-to-codex) for manual and dispatched delivery. Never merge a PR or enable auto-merge without the maintainer's explicit consent. Claude reviews every PR before the maintainer merges it.

Before handing off for review, run the same Flutter checks as CI's `validate` job (`dart format --output=none --set-exit-if-changed .`, `flutter analyze`, and `flutter test`) and report the results.

## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues. See `docs/agents/issue-tracker.md`.

### Triage labels

See `docs/agents/triage-labels.md` for triage, turn, and tier labels.

### Domain docs

Use a single-context layout. See `docs/agents/domain.md`.
