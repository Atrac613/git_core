import 'git_commit.dart';
import 'git_object_id.dart';

final class GitLogEntry {
  const GitLogEntry({
    required this.objectId,
    required this.commit,
  });

  final GitObjectId objectId;
  final GitCommit commit;
}
