import 'git_object_id.dart';

final class GitRemoteReference {
  const GitRemoteReference({
    required this.remoteName,
    required this.name,
    required this.referenceName,
    required this.objectId,
  });

  final String remoteName;
  final String name;
  final String referenceName;
  final GitObjectId objectId;
}
