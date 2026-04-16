import 'git_refspec.dart';

final class GitRemote {
  GitRemote({
    required this.name,
    required this.url,
    List<GitRefSpec> fetchRefSpecs = const [],
    this.pushUrl,
  }) : fetchRefSpecs = List.unmodifiable(fetchRefSpecs);

  final String name;
  final String url;
  final List<GitRefSpec> fetchRefSpecs;
  final String? pushUrl;
}
