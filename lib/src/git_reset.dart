import 'git_object_id.dart';

enum GitResetMode {
  soft,
  mixed,
  hard,
}

final class GitResetResult {
  const GitResetResult({
    required this.objectId,
    required this.referenceName,
    required this.mode,
  });

  final GitObjectId objectId;
  final String referenceName;
  final GitResetMode mode;
}
