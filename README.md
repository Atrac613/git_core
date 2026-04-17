# git_core

A pure Dart foundation for reading and writing Git repositories and objects.

`git_core` is intended to grow from Git plumbing primitives upward:

- repository layout and discovery
- object ids and object typing
- loose object read/write
- refs and symbolic refs
- packfile support

## Status

This package is in the foundational plumbing stage. The current API focuses on
stable value objects, repository layout, repository discovery, and loose object
read/write plus file-based ref storage, git index read/write, working tree
staging helpers, staged tree writing, commit/tree parsing, packfile and pack
index encoding/decoding, commit writing, delta application, thin-pack base
resolution, and minimal porcelain-style `add(...)`, `commit(...)`, and
`status(...)` flows plus inspection helpers like `lsFiles(...)`,
`revParse(...)`, `show(...)`, `diff(...)`, `log(...)`, `checkIgnore(...)`,
`reflog(...)`, and `mergeBase(...)` plus deterministic and 3-way work tree
patch application through `apply(...)`, structured conflict results for agents,
and unified diff parsing/encoding through `GitDiffCodec` plus focused
`branch(...)`, `branches(...)`, and `checkout(...)` support plus
`reset(...)` / `restore(...)` history editing helpers plus linked
`worktree(...)` planning with dry-run operation results plus `stash(...)` /
`stashApply(...)`, pathspec-aware file filtering, ignore-aware listings, reflog
reading, `mergeContinue(...)` / `mergeAbort()` and `applyAbort()` recovery
helpers, and `GitCommitSignature` date override helpers, plus remote
configuration and remote-tracking ref helpers, plus filesystem-remote
`fetch(...)` / `push(...)` / fast-forward `pull(...)` plumbing plus basic
filesystem `clone(...)`, static and smart HTTP fetch/clone/pull flows, SSH
fetch/push/clone support, and text-oriented `merge(...)`, including pack-backed
repository object reads, pack import/export flows, missing-object transfer
negotiation for filesystem remotes, and conflict-first patch fallback behavior,
rather than shelling out to the Git CLI.

## Initial API

```dart
import 'package:git_core/git_core.dart';

final repo = await GitRepository.discover('/projects/example/lib');
final object = GitObject.blob('hello'.codeUnits);
final head = GitReference.symbolic('HEAD', 'refs/heads/main');
final pack = GitPack(entries: [GitPackObjectEntry(object)]);
final packBytes = const GitPackCodec().encode(pack);
final index = const GitPackIndexCodec().build(
  packBytes,
  objectIdsInPackOrder: [object.id()],
);
final delta = GitDelta(
  baseSize: 5,
  resultSize: 11,
  instructions: [
    const GitDeltaCopyInstruction(offset: 0, size: 5),
    GitDeltaInsertInstruction(' world'.codeUnits),
  ],
);

print(repo?.gitDirectoryPath);
print(object.id().hex);
print(packBytes.length);
print(index.objectCount);
print(String.fromCharCodes(const GitDeltaCodec().apply(
  'hello'.codeUnits,
  GitDeltaCodec().encode(delta),
)));

if (repo != null) {
  final objectId = await repo.writeLooseObject(object);
  final restored = await repo.readLooseObject(objectId);
  await repo.writeReference(GitReference.direct('refs/heads/main', objectId));
  await repo.writeReference(GitReference.symbolic('HEAD', 'refs/heads/main'));
  print(restored?.size);
  print((await repo.resolveReferenceObjectId('HEAD'))?.hex);
}

print(head.name);
```

## Roadmap

### Delivered foundation

- [x] Repository and object database primitives
  Repository discovery, object ids, loose object read/write, refs, commit/tree
  parsing, packfile support, pack indexes, and thin-pack base resolution.
- [x] Index support
  Read and write `.git/index`, model index entries and stages, and preserve stat
  metadata needed for staging changes.
- [x] Working tree plumbing
  Add focused APIs for hashing files from the working tree, updating index
  entries, and writing trees from staged content.
- [x] Commit plumbing
  Implement `write-tree` / `commit-tree` style flows, HEAD parent resolution,
  and ref updates needed to create commits safely.
- [x] Basic porcelain
  Build minimal `add(...)`, `commit(...)`, and status-style APIs on top of the
  plumbing layers without depending on the `git` CLI.
- [x] Everyday inspection commands
  Expand beyond `status(...)`, `lsFiles(...)`, `revParse(...)`, and `show(...)`
  with `diff(...)`, `log(...)`, `checkIgnore(...)`, and `mergeBase(...)` on top
  of the index, working tree, and commit plumbing.
- [x] Patch application and conflict reporting
  Add `apply(...)` support, starting with deterministic patch application and
  growing into 3-way apply plus structured conflict results for agents.
- [x] Branch and checkout flows
  Add `branch(...)` plus `switch(...)` / `checkout(...)` style behavior for ref
  changes and working tree updates.
- [x] History editing
  Add `reset(...)` and `restore(...)` support on top of refs, index, and
  working tree plumbing, starting with the core `soft`, `mixed`, and `hard`
  behaviors.
- [x] Agent-safe workspace flows
  Add `worktree(...)`, dry-run modes, stable ordering, atomic updates, and
  structured operation results so coding agents can make and recover from
  changes safely.
- [x] Remote transport and sync
  Implement the remote plumbing needed for `fetch(...)`, `push(...)`, and
  `pull(...)`, including remote refs, pack negotiation, fetch/upload flows, and
  safe local integration points.
- [x] Integration commands
  Add `merge(...)` and `clone(...)` once remote transport and local commit/index
  plumbing are stable enough to support them cleanly.
- [x] Follow-up ergonomics
  Expand pathspec handling, ignore integration, reflog support, `stash(...)`,
  author/date overrides, and other quality-of-life behaviors after the basic
  flow works.

### Next roadmap

- [x] Merge and patch completeness
  Support unrelated histories, binary patch application, richer file mode
  transitions, and better non-text fallbacks for `merge(...)` and `apply(...)`.
- [x] Remote refspec and transport parity
  Expand `push(...)` / `fetch(...)` refspec handling with wildcard and delete
  flows, then grow beyond filesystem remotes with transport abstraction that
  can support HTTP and SSH later.
- [x] Stash and recovery workflows
  Build on `stash(...)` / `stashApply(...)` with list/drop/pop style helpers,
  better recovery flows, and deeper reflog-oriented ergonomics.
- [x] Ref and revision ergonomics
  Add focused APIs for tags, richer revision selectors, and higher-level ref
  listing/query helpers without collapsing back into shelling out to `git`.
- [x] Conflict and index parity
  Preserve and expose more of Git's conflicted index model so merge, apply,
  stash, and future recovery APIs can round-trip unresolved states cleanly.
- [x] Compatibility and fixture depth
  Broaden test coverage around SHA-256 repositories, packed-only repositories,
  larger fixture graphs, and cross-platform filesystem edge cases.

## Benchmarking

For a quick local sync benchmark against a generated packed filesystem remote:

```bash
dart run tool/benchmark_remote_sync.dart --commits 50 --rounds 5
```

The script creates temporary repositories, builds a deeper history, optionally
packs the remote object store, and reports average/min/max timings for
`fetch(...)` and `clone(...)`.

## Contributing

Commit messages should be written in English and follow the Conventional
Commits format described in [CONTRIBUTING.md](./CONTRIBUTING.md).
