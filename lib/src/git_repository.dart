import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_hash_algorithm.dart';
import 'git_commit.dart';
import 'git_commit_codec.dart';
import 'git_index.dart';
import 'git_index_codec.dart';
import 'git_loose_object_codec.dart';
import 'git_object.dart';
import 'git_object_id.dart';
import 'git_reference.dart';
import 'git_tree.dart';
import 'git_tree_codec.dart';

final class GitRepository {
  GitRepository._({
    required this.path,
    required this.gitDirectoryPath,
    required this.bare,
  });

  factory GitRepository.workTree(String path) {
    final normalized = _normalizePath(path);
    return GitRepository._(
      path: normalized,
      gitDirectoryPath: p.join(normalized, '.git'),
      bare: false,
    );
  }

  factory GitRepository.bare(String path) {
    final normalized = _normalizePath(path);
    return GitRepository._(
      path: normalized,
      gitDirectoryPath: normalized,
      bare: true,
    );
  }

  final String path;
  final String gitDirectoryPath;
  final bool bare;

  String get headFilePath => p.join(gitDirectoryPath, 'HEAD');

  String get objectDirectoryPath => p.join(gitDirectoryPath, 'objects');

  String get referenceDirectoryPath => p.join(gitDirectoryPath, 'refs');

  String get indexFilePath => p.join(gitDirectoryPath, 'index');

  String resolveWorkTreePath(String relativePath) {
    if (bare) {
      throw StateError('Bare repositories do not have a working tree.');
    }

    final normalized = p.normalize(relativePath.trim());
    if (normalized.isEmpty || p.isAbsolute(normalized)) {
      throw ArgumentError.value(
        relativePath,
        'relativePath',
        'Working tree paths must be non-empty relative paths.',
      );
    }

    final absolutePath = p.normalize(p.absolute(p.join(path, normalized)));
    final repositoryRoot = p.normalize(p.absolute(path));
    if (absolutePath != repositoryRoot &&
        !p.isWithin(repositoryRoot, absolutePath)) {
      throw ArgumentError.value(
        relativePath,
        'relativePath',
        'Working tree paths must stay within the repository root.',
      );
    }

    return absolutePath;
  }

  String resolveLooseObjectPath(GitObjectId objectId) {
    final directoryName = objectId.hex.substring(0, 2);
    final fileName = objectId.hex.substring(2);
    return p.join(objectDirectoryPath, directoryName, fileName);
  }

  static Future<GitRepository?> discover(String startPath) async {
    var currentPath = p.normalize(p.absolute(_normalizePath(startPath)));

    while (true) {
      final workTreeRepository = await _discoverWorkTree(currentPath);
      if (workTreeRepository != null) {
        return workTreeRepository;
      }

      final bareRepository = await _discoverBare(currentPath);
      if (bareRepository != null) {
        return bareRepository;
      }

      final parentPath = p.dirname(currentPath);
      if (parentPath == currentPath) {
        return null;
      }
      currentPath = parentPath;
    }
  }

  Future<bool> isValid() async {
    final headExists = await File(headFilePath).exists();
    final objectsExist = await Directory(objectDirectoryPath).exists();
    final refsExist = await Directory(referenceDirectoryPath).exists();
    return headExists && objectsExist && refsExist;
  }

  Future<GitObject?> readLooseObject(
    GitObjectId objectId, {
    GitLooseObjectCodec codec = const GitLooseObjectCodec(),
  }) async {
    final objectFile = File(resolveLooseObjectPath(objectId));
    if (!await objectFile.exists()) {
      return null;
    }

    final compressedBytes = await objectFile.readAsBytes();
    final rawBytes = zlib.decode(compressedBytes);
    return codec.decode(rawBytes);
  }

  Future<GitObjectId> writeLooseObject(
    GitObject object, {
    GitHashAlgorithm algorithm = GitHashAlgorithm.sha1,
    GitLooseObjectCodec codec = const GitLooseObjectCodec(),
  }) async {
    final objectId = object.id(algorithm: algorithm);
    final objectFile = File(resolveLooseObjectPath(objectId));
    if (await objectFile.exists()) {
      return objectId;
    }

    await objectFile.parent.create(recursive: true);
    final rawBytes = codec.encode(object);
    final compressedBytes = zlib.encode(rawBytes);
    await objectFile.writeAsBytes(compressedBytes, flush: true);
    return objectId;
  }

  Future<GitReference?> readReference(String referenceName) async {
    final referenceFile = File(resolveReferencePath(referenceName));
    if (!await referenceFile.exists()) {
      return null;
    }

    final contents = await referenceFile.readAsString();
    return GitReference.fromStorageValue(referenceName, contents);
  }

  Future<void> writeReference(GitReference reference) async {
    final referenceFile = File(resolveReferencePath(reference.name));
    await referenceFile.parent.create(recursive: true);
    await referenceFile.writeAsString('${reference.storageValue}\n',
        flush: true);
  }

  Future<bool> deleteReference(String referenceName) async {
    final referenceFile = File(resolveReferencePath(referenceName));
    if (!await referenceFile.exists()) {
      return false;
    }

    await referenceFile.delete();
    return true;
  }

  Future<GitObjectId?> resolveReferenceObjectId(String referenceName) {
    return _resolveReferenceObjectId(referenceName, <String>{});
  }

  Future<GitIndex?> readIndex({
    GitIndexCodec codec = const GitIndexCodec(),
  }) async {
    final indexFile = File(indexFilePath);
    if (!await indexFile.exists()) {
      return null;
    }

    final bytes = await indexFile.readAsBytes();
    return codec.decode(bytes);
  }

  Future<void> writeIndex(
    GitIndex index, {
    GitIndexCodec codec = const GitIndexCodec(),
  }) async {
    final indexFile = File(indexFilePath);
    await indexFile.parent.create(recursive: true);
    await indexFile.writeAsBytes(codec.encode(index), flush: true);
  }

  Future<GitIndexEntry> createIndexEntryFromWorkTreePath(
    String relativePath, {
    GitHashAlgorithm algorithm = GitHashAlgorithm.sha1,
    int stage = 0,
    bool assumeValid = false,
    bool skipWorktree = false,
    bool intentToAdd = false,
  }) async {
    final absolutePath = resolveWorkTreePath(relativePath);
    final entityType = await FileSystemEntity.type(
      absolutePath,
      followLinks: false,
    );
    final stat = await FileStat.stat(absolutePath);

    late final GitObject object;
    late final int mode;
    late final int fileSize;

    switch (entityType) {
      case FileSystemEntityType.file:
        final fileBytes = await File(absolutePath).readAsBytes();
        object = GitObject.blob(fileBytes);
        mode = _fileModeFromStat(stat);
        fileSize = stat.size;
      case FileSystemEntityType.link:
        final targetPath = await Link(absolutePath).target();
        final targetBytes = targetPath.codeUnits;
        object = GitObject.blob(targetBytes);
        mode = GitIndexEntry.symbolicLinkMode;
        fileSize = targetBytes.length;
      default:
        throw ArgumentError.value(
          relativePath,
          'relativePath',
          'Working tree entries must point to regular files or symbolic links.',
        );
    }

    final objectId = await writeLooseObject(object, algorithm: algorithm);
    return GitIndexEntry(
      ctimeSeconds: stat.changed.millisecondsSinceEpoch ~/ 1000,
      ctimeNanoseconds: (stat.changed.microsecondsSinceEpoch % 1000000) * 1000,
      mtimeSeconds: stat.modified.millisecondsSinceEpoch ~/ 1000,
      mtimeNanoseconds: (stat.modified.microsecondsSinceEpoch % 1000000) * 1000,
      device: stat.mode,
      inode: 0,
      mode: mode,
      userId: 0,
      groupId: 0,
      fileSize: fileSize,
      objectId: objectId,
      path: p.posix.normalize(p.relative(absolutePath, from: path)),
      assumeValid: assumeValid,
      stage: stage,
      skipWorktree: skipWorktree,
      intentToAdd: intentToAdd,
    );
  }

  Future<GitIndex> stageWorkTreePath(
    String relativePath, {
    GitIndex? index,
    GitHashAlgorithm algorithm = GitHashAlgorithm.sha1,
    bool assumeValid = false,
    bool skipWorktree = false,
    bool intentToAdd = false,
  }) async {
    final effectiveIndex = index ??
        await readIndex() ??
        GitIndex(
          checksumAlgorithm: algorithm,
        );
    final entry = await createIndexEntryFromWorkTreePath(
      relativePath,
      algorithm: effectiveIndex.checksumAlgorithm,
      assumeValid: assumeValid,
      skipWorktree: skipWorktree,
      intentToAdd: intentToAdd,
    );
    final updatedIndex = effectiveIndex.withEntry(entry);
    await writeIndex(
      updatedIndex,
      codec: GitIndexCodec(checksumAlgorithm: updatedIndex.checksumAlgorithm),
    );
    return updatedIndex;
  }

  Future<GitObjectId> writeTreeFromIndex(
    GitIndex index, {
    GitTreeCodec? codec,
  }) async {
    if (index.entries.any((entry) => entry.stage != 0)) {
      throw StateError(
          'Cannot write a tree from an index with unmerged entries.');
    }

    final effectiveCodec = codec ??
        GitTreeCodec(
          algorithm: index.checksumAlgorithm,
        );
    return _writeTreeForPath(
      '',
      index.entries,
      algorithm: index.checksumAlgorithm,
      codec: effectiveCodec,
    );
  }

  Future<GitObjectId> writeCommit(
    GitCommit commit, {
    GitHashAlgorithm? algorithm,
    GitCommitCodec codec = const GitCommitCodec(),
  }) async {
    final effectiveAlgorithm = algorithm ?? commit.tree.algorithm;
    if (commit.tree.algorithm != effectiveAlgorithm ||
        commit.parents
            .any((parent) => parent.algorithm != effectiveAlgorithm)) {
      throw ArgumentError.value(
        commit,
        'commit',
        'Commit tree and parent object ids must use the selected hash algorithm.',
      );
    }

    final commitObject = GitObject.commit(codec.encode(commit));
    return writeLooseObject(
      commitObject,
      algorithm: effectiveAlgorithm,
    );
  }

  Future<GitObjectId> writeCommitFromTree(
    GitObjectId tree, {
    required GitCommitSignature author,
    GitCommitSignature? committer,
    required String message,
    List<GitObjectId> parents = const [],
    List<GitCommitHeader> extraHeaders = const [],
    GitCommitCodec codec = const GitCommitCodec(),
  }) {
    final commit = GitCommit(
      tree: tree,
      parents: parents,
      author: author,
      committer: committer ?? author,
      message: message,
      extraHeaders: extraHeaders,
    );
    return writeCommit(
      commit,
      algorithm: tree.algorithm,
      codec: codec,
    );
  }

  Future<GitObjectId> commitIndex(
    GitIndex index, {
    required GitCommitSignature author,
    GitCommitSignature? committer,
    required String message,
    String referenceName = 'HEAD',
    List<GitObjectId>? parents,
    List<GitCommitHeader> extraHeaders = const [],
    GitTreeCodec? treeCodec,
    GitCommitCodec commitCodec = const GitCommitCodec(),
  }) async {
    final treeId = await writeTreeFromIndex(
      index,
      codec: treeCodec,
    );
    final resolvedParents = parents ??
        [
          if (await resolveReferenceObjectId(referenceName) case final parent?)
            parent,
        ];
    final commitId = await writeCommitFromTree(
      treeId,
      author: author,
      committer: committer,
      message: message,
      parents: resolvedParents,
      extraHeaders: extraHeaders,
      codec: commitCodec,
    );

    final writableReferenceName =
        await _resolveWritableReferenceName(referenceName);
    await writeReference(GitReference.direct(writableReferenceName, commitId));
    return commitId;
  }

  String resolveReferencePath(String referenceName) {
    final normalized = referenceName.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(
        referenceName,
        'referenceName',
        'Reference name must not be empty.',
      );
    }
    return p.join(gitDirectoryPath, normalized);
  }

  Future<GitObjectId?> _resolveReferenceObjectId(
    String referenceName,
    Set<String> visitedReferences,
  ) async {
    final normalizedReferenceName = referenceName.trim();
    if (!visitedReferences.add(normalizedReferenceName)) {
      throw StateError(
        'Detected a symbolic reference cycle at $normalizedReferenceName.',
      );
    }

    final reference = await readReference(normalizedReferenceName);
    if (reference == null) {
      return null;
    }

    switch (reference.target) {
      case GitDirectReferenceTarget(:final objectId):
        return objectId;
      case GitSymbolicReferenceTarget(:final referenceName):
        return _resolveReferenceObjectId(referenceName, visitedReferences);
    }
  }

  static Future<GitRepository?> _discoverWorkTree(String workTreePath) async {
    final gitDirectory = Directory(p.join(workTreePath, '.git'));
    if (await gitDirectory.exists()) {
      final repository = GitRepository._(
        path: workTreePath,
        gitDirectoryPath: p.normalize(p.absolute(gitDirectory.path)),
        bare: false,
      );
      if (await repository.isValid()) {
        return repository;
      }
    }

    final gitFile = File(p.join(workTreePath, '.git'));
    if (await gitFile.exists()) {
      final resolvedGitDirectoryPath = await _resolveGitDirectoryPath(gitFile);
      if (resolvedGitDirectoryPath != null) {
        final repository = GitRepository._(
          path: workTreePath,
          gitDirectoryPath: resolvedGitDirectoryPath,
          bare: false,
        );
        if (await repository.isValid()) {
          return repository;
        }
      }
    }

    return null;
  }

  static Future<GitRepository?> _discoverBare(String repositoryPath) async {
    final repository = GitRepository.bare(repositoryPath);
    if (await repository.isValid()) {
      return repository;
    }
    return null;
  }

  static Future<String?> _resolveGitDirectoryPath(File gitFile) async {
    final lines = await gitFile.readAsLines();
    if (lines.isEmpty) {
      return null;
    }

    final firstLine = lines.first.trim();
    if (!firstLine.startsWith('gitdir:')) {
      return null;
    }

    final rawPath = firstLine.substring('gitdir:'.length).trim();
    if (rawPath.isEmpty) {
      return null;
    }

    final resolvedPath = p.isAbsolute(rawPath)
        ? rawPath
        : p.join(p.dirname(gitFile.path), rawPath);
    return p.normalize(p.absolute(resolvedPath));
  }

  static String _normalizePath(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(value, 'path', 'Path must not be empty.');
    }
    return p.normalize(trimmed);
  }

  Future<String> _resolveWritableReferenceName(String referenceName) async {
    final reference = await readReference(referenceName);
    if (reference == null) {
      return referenceName;
    }

    return switch (reference.target) {
      GitSymbolicReferenceTarget(:final referenceName) => referenceName,
      _ => reference.name,
    };
  }

  Future<GitObjectId> _writeTreeForPath(
    String directoryPath,
    List<GitIndexEntry> entries, {
    required GitHashAlgorithm algorithm,
    required GitTreeCodec codec,
  }) async {
    final directEntries = <GitTreeEntry>[];
    final childDirectories = <String, List<GitIndexEntry>>{};

    for (final entry in entries) {
      final relativePath = directoryPath.isEmpty
          ? entry.path
          : p.posix.relative(entry.path, from: directoryPath);
      if (relativePath == '.' || relativePath.isEmpty) {
        continue;
      }

      final parts = p.posix.split(relativePath);
      if (parts.length == 1) {
        directEntries.add(
          GitTreeEntry.utf8(
            mode: entry.treeMode,
            name: parts.single,
            objectId: entry.objectId,
          ),
        );
        continue;
      }

      final childDirectoryPath = directoryPath.isEmpty
          ? parts.first
          : p.posix.join(directoryPath, parts.first);
      childDirectories.putIfAbsent(childDirectoryPath, () => []).add(entry);
    }

    for (final childDirectoryPath in childDirectories.keys.toList()..sort()) {
      final childTreeId = await _writeTreeForPath(
        childDirectoryPath,
        childDirectories[childDirectoryPath]!,
        algorithm: algorithm,
        codec: codec,
      );
      directEntries.add(
        GitTreeEntry.utf8(
          mode: '040000',
          name: p.posix.basename(childDirectoryPath),
          objectId: childTreeId,
        ),
      );
    }

    directEntries.sort(_compareTreeEntries);
    final treeObject = GitObject.tree(codec.encode(directEntries));
    return writeLooseObject(treeObject, algorithm: algorithm);
  }

  static int _fileModeFromStat(FileStat stat) {
    const executableMask = 0x49;
    if ((stat.mode & executableMask) != 0) {
      return GitIndexEntry.executableFileMode;
    }
    return GitIndexEntry.regularFileMode;
  }

  static int _compareTreeEntries(GitTreeEntry left, GitTreeEntry right) {
    final leftBytes = [
      ...left.nameBytes,
      if (left.mode == '040000') 0x2f,
    ];
    final rightBytes = [
      ...right.nameBytes,
      if (right.mode == '040000') 0x2f,
    ];
    final prefixLength = leftBytes.length < rightBytes.length
        ? leftBytes.length
        : rightBytes.length;

    for (var index = 0; index < prefixLength; index++) {
      final comparison = leftBytes[index] - rightBytes[index];
      if (comparison != 0) {
        return comparison;
      }
    }

    return leftBytes.length - rightBytes.length;
  }
}
