import 'git_object_id.dart';

final class GitLsFilesEntry {
  const GitLsFilesEntry.tracked({
    required this.path,
    required this.objectId,
    required this.mode,
    this.stage = 0,
  }) : untracked = false;

  const GitLsFilesEntry.untracked(this.path)
      : objectId = null,
        mode = null,
        stage = 0,
        untracked = true;

  final String path;
  final GitObjectId? objectId;
  final int? mode;
  final int stage;
  final bool untracked;

  bool get tracked => !untracked;
}
