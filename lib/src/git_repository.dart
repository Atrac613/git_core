import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_hash_algorithm.dart';
import 'git_index.dart';
import 'git_index_codec.dart';
import 'git_loose_object_codec.dart';
import 'git_object.dart';
import 'git_object_id.dart';
import 'git_reference.dart';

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
}
