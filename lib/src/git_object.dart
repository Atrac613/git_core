import 'dart:typed_data';

import 'git_hash_algorithm.dart';
import 'git_loose_object_codec.dart';
import 'git_object_id.dart';
import 'git_object_type.dart';

final class GitObject {
  GitObject(this.type, List<int> bytes) : bytes = Uint8List.fromList(bytes);

  factory GitObject.blob(List<int> bytes) {
    return GitObject(GitObjectType.blob, bytes);
  }

  factory GitObject.tree(List<int> bytes) {
    return GitObject(GitObjectType.tree, bytes);
  }

  factory GitObject.commit(List<int> bytes) {
    return GitObject(GitObjectType.commit, bytes);
  }

  factory GitObject.tag(List<int> bytes) {
    return GitObject(GitObjectType.tag, bytes);
  }

  final GitObjectType type;
  final Uint8List bytes;

  int get size => bytes.lengthInBytes;

  GitObjectId id({GitHashAlgorithm algorithm = GitHashAlgorithm.sha1}) {
    return GitObjectId.compute(
      const GitLooseObjectCodec().encode(this),
      algorithm: algorithm,
    );
  }
}
