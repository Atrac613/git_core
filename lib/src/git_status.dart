enum GitFileStatus {
  unchanged,
  added,
  modified,
  deleted,
  untracked,
}

final class GitStatusEntry {
  const GitStatusEntry({
    required this.path,
    this.indexStatus = GitFileStatus.unchanged,
    this.workTreeStatus = GitFileStatus.unchanged,
  });

  final String path;
  final GitFileStatus indexStatus;
  final GitFileStatus workTreeStatus;

  bool get isStaged => indexStatus != GitFileStatus.unchanged;

  bool get isUnstaged => workTreeStatus != GitFileStatus.unchanged;

  bool get isUntracked => workTreeStatus == GitFileStatus.untracked;
}

final class GitStatus {
  const GitStatus({
    this.entries = const [],
  });

  final List<GitStatusEntry> entries;

  bool get isClean => entries.isEmpty;

  bool get hasStagedChanges => entries.any((entry) => entry.isStaged);

  bool get hasUnstagedChanges => entries.any((entry) => entry.isUnstaged);

  Iterable<GitStatusEntry> get staged =>
      entries.where((entry) => entry.isStaged);

  Iterable<GitStatusEntry> get unstaged =>
      entries.where((entry) => entry.isUnstaged);
}
