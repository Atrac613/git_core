import 'git_object_id.dart';

final class GitCheckoutResult {
  const GitCheckoutResult({
    required this.objectId,
    this.referenceName,
    this.detached = false,
  });

  final GitObjectId objectId;
  final String? referenceName;
  final bool detached;
}
