import 'dart:io';
import 'dart:typed_data';

import 'package:git_core/git_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('GitObjectId', () {
    test('accepts SHA-1 values', () {
      final objectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef01234567',
      );

      expect(objectId.isSha1, isTrue);
      expect(objectId.isSha256, isFalse);
    });

    test('accepts SHA-256 values', () {
      final objectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      );

      expect(objectId.isSha1, isFalse);
      expect(objectId.isSha256, isTrue);
    });

    test('rejects malformed values', () {
      expect(
        () => GitObjectId.fromHex('not-a-valid-oid'),
        throwsFormatException,
      );
    });

    test('computes SHA-1 ids from loose object bytes', () {
      final object = GitObject.blob('hello'.codeUnits);

      expect(
        object.id().hex,
        'b6fc4c620b67d95f953a5c1c1230aaab5db5a1b0',
      );
    });

    test('computes SHA-256 ids from loose object bytes', () {
      final object = GitObject.blob('hello'.codeUnits);

      expect(
        object.id(algorithm: GitHashAlgorithm.sha256).hex,
        '8aec4e4876f854f688d0ebfc8f37598f38e5fd6903cccc850ca36591175aeb60',
      );
    });
  });

  group('GitLooseObjectCodec', () {
    test('encodes a loose object header and payload', () {
      final object = GitObject.blob('hello'.codeUnits);
      final encoded = const GitLooseObjectCodec().encode(object);

      expect(
        encoded,
        orderedEquals(
          Uint8List.fromList([
            ...'blob 5'.codeUnits,
            0,
            ...'hello'.codeUnits,
          ]),
        ),
      );
    });

    test('decodes a loose object header and payload', () {
      final decoded = const GitLooseObjectCodec().decode([
        ...'commit 11'.codeUnits,
        0,
        ...'hello world'.codeUnits,
      ]);

      expect(decoded.type, GitObjectType.commit);
      expect(decoded.size, 11);
      expect(decoded.bytes, orderedEquals('hello world'.codeUnits));
    });

    test('rejects malformed headers', () {
      expect(
        () => const GitLooseObjectCodec().decode('blob 5hello'.codeUnits),
        throwsFormatException,
      );
    });

    test('rejects size mismatches', () {
      expect(
        () => const GitLooseObjectCodec().decode([
          ...'blob 3'.codeUnits,
          0,
          ...'hello'.codeUnits,
        ]),
        throwsFormatException,
      );
    });
  });

  group('GitRepository', () {
    test('builds work tree layout paths', () {
      final repository = GitRepository.workTree('/tmp/example');

      expect(repository.bare, isFalse);
      expect(repository.gitDirectoryPath, '/tmp/example/.git');
      expect(repository.headFilePath, '/tmp/example/.git/HEAD');
      expect(repository.objectDirectoryPath, '/tmp/example/.git/objects');
      expect(repository.referenceDirectoryPath, '/tmp/example/.git/refs');
    });

    test('builds bare layout paths', () {
      final repository = GitRepository.bare('/tmp/example.git');

      expect(repository.bare, isTrue);
      expect(repository.gitDirectoryPath, '/tmp/example.git');
      expect(repository.objectDirectoryPath, '/tmp/example.git/objects');
    });

    test('validates repository layout', () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'git_core_repo_valid_',
      );
      addTearDown(() => tempDirectory.delete(recursive: true));

      final gitDirectory = Directory(p.join(tempDirectory.path, '.git'));
      await Directory(p.join(gitDirectory.path, 'objects')).create(
        recursive: true,
      );
      await Directory(p.join(gitDirectory.path, 'refs')).create(
        recursive: true,
      );
      await File(p.join(gitDirectory.path, 'HEAD')).writeAsString(
        'ref: refs/heads/main\n',
      );

      final repository = GitRepository.workTree(tempDirectory.path);

      expect(await repository.isValid(), isTrue);
    });

    test('discovers a work tree repository from a nested directory', () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'git_core_repo_discover_',
      );
      addTearDown(() => tempDirectory.delete(recursive: true));

      final gitDirectory = Directory(p.join(tempDirectory.path, '.git'));
      await Directory(p.join(gitDirectory.path, 'objects')).create(
        recursive: true,
      );
      await Directory(p.join(gitDirectory.path, 'refs')).create(
        recursive: true,
      );
      await File(p.join(gitDirectory.path, 'HEAD')).writeAsString(
        'ref: refs/heads/main\n',
      );

      final nestedDirectory = await Directory(
        p.join(tempDirectory.path, 'lib', 'src'),
      ).create(recursive: true);

      final repository = await GitRepository.discover(nestedDirectory.path);

      expect(repository, isNotNull);
      expect(repository!.bare, isFalse);
      expect(repository.path, p.normalize(p.absolute(tempDirectory.path)));
      expect(
        repository.gitDirectoryPath,
        p.join(p.normalize(p.absolute(tempDirectory.path)), '.git'),
      );
    });

    test('discovers a bare repository', () async {
      final bareDirectory = await Directory.systemTemp.createTemp(
        'git_core_bare_repo_',
      );
      addTearDown(() => bareDirectory.delete(recursive: true));

      await Directory(p.join(bareDirectory.path, 'objects')).create(
        recursive: true,
      );
      await Directory(p.join(bareDirectory.path, 'refs')).create(
        recursive: true,
      );
      await File(p.join(bareDirectory.path, 'HEAD')).writeAsString(
        'ref: refs/heads/main\n',
      );

      final repository = await GitRepository.discover(bareDirectory.path);

      expect(repository, isNotNull);
      expect(repository!.bare, isTrue);
      expect(repository.path, p.normalize(bareDirectory.path));
    });

    test('discovers a linked work tree through a .git file', () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'git_core_linked_worktree_',
      );
      addTearDown(() => tempDirectory.delete(recursive: true));

      final workTree = await Directory(
        p.join(tempDirectory.path, 'worktree'),
      ).create();
      final actualGitDirectory = await Directory(
        p.join(tempDirectory.path, 'shared', 'main.git'),
      ).create(recursive: true);

      await Directory(p.join(actualGitDirectory.path, 'objects')).create();
      await Directory(p.join(actualGitDirectory.path, 'refs')).create();
      await File(p.join(actualGitDirectory.path, 'HEAD')).writeAsString(
        'ref: refs/heads/main\n',
      );

      final relativeGitPath = p.relative(
        actualGitDirectory.path,
        from: workTree.path,
      );
      await File(p.join(workTree.path, '.git')).writeAsString(
        'gitdir: $relativeGitPath\n',
      );

      final repository = await GitRepository.discover(workTree.path);

      expect(repository, isNotNull);
      expect(repository!.bare, isFalse);
      expect(repository.path, p.normalize(p.absolute(workTree.path)));
      expect(
        repository.gitDirectoryPath,
        p.normalize(p.absolute(actualGitDirectory.path)),
      );
    });

    test('returns null when no repository is found', () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'git_core_missing_repo_',
      );
      addTearDown(() => tempDirectory.delete(recursive: true));

      final repository = await GitRepository.discover(tempDirectory.path);

      expect(repository, isNull);
    });

    test('writes and reads a loose object in a work tree repository', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      final object = GitObject.blob('hello'.codeUnits);

      final objectId = await repository.writeLooseObject(object);
      final objectPath = repository.resolveLooseObjectPath(objectId);
      final restored = await repository.readLooseObject(objectId);

      expect(objectId.hex, 'b6fc4c620b67d95f953a5c1c1230aaab5db5a1b0');
      expect(await File(objectPath).exists(), isTrue);
      expect(restored, isNotNull);
      expect(restored!.type, GitObjectType.blob);
      expect(restored.bytes, orderedEquals('hello'.codeUnits));
    });

    test('returns null when a loose object file does not exist', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      final missingObjectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef01234567',
      );

      final restored = await repository.readLooseObject(missingObjectId);

      expect(restored, isNull);
    });

    test('writes and reads a direct reference', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      final objectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef01234567',
      );
      final reference = GitReference.direct('refs/heads/main', objectId);

      await repository.writeReference(reference);
      final restored = await repository.readReference('refs/heads/main');

      expect(restored, isNotNull);
      expect(restored!.isDirect, isTrue);
      expect(restored.objectId, objectId);
    });

    test('writes and reads a symbolic reference', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      final reference = GitReference.symbolic('HEAD', 'refs/heads/main');

      await repository.writeReference(reference);
      final restored = await repository.readReference('HEAD');

      expect(restored, isNotNull);
      expect(restored!.isSymbolic, isTrue);
      expect(restored.targetReferenceName, 'refs/heads/main');
    });

    test('resolves a symbolic reference chain to an object id', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      final objectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef01234567',
      );

      await repository.writeReference(
        GitReference.direct('refs/heads/main', objectId),
      );
      await repository.writeReference(
        GitReference.symbolic('HEAD', 'refs/heads/main'),
      );

      final resolved = await repository.resolveReferenceObjectId('HEAD');

      expect(resolved, objectId);
    });

    test('deletes a stored reference', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await repository.writeReference(
        GitReference.symbolic('HEAD', 'refs/heads/main'),
      );

      final deleted = await repository.deleteReference('HEAD');
      final restored = await repository.readReference('HEAD');

      expect(deleted, isTrue);
      expect(restored, isNull);
    });

    test('returns false when deleting a missing reference', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;

      expect(await repository.deleteReference('refs/heads/missing'), isFalse);
    });

    test('detects symbolic reference cycles during resolution', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await repository.writeReference(
        GitReference.symbolic('HEAD', 'refs/heads/main'),
      );
      await repository.writeReference(
        GitReference.symbolic('refs/heads/main', 'HEAD'),
      );

      expect(
        repository.resolveReferenceObjectId('HEAD'),
        throwsStateError,
      );
    });
  });

  group('GitReference', () {
    test('builds direct references', () {
      final objectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef01234567',
      );
      final reference = GitReference.direct('refs/heads/main', objectId);

      expect(reference.isDirect, isTrue);
      expect(reference.isSymbolic, isFalse);
    });

    test('builds symbolic references', () {
      final reference = GitReference.symbolic('HEAD', 'refs/heads/main');

      expect(reference.isDirect, isFalse);
      expect(reference.isSymbolic, isTrue);
      expect(reference.name, 'HEAD');
    });

    test('normalizes reference names', () {
      final reference = GitReference.symbolic(' HEAD ', 'refs/heads/main');

      expect(reference.name, 'HEAD');
    });
  });
}

Future<({GitRepository repository, Directory workTree})>
    _createWorkTreeRepository() async {
  final tempDirectory = await Directory.systemTemp.createTemp(
    'git_core_repo_fixture_',
  );
  await _createRepositoryLayout(p.join(tempDirectory.path, '.git'));
  return (
    repository: GitRepository.workTree(tempDirectory.path),
    workTree: tempDirectory,
  );
}

Future<void> _createRepositoryLayout(String gitDirectoryPath) async {
  final gitDirectory = Directory(gitDirectoryPath);
  await Directory(p.join(gitDirectory.path, 'objects')).create(recursive: true);
  await Directory(p.join(gitDirectory.path, 'refs')).create(recursive: true);
  await File(p.join(gitDirectory.path, 'HEAD')).writeAsString(
    'ref: refs/heads/main\n',
  );
}
