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
framing rather than porcelain commands.

## Initial API

```dart
import 'package:git_core/git_core.dart';

final repo = await GitRepository.discover('/projects/example/lib');
final object = GitObject.blob('hello'.codeUnits);
final encoded = const GitLooseObjectCodec().encode(object);
final head = GitReference.symbolic('HEAD', 'refs/heads/main');

print(repo?.gitDirectoryPath);
print(object.id().hex);
print(encoded.length);
print(head.name);
```

## Roadmap

- add loose object repository read/write
- add ref storage APIs
- add commit and tree parsing
- add packfile support

## Contributing

Commit messages should be written in English and follow the Conventional
Commits format described in [CONTRIBUTING.md](./CONTRIBUTING.md).
