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
value objects and repository layout rather than porcelain commands.

## Initial API

```dart
import 'package:git_core/git_core.dart';

final repo = GitRepository.workTree('/projects/example');
final head = GitReference.symbolic('HEAD', 'refs/heads/main');
final oid = GitObjectId.fromHex(
  '0123456789abcdef0123456789abcdef01234567',
);

print(repo.gitDirectoryPath);
print(head.name);
print(oid.hex);
```

## Roadmap

- add repository discovery and validation
- add loose object encoding and decoding
- add ref storage APIs
- add commit and tree parsing
- add packfile support

## Contributing

Commit messages should be written in English and follow the Conventional
Commits format described in [CONTRIBUTING.md](./CONTRIBUTING.md).
