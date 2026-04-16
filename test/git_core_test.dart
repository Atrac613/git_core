import 'dart:convert';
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

    test('round-trips raw digest bytes', () {
      final objectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef01234567',
      );

      expect(
        GitObjectId.fromBytes(objectId.toBytes()),
        objectId,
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

  group('GitTreeCodec', () {
    test('encodes and decodes tree entries', () {
      final entry = GitTreeEntry.utf8(
        mode: '100644',
        name: 'README.md',
        objectId: GitObjectId.fromHex(
          '0123456789abcdef0123456789abcdef01234567',
        ),
      );

      final encoded = const GitTreeCodec().encode([entry]);
      final decoded = const GitTreeCodec().decode(encoded);

      expect(decoded, hasLength(1));
      expect(decoded.first.mode, '100644');
      expect(decoded.first.utf8Name, 'README.md');
      expect(decoded.first.objectId, entry.objectId);
    });

    test('decodes sha256 tree entries when requested', () {
      final entry = GitTreeEntry.utf8(
        mode: '100644',
        name: 'hello.txt',
        objectId: GitObjectId.fromHex(
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        ),
      );

      final codec = const GitTreeCodec(algorithm: GitHashAlgorithm.sha256);
      final decoded = codec.decode(codec.encode([entry]));

      expect(decoded.single.objectId, entry.objectId);
    });
  });

  group('GitCommitCodec', () {
    test('decodes a commit object', () {
      final decoded = const GitCommitCodec().decode(
        utf8.encode(
          'tree 0123456789abcdef0123456789abcdef01234567\n'
          'parent 89abcdef0123456789abcdef0123456789abcdef\n'
          'author Alice Example <alice@example.com> 1700000000 +0900\n'
          'committer Bob Example <bob@example.com> 1700000001 +0900\n'
          '\n'
          'Initial commit\n',
        ),
      );

      expect(
        decoded.tree,
        GitObjectId.fromHex('0123456789abcdef0123456789abcdef01234567'),
      );
      expect(
        decoded.parents,
        [
          GitObjectId.fromHex('89abcdef0123456789abcdef0123456789abcdef'),
        ],
      );
      expect(decoded.author.name, 'Alice Example');
      expect(decoded.committer.email, 'bob@example.com');
      expect(decoded.message, 'Initial commit\n');
    });

    test('encodes and decodes extra multi-line headers', () {
      final commit = GitCommit(
        tree: GitObjectId.fromHex('0123456789abcdef0123456789abcdef01234567'),
        parents: const [],
        author: const GitCommitSignature(
          name: 'Alice Example',
          email: 'alice@example.com',
          timestampSeconds: 1700000000,
          timezoneOffset: '+0900',
        ),
        committer: const GitCommitSignature(
          name: 'Bob Example',
          email: 'bob@example.com',
          timestampSeconds: 1700000001,
          timezoneOffset: '+0900',
        ),
        message: 'hello\n',
        extraHeaders: const [
          GitCommitHeader('encoding', 'UTF-8'),
          GitCommitHeader('gpgsig', 'line1\nline2'),
        ],
      );

      final decoded = const GitCommitCodec().decode(
        const GitCommitCodec().encode(commit),
      );

      expect(decoded.tree, commit.tree);
      expect(decoded.author.email, commit.author.email);
      expect(decoded.extraHeaders, hasLength(2));
      expect(decoded.extraHeaders.first.name, 'encoding');
      expect(decoded.extraHeaders.first.value, 'UTF-8');
      expect(decoded.extraHeaders.last.name, 'gpgsig');
      expect(decoded.extraHeaders.last.value, 'line1\nline2');
      expect(decoded.message, 'hello\n');
    });
  });

  group('GitDeltaCodec', () {
    test('encodes and decodes delta instructions', () {
      final delta = GitDelta(
        baseSize: 5,
        resultSize: 11,
        instructions: [
          const GitDeltaCopyInstruction(offset: 0, size: 5),
          GitDeltaInsertInstruction(' world'.codeUnits),
        ],
      );

      final codec = const GitDeltaCodec();
      final decoded = codec.decode(codec.encode(delta));

      expect(decoded.baseSize, 5);
      expect(decoded.resultSize, 11);
      expect(decoded.instructions, hasLength(2));
      expect(decoded.instructions.first, isA<GitDeltaCopyInstruction>());
      expect(decoded.instructions.last, isA<GitDeltaInsertInstruction>());
    });

    test('applies delta instructions to reconstruct an object', () {
      final deltaBytes = const GitDeltaCodec().encode(
        GitDelta(
          baseSize: 5,
          resultSize: 11,
          instructions: [
            const GitDeltaCopyInstruction(offset: 0, size: 5),
            GitDeltaInsertInstruction(' world'.codeUnits),
          ],
        ),
      );

      final restored =
          const GitDeltaCodec().apply('hello'.codeUnits, deltaBytes);

      expect(restored, orderedEquals('hello world'.codeUnits));
    });
  });

  group('GitIndexCodec', () {
    test('encodes and decodes a version 2 index with extensions', () {
      final index = GitIndex(
        entries: [
          GitIndexEntry(
            ctimeSeconds: 1700000000,
            ctimeNanoseconds: 123,
            mtimeSeconds: 1700000001,
            mtimeNanoseconds: 456,
            device: 1,
            inode: 2,
            mode: 0x81a4,
            userId: 501,
            groupId: 20,
            fileSize: 128,
            objectId: GitObjectId.fromHex(
              '0123456789abcdef0123456789abcdef01234567',
            ),
            path: 'README.md',
          ),
          GitIndexEntry(
            ctimeSeconds: 1700000002,
            ctimeNanoseconds: 789,
            mtimeSeconds: 1700000003,
            mtimeNanoseconds: 321,
            device: 3,
            inode: 4,
            mode: 0x81ed,
            userId: 501,
            groupId: 20,
            fileSize: 256,
            objectId: GitObjectId.fromHex(
              '89abcdef0123456789abcdef0123456789abcdef',
            ),
            path: 'lib/main.dart',
          ),
        ],
        extensions: [
          GitIndexExtension(signature: 'TREE', data: [1, 2, 3]),
        ],
      );

      final decoded = const GitIndexCodec().decode(
        const GitIndexCodec().encode(index),
      );

      expect(decoded.version, 2);
      expect(decoded.checksumAlgorithm, GitHashAlgorithm.sha1);
      expect(decoded.objectCount, 2);
      expect(decoded.checksum, isNotNull);
      expect(decoded.entryForPath('README.md'), isNotNull);
      expect(decoded.entryForPath('lib/main.dart')!.mode, 0x81ed);
      expect(decoded.extensions, hasLength(1));
      expect(decoded.extensions.single.signature, 'TREE');
      expect(decoded.extensions.single.data, orderedEquals([1, 2, 3]));
    });

    test('supports version 3 extended entry flags with sha256 object ids', () {
      final index = GitIndex(
        version: 3,
        checksumAlgorithm: GitHashAlgorithm.sha256,
        entries: [
          GitIndexEntry(
            ctimeSeconds: 1700000000,
            ctimeNanoseconds: 1,
            mtimeSeconds: 1700000001,
            mtimeNanoseconds: 2,
            device: 5,
            inode: 6,
            mode: 0x81a4,
            userId: 1000,
            groupId: 1000,
            fileSize: 12,
            objectId: GitObjectId.fromHex(
              '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
            ),
            path: 'lib/src/git_index.dart',
            skipWorktree: true,
            intentToAdd: true,
          ),
        ],
      );

      final codec = const GitIndexCodec(
        checksumAlgorithm: GitHashAlgorithm.sha256,
      );
      final decoded = codec.decode(codec.encode(index));

      expect(decoded.version, 3);
      expect(decoded.checksumAlgorithm, GitHashAlgorithm.sha256);
      expect(decoded.checksum!.isSha256, isTrue);
      expect(decoded.entries.single.skipWorktree, isTrue);
      expect(decoded.entries.single.intentToAdd, isTrue);
      expect(decoded.entries.single.objectId.isSha256, isTrue);
    });
  });

  group('GitPackCodec', () {
    test('encodes and decodes a pack with non-delta objects', () {
      final pack = GitPack(
        entries: [
          GitPackObjectEntry(GitObject.blob('hello'.codeUnits)),
          GitPackObjectEntry(
              GitObject.commit('tree deadbeef\n\nmsg\n'.codeUnits)),
        ],
      );

      final encoded = const GitPackCodec().encode(pack);
      final decoded = const GitPackCodec().decode(encoded);

      expect(decoded.version, 2);
      expect(decoded.checksumAlgorithm, GitHashAlgorithm.sha1);
      expect(decoded.checksum, isNotNull);
      expect(decoded.entries, hasLength(2));
      expect(decoded.entries.first.offset, 12);
      expect(decoded.entries.last.offset, greaterThan(12));
      expect(
        (decoded.entries.first as GitPackObjectEntry).object.bytes,
        orderedEquals('hello'.codeUnits),
      );
      expect(
        (decoded.entries.last as GitPackObjectEntry).object.type,
        GitObjectType.commit,
      );
    });

    test('encodes and decodes delta pack entries', () {
      final deltaBytes = const GitDeltaCodec().encode(
        GitDelta(
          baseSize: 5,
          resultSize: 11,
          instructions: [
            const GitDeltaCopyInstruction(offset: 0, size: 5),
            GitDeltaInsertInstruction(' world'.codeUnits),
          ],
        ),
      );

      final pack = GitPack(
        entries: [
          GitPackOffsetDeltaEntry(
            baseOffsetDistance: 12,
            deltaBytes: deltaBytes,
            objectSize: 11,
          ),
          GitPackReferenceDeltaEntry(
            baseObjectId: GitObjectId.fromHex(
              '0123456789abcdef0123456789abcdef01234567',
            ),
            deltaBytes: deltaBytes,
            objectSize: 11,
          ),
        ],
      );

      final decoded = const GitPackCodec().decode(
        const GitPackCodec().encode(pack),
      );

      expect(decoded.entries, hasLength(2));

      final offsetDelta = decoded.entries.first as GitPackOffsetDeltaEntry;
      expect(offsetDelta.baseOffsetDistance, 12);
      expect(
        offsetDelta.deltaBytes,
        orderedEquals(deltaBytes),
      );
      expect(
        const GitDeltaCodec().apply('hello'.codeUnits, offsetDelta.deltaBytes),
        orderedEquals('hello world'.codeUnits),
      );

      final referenceDelta = decoded.entries.last as GitPackReferenceDeltaEntry;
      expect(
        referenceDelta.baseObjectId,
        GitObjectId.fromHex('0123456789abcdef0123456789abcdef01234567'),
      );
      expect(
        referenceDelta.deltaBytes,
        orderedEquals(deltaBytes),
      );
    });

    test('supports sha256 pack checksums', () {
      final pack = GitPack(
        checksumAlgorithm: GitHashAlgorithm.sha256,
        entries: [
          GitPackObjectEntry(GitObject.blob('hello'.codeUnits)),
        ],
      );

      final decoded = const GitPackCodec(
        checksumAlgorithm: GitHashAlgorithm.sha256,
      ).decode(
        const GitPackCodec(checksumAlgorithm: GitHashAlgorithm.sha256)
            .encode(pack),
      );

      expect(decoded.checksumAlgorithm, GitHashAlgorithm.sha256);
      expect(decoded.checksum!.isSha256, isTrue);
    });
  });

  group('GitPackIndexCodec', () {
    test('builds and round-trips an index for a pack file', () {
      final blob = GitObject.blob('hello'.codeUnits);
      final commit = GitObject.commit('tree deadbeef\n\nmsg\n'.codeUnits);
      final pack = GitPack(
        entries: [
          GitPackObjectEntry(blob),
          GitPackObjectEntry(commit),
        ],
      );

      final packBytes = const GitPackCodec().encode(pack);
      final index = const GitPackIndexCodec().build(
        packBytes,
        objectIdsInPackOrder: [
          blob.id(),
          commit.id(),
        ],
      );
      final decoded = const GitPackIndexCodec().decode(
        const GitPackIndexCodec().encode(index),
      );

      expect(index.packChecksum, isNotNull);
      expect(index.checksum, isNotNull);
      expect(decoded.checksumAlgorithm, GitHashAlgorithm.sha1);
      expect(decoded.packChecksum, index.packChecksum);
      expect(decoded.checksum, index.checksum);
      expect(decoded.objectCount, 2);
      expect(
        decoded.entries.map((entry) => entry.objectId.hex).toList(),
        orderedEquals(([blob.id().hex, commit.id().hex]..sort())),
      );

      final blobEntry = decoded.entryForObjectId(blob.id());
      expect(blobEntry, isNotNull);
      expect(blobEntry!.offset, 12);
      expect(blobEntry.crc32, isPositive);

      final commitEntry = decoded.entryForObjectId(commit.id());
      expect(commitEntry, isNotNull);
      expect(commitEntry!.offset, greaterThan(blobEntry.offset));
      expect(commitEntry.crc32, isPositive);
    });

    test('encodes and decodes large offsets', () {
      final index = GitPackIndex(
        entries: [
          GitPackIndexEntry(
            objectId: GitObjectId.fromHex(
              '0123456789abcdef0123456789abcdef01234567',
            ),
            offset: 0x80000005,
            crc32: 0x12345678,
          ),
          GitPackIndexEntry(
            objectId: GitObjectId.fromHex(
              '89abcdef0123456789abcdef0123456789abcdef',
            ),
            offset: 12,
            crc32: 0x9abcdef0,
          ),
        ],
        packChecksum: GitObjectId.fromHex(
          'fedcba9876543210fedcba9876543210fedcba98',
        ),
      );

      final decoded = const GitPackIndexCodec().decode(
        const GitPackIndexCodec().encode(index),
      );

      expect(decoded.entries.first.offset, 0x80000005);
      expect(decoded.entries.first.crc32, 0x12345678);
      expect(decoded.entries.last.offset, 12);
      expect(decoded.entries.last.crc32, 0x9abcdef0);
    });

    test('supports sha256 pack indexes', () {
      final object = GitObject.blob('hello'.codeUnits);
      final pack = GitPack(
        checksumAlgorithm: GitHashAlgorithm.sha256,
        entries: [
          GitPackObjectEntry(object),
        ],
      );

      final packBytes = const GitPackCodec(
        checksumAlgorithm: GitHashAlgorithm.sha256,
      ).encode(pack);
      final index = const GitPackIndexCodec(
        checksumAlgorithm: GitHashAlgorithm.sha256,
      ).build(
        packBytes,
        objectIdsInPackOrder: [
          object.id(algorithm: GitHashAlgorithm.sha256),
        ],
      );
      final decoded = const GitPackIndexCodec(
        checksumAlgorithm: GitHashAlgorithm.sha256,
      ).decode(
        const GitPackIndexCodec(checksumAlgorithm: GitHashAlgorithm.sha256)
            .encode(index),
      );

      expect(decoded.checksumAlgorithm, GitHashAlgorithm.sha256);
      expect(decoded.packChecksum!.isSha256, isTrue);
      expect(decoded.checksum!.isSha256, isTrue);
      expect(
        decoded.entryForObjectId(
          object.id(algorithm: GitHashAlgorithm.sha256),
        ),
        isNotNull,
      );
    });
  });

  group('GitPackResolver', () {
    test('resolves offset deltas using decoded pack offsets', () async {
      final baseObject = GitObject.blob('hello'.codeUnits);
      final deltaBytes = const GitDeltaCodec().encode(
        GitDelta(
          baseSize: 5,
          resultSize: 11,
          instructions: [
            const GitDeltaCopyInstruction(offset: 0, size: 5),
            GitDeltaInsertInstruction(' world'.codeUnits),
          ],
        ),
      );
      final pack = GitPack(
        entries: [
          GitPackObjectEntry(baseObject, offset: 12),
          GitPackOffsetDeltaEntry(
            baseOffsetDistance: 8,
            deltaBytes: deltaBytes,
            objectSize: 11,
            offset: 20,
          ),
        ],
      );

      final resolved = await const GitPackResolver().resolve(pack);

      expect(resolved, hasLength(2));
      expect(
        resolved.last.object.bytes,
        orderedEquals('hello world'.codeUnits),
      );
      expect(resolved.last.object.type, GitObjectType.blob);
    });

    test('resolves thin packs through an external base resolver', () async {
      final baseObject = GitObject.blob('hello'.codeUnits);
      final deltaBytes = const GitDeltaCodec().encode(
        GitDelta(
          baseSize: 5,
          resultSize: 11,
          instructions: [
            const GitDeltaCopyInstruction(offset: 0, size: 5),
            GitDeltaInsertInstruction(' world'.codeUnits),
          ],
        ),
      );
      final pack = GitPack(
        entries: [
          GitPackReferenceDeltaEntry(
            baseObjectId: baseObject.id(),
            deltaBytes: deltaBytes,
            objectSize: 11,
            offset: 12,
          ),
        ],
      );

      final resolved = await const GitPackResolver().resolve(
        pack,
        externalBaseResolver: (objectId) {
          if (objectId == baseObject.id()) {
            return baseObject;
          }
          return null;
        },
      );

      expect(resolved, hasLength(1));
      expect(
        resolved.single.object.bytes,
        orderedEquals('hello world'.codeUnits),
      );
      expect(
        resolved.single.objectId,
        GitObject.blob('hello world'.codeUnits).id(),
      );
    });
  });

  group('GitRepository', () {
    test('builds work tree layout paths', () {
      final repository = GitRepository.workTree('/tmp/example');

      expect(repository.bare, isFalse);
      expect(repository.gitDirectoryPath, '/tmp/example/.git');
      expect(repository.headFilePath, '/tmp/example/.git/HEAD');
      expect(repository.indexFilePath, '/tmp/example/.git/index');
      expect(repository.objectDirectoryPath, '/tmp/example/.git/objects');
      expect(repository.referenceDirectoryPath, '/tmp/example/.git/refs');
    });

    test('builds bare layout paths', () {
      final repository = GitRepository.bare('/tmp/example.git');

      expect(repository.bare, isTrue);
      expect(repository.gitDirectoryPath, '/tmp/example.git');
      expect(repository.indexFilePath, '/tmp/example.git/index');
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

    test('writes and reads a git index file', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      final index = GitIndex(
        entries: [
          GitIndexEntry(
            ctimeSeconds: 1700000000,
            ctimeNanoseconds: 10,
            mtimeSeconds: 1700000001,
            mtimeNanoseconds: 20,
            device: 1,
            inode: 2,
            mode: 0x81a4,
            userId: 501,
            groupId: 20,
            fileSize: 5,
            objectId: GitObjectId.fromHex(
              '0123456789abcdef0123456789abcdef01234567',
            ),
            path: 'README.md',
          ),
        ],
      );

      await repository.writeIndex(index);
      final restored = await repository.readIndex();

      expect(await File(repository.indexFilePath).exists(), isTrue);
      expect(restored, isNotNull);
      expect(restored!.entryForPath('README.md'), isNotNull);
      expect(restored.checksum, isNotNull);
    });

    test('returns null when the git index file does not exist', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;

      expect(await repository.readIndex(), isNull);
    });

    test('creates an index entry from a working tree file', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello',
      );

      final entry = await repository.createIndexEntryFromWorkTreePath(
        'README.md',
      );

      expect(entry.path, 'README.md');
      expect(entry.mode, GitIndexEntry.regularFileMode);
      expect(entry.fileSize, 5);
      expect(entry.objectId.hex, 'b6fc4c620b67d95f953a5c1c1230aaab5db5a1b0');
      expect(
        await File(repository.resolveLooseObjectPath(entry.objectId)).exists(),
        isTrue,
      );
    });

    test('stages a working tree file into the git index', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello',
      );

      final index = await repository.stageWorkTreePath('README.md');
      final restored = await repository.readIndex();

      expect(index.entryForPath('README.md'), isNotNull);
      expect(restored, isNotNull);
      expect(restored!.entryForPath('README.md')!.objectId,
          index.entries.single.objectId);
    });

    test('writes a tree object from staged index entries', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello',
      );
      await Directory(p.join(fixture.workTree.path, 'lib')).create();
      await File(p.join(fixture.workTree.path, 'lib', 'main.dart'))
          .writeAsString('void main() {}\n');

      await repository.stageWorkTreePath('README.md');
      final index = await repository.stageWorkTreePath('lib/main.dart');
      final rootTreeId = await repository.writeTreeFromIndex(index);

      final rootTreeObject = await repository.readLooseObject(rootTreeId);
      final rootEntries = const GitTreeCodec().decode(rootTreeObject!.bytes);

      expect(rootEntries, hasLength(2));
      expect(rootEntries.first.utf8Name, 'README.md');
      expect(rootEntries.last.utf8Name, 'lib');
      expect(rootEntries.last.mode, '040000');

      final nestedTreeObject = await repository.readLooseObject(
        rootEntries.last.objectId,
      );
      final nestedEntries =
          const GitTreeCodec().decode(nestedTreeObject!.bytes);

      expect(nestedEntries, hasLength(1));
      expect(nestedEntries.single.utf8Name, 'main.dart');
      expect(nestedEntries.single.mode, '100644');
    });

    test('writes a commit object from a tree', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello',
      );

      final index = await repository.stageWorkTreePath('README.md');
      final treeId = await repository.writeTreeFromIndex(index);
      final commitId = await repository.writeCommitFromTree(
        treeId,
        author: const GitCommitSignature(
          name: 'Alice Example',
          email: 'alice@example.com',
          timestampSeconds: 1700000000,
          timezoneOffset: '+0900',
        ),
        message: 'Initial commit\n',
      );

      final commitObject = await repository.readLooseObject(commitId);
      final commit = const GitCommitCodec().decode(commitObject!.bytes);

      expect(commit.tree, treeId);
      expect(commit.parents, isEmpty);
      expect(commit.author.name, 'Alice Example');
      expect(commit.message, 'Initial commit\n');
    });

    test('commits staged index entries and updates the current branch',
        () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      const signature = GitCommitSignature(
        name: 'Alice Example',
        email: 'alice@example.com',
        timestampSeconds: 1700000000,
        timezoneOffset: '+0900',
      );

      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello',
      );
      final firstIndex = await repository.stageWorkTreePath('README.md');
      final firstCommitId = await repository.commitIndex(
        firstIndex,
        author: signature,
        message: 'Initial commit\n',
      );

      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello world',
      );
      final secondIndex = await repository.stageWorkTreePath('README.md');
      final secondCommitId = await repository.commitIndex(
        secondIndex,
        author: const GitCommitSignature(
          name: 'Alice Example',
          email: 'alice@example.com',
          timestampSeconds: 1700000100,
          timezoneOffset: '+0900',
        ),
        message: 'Update README\n',
      );

      final headCommitId = await repository.resolveReferenceObjectId('HEAD');
      final branchReference = await repository.readReference('refs/heads/main');
      final secondCommitObject =
          await repository.readLooseObject(secondCommitId);
      final secondCommit =
          const GitCommitCodec().decode(secondCommitObject!.bytes);

      expect(headCommitId, secondCommitId);
      expect(branchReference, isNotNull);
      expect(branchReference!.objectId, secondCommitId);
      expect(secondCommit.parents, [firstCommitId]);
      expect(secondCommit.message, 'Update README\n');
    });

    test('adds directories and tracked deletions to the index', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await Directory(p.join(fixture.workTree.path, 'lib', 'src')).create(
        recursive: true,
      );
      await File(p.join(fixture.workTree.path, 'lib', 'main.dart'))
          .writeAsString('void main() {}\n');
      await File(p.join(fixture.workTree.path, 'lib', 'src', 'helper.dart'))
          .writeAsString('final answer = 42;\n');
      await File(p.join(fixture.workTree.path, 'obsolete.txt'))
          .writeAsString('old\n');

      await repository.add(['lib', 'obsolete.txt']);
      await File(p.join(fixture.workTree.path, 'obsolete.txt')).delete();
      final index = await repository.add(['obsolete.txt']);

      expect(index.entryForPath('lib/main.dart'), isNotNull);
      expect(index.entryForPath('lib/src/helper.dart'), isNotNull);
      expect(index.entryForPath('obsolete.txt'), isNull);
    });

    test('reports staged, unstaged, and untracked status entries', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      const author = GitCommitSignature(
        name: 'Alice Example',
        email: 'alice@example.com',
        timestampSeconds: 1700000000,
        timezoneOffset: '+0900',
      );

      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello\n',
      );
      await File(p.join(fixture.workTree.path, 'obsolete.txt')).writeAsString(
        'old\n',
      );
      await repository.add(['README.md', 'obsolete.txt']);
      await repository.commit(
        author: author,
        message: 'Initial commit\n',
      );

      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello staged\n',
      );
      await repository.add(['README.md']);
      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello staged and unstaged\n',
      );
      await File(p.join(fixture.workTree.path, 'obsolete.txt')).delete();
      await repository.add(['obsolete.txt']);
      await File(p.join(fixture.workTree.path, 'notes.txt')).writeAsString(
        'untracked\n',
      );

      final status = await repository.status();

      expect(status.isClean, isFalse);
      expect(status.hasStagedChanges, isTrue);
      expect(status.hasUnstagedChanges, isTrue);
      expect(
        status.entries,
        orderedEquals([
          isA<GitStatusEntry>()
              .having((entry) => entry.path, 'path', 'README.md')
              .having(
                (entry) => entry.indexStatus,
                'indexStatus',
                GitFileStatus.modified,
              )
              .having(
                (entry) => entry.workTreeStatus,
                'workTreeStatus',
                GitFileStatus.modified,
              ),
          isA<GitStatusEntry>()
              .having((entry) => entry.path, 'path', 'notes.txt')
              .having(
                (entry) => entry.indexStatus,
                'indexStatus',
                GitFileStatus.unchanged,
              )
              .having(
                (entry) => entry.workTreeStatus,
                'workTreeStatus',
                GitFileStatus.untracked,
              ),
          isA<GitStatusEntry>()
              .having((entry) => entry.path, 'path', 'obsolete.txt')
              .having(
                (entry) => entry.indexStatus,
                'indexStatus',
                GitFileStatus.deleted,
              )
              .having(
                (entry) => entry.workTreeStatus,
                'workTreeStatus',
                GitFileStatus.unchanged,
              ),
        ]),
      );
    });

    test('commits the current index through the porcelain helper', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      const author = GitCommitSignature(
        name: 'Alice Example',
        email: 'alice@example.com',
        timestampSeconds: 1700000000,
        timezoneOffset: '+0900',
      );

      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello\n',
      );
      await repository.add(['README.md']);

      final commitId = await repository.commit(
        author: author,
        message: 'Initial commit\n',
      );
      final headCommitId = await repository.resolveReferenceObjectId('HEAD');
      final status = await repository.status();

      expect(commitId, headCommitId);
      expect(status.isClean, isTrue);
    });

    test('rejects porcelain commits without staged changes', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello\n',
      );
      await repository.add(['README.md']);
      await repository.commit(
        author: const GitCommitSignature(
          name: 'Alice Example',
          email: 'alice@example.com',
          timestampSeconds: 1700000000,
          timezoneOffset: '+0900',
        ),
        message: 'Initial commit\n',
      );

      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello\n',
      );

      expect(
        repository.commit(
          author: const GitCommitSignature(
            name: 'Alice Example',
            email: 'alice@example.com',
            timestampSeconds: 1700000100,
            timezoneOffset: '+0900',
          ),
          message: 'No-op commit\n',
        ),
        throwsStateError,
      );
    });

    test('lists tracked and untracked files', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await Directory(p.join(fixture.workTree.path, 'lib')).create();
      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello\n',
      );
      await File(p.join(fixture.workTree.path, 'lib', 'main.dart'))
          .writeAsString('void main() {}\n');
      await File(p.join(fixture.workTree.path, 'notes.txt')).writeAsString(
        'untracked\n',
      );

      await repository.add(['README.md', 'lib/main.dart']);
      final entries = await repository.lsFiles(includeUntracked: true);

      expect(
        entries,
        orderedEquals([
          isA<GitLsFilesEntry>()
              .having((entry) => entry.path, 'path', 'README.md')
              .having((entry) => entry.tracked, 'tracked', isTrue)
              .having((entry) => entry.untracked, 'untracked', isFalse),
          isA<GitLsFilesEntry>()
              .having((entry) => entry.path, 'path', 'lib/main.dart')
              .having((entry) => entry.tracked, 'tracked', isTrue)
              .having((entry) => entry.untracked, 'untracked', isFalse),
          isA<GitLsFilesEntry>()
              .having((entry) => entry.path, 'path', 'notes.txt')
              .having((entry) => entry.tracked, 'tracked', isFalse)
              .having((entry) => entry.untracked, 'untracked', isTrue),
        ]),
      );
    });

    test('resolves revisions and parent traversals', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      const author = GitCommitSignature(
        name: 'Alice Example',
        email: 'alice@example.com',
        timestampSeconds: 1700000000,
        timezoneOffset: '+0900',
      );

      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello\n',
      );
      await repository.add(['README.md']);
      final firstCommitId = await repository.commit(
        author: author,
        message: 'Initial commit\n',
      );

      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello world\n',
      );
      await repository.add(['README.md']);
      final secondCommitId = await repository.commit(
        author: const GitCommitSignature(
          name: 'Alice Example',
          email: 'alice@example.com',
          timestampSeconds: 1700000100,
          timezoneOffset: '+0900',
        ),
        message: 'Update README\n',
      );

      expect(await repository.revParse('HEAD'), secondCommitId);
      expect(await repository.revParse('main'), secondCommitId);
      expect(await repository.revParse('HEAD^'), firstCommitId);
      expect(await repository.revParse('HEAD~1'), firstCommitId);
      expect(await repository.revParse('HEAD~2'), isNull);
    });

    test('shows a resolved revision object', () async {
      final fixture = await _createWorkTreeRepository();
      addTearDown(() => fixture.workTree.delete(recursive: true));

      final repository = fixture.repository;
      await File(p.join(fixture.workTree.path, 'README.md')).writeAsString(
        'hello\n',
      );
      await repository.add(['README.md']);
      final commitId = await repository.commit(
        author: const GitCommitSignature(
          name: 'Alice Example',
          email: 'alice@example.com',
          timestampSeconds: 1700000000,
          timezoneOffset: '+0900',
        ),
        message: 'Initial commit\n',
      );

      final object = await repository.show('HEAD');

      expect(object, isNotNull);
      expect(object!.id(), commitId);
      expect(object.type, GitObjectType.commit);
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
