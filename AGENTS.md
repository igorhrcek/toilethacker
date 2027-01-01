# Toilet Hacker - Project Conventions

## Release & Git Workflow
- All dev tools (`xcodegen`, `swiftformat`, `swiftlint`, `just`, `python3`, `sqlite`) are managed through `flake.nix`.
- For every new release:
  1. Run `nix develop --command just format && nix develop --command just check`.
  2. Run `nix develop --command just release-icloud` to bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`, build the unsigned arm64 Release `.ipa`, and copy it to iCloud Drive root.
  3. Write concise commit messages **without** version numbers (e.g. `Fix Safari extension popup width`, not `... (v1.0.18)`).
  4. Push `main`, create an annotated git tag `vX.Y.Z`, push the tag, and publish a GitHub Release (`gh release create vX.Y.Z ...` or `just release-github`) with clear changelog notes (and attach the built `.ipa`).

## Copy & Style
- Always use normal hyphens `-` instead of em-dashes in UI copy, README, release notes, and replies.
- Avoid hype buzzwords (`120Hz`, `120fps`, etc.) in user-facing copy and documentation.
