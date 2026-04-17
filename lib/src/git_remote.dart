import 'git_refspec.dart';

final class GitRemote {
  GitRemote({
    required this.name,
    required this.url,
    List<GitRefSpec> fetchRefSpecs = const [],
    this.pushUrl,
    Map<String, String> httpHeaders = const {},
    this.sshPrivateKeyPath,
    this.sshPassword,
  })  : fetchRefSpecs = List.unmodifiable(fetchRefSpecs),
        httpHeaders = Map.unmodifiable(httpHeaders);

  final String name;
  final String url;
  final List<GitRefSpec> fetchRefSpecs;
  final String? pushUrl;
  final Map<String, String> httpHeaders;
  final String? sshPrivateKeyPath;
  final String? sshPassword;
}
