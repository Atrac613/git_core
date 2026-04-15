import 'git_object_id.dart';

final class GitCommitSignature {
  const GitCommitSignature({
    required this.name,
    required this.email,
    required this.timestampSeconds,
    required this.timezoneOffset,
  });

  final String name;
  final String email;
  final int timestampSeconds;
  final String timezoneOffset;
}

final class GitCommitHeader {
  const GitCommitHeader(this.name, this.value);

  final String name;
  final String value;
}

final class GitCommit {
  const GitCommit({
    required this.tree,
    this.parents = const [],
    required this.author,
    required this.committer,
    required this.message,
    this.extraHeaders = const [],
  });

  final GitObjectId tree;
  final List<GitObjectId> parents;
  final GitCommitSignature author;
  final GitCommitSignature committer;
  final String message;
  final List<GitCommitHeader> extraHeaders;
}
