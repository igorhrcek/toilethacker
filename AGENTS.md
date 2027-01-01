# Toilet Hacker - Project Conventions

## Release & Git Workflow
- All dev tools (`xcodegen`, `swiftformat`, `swiftlint`, `just`, `python3`, `sqlite`, `vesnik`) are managed through `flake.nix`.
- Write concise, clear commit messages **without** version numbers (e.g. `Fix Safari extension popup width`, not `... (v1.0.18)`).
- For every new release:
  1. Run `nix develop --command just format && nix develop --command just check`.
  2. Commit and push all changes on `main` (clean working tree required by `vesnik`).
  3. Run `nix develop --command just release --yes` (or `just release` interactively):
     - `vesnik` analyzes commits since the last tag, auto-increments `MARKETING_VERSION` in `project.yml`, updates `CHANGELOG.md`, commits, creates and pushes the annotated tag `vX.Y.Z`, and publishes the GitHub Release.
     - `just release` then builds the unsigned arm64 Release `.ipa`, copies it to iCloud Drive root, and uploads it to the GitHub Release.

## Copy & Style
- Always use normal hyphens `-` instead of em-dashes in UI copy, README, release notes, and replies.
- Avoid hype buzzwords (`120Hz`, `120fps`, etc.) in user-facing copy and documentation.
