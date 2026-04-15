# Contributing to git_core

## Commit Message Format

Write commit messages in English and use this format:

```text
<type>(<scope>)!: <short summary>

<body>

<footer>
```

Use the shortest valid form when you do not need every section:

```text
feat(objects): add loose object header parser
```

## Rules

- Use `type(scope): summary` as the default format.
- Keep the summary short, specific, and written in the imperative mood.
- Start the summary with a lowercase verb such as `add`, `fix`, `refactor`, or
  `remove`.
- Do not end the summary with a period.
- Keep the summary to about 50-72 characters when possible.
- Make `scope` optional but recommended for library internals such as
  `objects`, `refs`, `pack`, `repo`, or `test`.
- Use `!` after the scope for breaking changes.
- Add a body when the change needs context, rationale, or migration notes.
- Wrap body lines at about 72 characters when possible.
- Add a `BREAKING CHANGE:` footer when users need explicit migration guidance.

## Recommended Types

- `feat`: a new feature or capability
- `fix`: a bug fix
- `refactor`: internal restructuring without behavior changes
- `perf`: a performance improvement
- `test`: tests added or updated
- `docs`: documentation only
- `build`: build tooling or dependency changes
- `ci`: CI configuration changes
- `chore`: repository maintenance that does not fit the types above

## Good Examples

```text
feat(repo): add repository discovery from a working tree root
fix(refs): handle symbolic HEAD resolution correctly
refactor(objects): split loose object parsing from decoding
test(pack): cover invalid fanout table entries
docs(readme): describe the initial plumbing roadmap
```

## Breaking Change Example

```text
feat(api)!: rename GitOid to GitObjectId

Align naming with Git terminology used across the library.

BREAKING CHANGE: Rename all public references from GitOid to GitObjectId.
```

## Anti-Patterns

Avoid messages like these:

- `update stuff`
- `fix bug`
- `WIP`
- `misc changes`
- `oops`

These messages are too vague to help future contributors understand intent.

## Optional Git Template

This repository includes a commit template at `.gitmessage.txt`.

You can enable it locally with:

```bash
git config commit.template .gitmessage.txt
```
