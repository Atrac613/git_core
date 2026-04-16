final class GitIgnoreMatch {
  const GitIgnoreMatch({
    required this.path,
    required this.pattern,
    required this.source,
    required this.lineNumber,
  });

  final String path;
  final String pattern;
  final String source;
  final int lineNumber;
}
