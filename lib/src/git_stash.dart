import 'git_apply.dart';
import 'git_object_id.dart';

final class GitStashResult {
  const GitStashResult({
    required this.referenceName,
    this.stashObjectId,
    this.baseObjectId,
    this.indexObjectId,
    this.untrackedObjectId,
    this.message,
    this.trackedPaths = const [],
    this.untrackedPaths = const [],
    this.includeUntracked = false,
    this.keepIndex = false,
    this.created = false,
  });

  final String referenceName;
  final GitObjectId? stashObjectId;
  final GitObjectId? baseObjectId;
  final GitObjectId? indexObjectId;
  final GitObjectId? untrackedObjectId;
  final String? message;
  final List<String> trackedPaths;
  final List<String> untrackedPaths;
  final bool includeUntracked;
  final bool keepIndex;
  final bool created;

  bool get hasUntracked => untrackedObjectId != null;
}

enum GitStashApplyStatus {
  applied,
  conflict,
  unsupported,
}

final class GitStashApplyResult {
  const GitStashApplyResult({
    required this.status,
    required this.referenceName,
    required this.stashObjectId,
    required this.baseObjectId,
    required this.indexObjectId,
    this.untrackedObjectId,
    this.applyResult = const GitApplyResult(),
    this.conflictingPaths = const [],
    this.restoredUntrackedPaths = const [],
    this.indexRestored = false,
  });

  final GitStashApplyStatus status;
  final String referenceName;
  final GitObjectId stashObjectId;
  final GitObjectId baseObjectId;
  final GitObjectId indexObjectId;
  final GitObjectId? untrackedObjectId;
  final GitApplyResult applyResult;
  final List<String> conflictingPaths;
  final List<String> restoredUntrackedPaths;
  final bool indexRestored;

  bool get applied => status == GitStashApplyStatus.applied;
}
