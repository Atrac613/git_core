# git_core

A pure Dart foundation for reading and writing Git repositories and objects.

`git_core` is intended to grow from Git plumbing primitives upward:

- repository layout and discovery
- object ids and object typing
- loose object read/write
- refs and symbolic refs
- packfile support

## Status

This package is in the early scaffold stage. The current API focuses on stable
value objects, repository layout, repository discovery, and loose object
read/write plus file-based ref storage, commit/tree parsing, and packfile
encoding/decoding rather than porcelain commands.

## Initial API

```dart
import 'package:git_core/git_core.dart';

final repo = await GitRepository.discover('/projects/example/lib');
final object = GitObject.blob('hello'.codeUnits);
final head = GitReference.symbolic('HEAD', 'refs/heads/main');
final pack = GitPack(entries: [GitPackObjectEntry(object)]);

print(repo?.gitDirectoryPath);
print(object.id().hex);
print(const GitPackCodec().encode(pack).length);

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

- add delta application for pack entries
- add pack index support

## Contributing

Commit messages should be written in English and follow the Conventional
Commits format described in [CONTRIBUTING.md](./CONTRIBUTING.md).
