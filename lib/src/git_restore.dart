final class GitRestoreResult {
  GitRestoreResult({
    required List<String> paths,
    this.source,
    this.staged = false,
    this.workTree = true,
  }) : paths = List.unmodifiable(paths);

  final List<String> paths;
  final String? source;
  final bool staged;
  final bool workTree;
}
