import 'git_commit.dart';
import 'git_object_id.dart';

final class GitReflogEntry {
  const GitReflogEntry({
    required this.actor,
    this.previousObjectId,
    this.newObjectId,
    this.message = '',
  });

  final GitObjectId? previousObjectId;
  final GitObjectId? newObjectId;
  final GitCommitSignature actor;
  final String message;
}
