import 'git_fetch.dart';
import 'git_object_id.dart';

enum GitPullStatus {
  updated,
  upToDate,
  localAhead,
  divergent,
  rejected,
}

final class GitPullResult {
  const GitPullResult({
    required this.remoteName,
    required this.remoteUrl,
    required this.localReferenceName,
    required this.remoteReferenceName,
    required this.remoteTrackingReferenceName,
    required this.status,
    required this.targetObjectId,
    required this.fetchResult,
    this.currentObjectId,
    this.dryRun = false,
  });

  final String remoteName;
  final String remoteUrl;
  final String localReferenceName;
  final String remoteReferenceName;
  final String remoteTrackingReferenceName;
  final GitPullStatus status;
  final GitObjectId? currentObjectId;
  final GitObjectId targetObjectId;
  final GitFetchResult fetchResult;
  final bool dryRun;

  int get objectsFetched => fetchResult.objectsFetched;
}
