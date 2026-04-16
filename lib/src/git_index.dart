import 'dart:typed_data';

import 'git_hash_algorithm.dart';
import 'git_object_id.dart';

final class GitIndexEntry {
  const GitIndexEntry({
    required this.ctimeSeconds,
    required this.ctimeNanoseconds,
    required this.mtimeSeconds,
    required this.mtimeNanoseconds,
    required this.device,
    required this.inode,
    required this.mode,
    required this.userId,
    required this.groupId,
    required this.fileSize,
    required this.objectId,
    required this.path,
    this.assumeValid = false,
    this.stage = 0,
    this.skipWorktree = false,
    this.intentToAdd = false,
  });

  final int ctimeSeconds;
  final int ctimeNanoseconds;
  final int mtimeSeconds;
  final int mtimeNanoseconds;
  final int device;
  final int inode;
  final int mode;
  final int userId;
  final int groupId;
  final int fileSize;
  final GitObjectId objectId;
  final String path;
  final bool assumeValid;
  final int stage;
  final bool skipWorktree;
  final bool intentToAdd;

  bool get requiresExtendedFlags => skipWorktree || intentToAdd;
}

final class GitIndexExtension {
  GitIndexExtension({
    required this.signature,
    required List<int> data,
  }) : data = Uint8List.fromList(data);

  final String signature;
  final Uint8List data;

  bool get isOptional {
    final firstCodeUnit = signature.codeUnitAt(0);
    return firstCodeUnit >= 0x41 && firstCodeUnit <= 0x5a;
  }
}

final class GitIndex {
  const GitIndex({
    this.version = 2,
    this.checksumAlgorithm = GitHashAlgorithm.sha1,
    this.entries = const [],
    this.extensions = const [],
    this.checksum,
  });

  final int version;
  final GitHashAlgorithm checksumAlgorithm;
  final List<GitIndexEntry> entries;
  final List<GitIndexExtension> extensions;
  final GitObjectId? checksum;

  int get objectCount => entries.length;

  GitIndexEntry? entryForPath(String path, {int stage = 0}) {
    for (final entry in entries) {
      if (entry.path == path && entry.stage == stage) {
        return entry;
      }
    }
    return null;
  }
}
