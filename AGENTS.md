# AGENTS.md

## Purpose

This repository hosts `git_core`, a pure Dart library for Git plumbing.
Implement Git behavior in Dart rather than shelling out to the `git` CLI.

## Working Rules

- Keep the package pure Dart and platform-neutral.
- Prefer small, composable library APIs over porcelain-style commands.
- Treat `lib/git_core.dart` as the public API surface.
- Keep internal implementation details under `lib/src/`.
- Add or update tests in `test/` for behavior changes.
- Run `dart format .`, `dart analyze`, and `dart test` after meaningful changes.
- Follow `CONTRIBUTING.md` for commit message format and contribution rules.

## Repository Notes

- `README.md` describes project goals and the public-facing roadmap.
- `CONTRIBUTING.md` is the source of truth for commit messages and contributor guidance.
- `pubspec.lock` is usually not committed for this library package.
- `.dart_tool/` is generated and should not be committed.

## Implementation Guidance

- Prefer clear value types and focused parsing/encoding utilities.
- Keep hashing, object storage, refs, and repository layout concerns separated.
- Avoid introducing unnecessary dependencies.
- Preserve room for both SHA-1 and SHA-256 repository support.
