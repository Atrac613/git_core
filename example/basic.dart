import 'dart:io';

import 'package:git_core/git_core.dart';

Future<void> main(List<String> arguments) async {
  final targetPath =
      arguments.isEmpty ? Directory.current.path : arguments.first;
  final repository = await GitRepository.discover(targetPath);

  if (repository == null) {
    stderr.writeln('No Git repository found at: $targetPath');
    exitCode = 1;
    return;
  }

  final head = await repository.resolveReferenceObjectId('HEAD');
  final status = await repository.status();
  final logEntries = await repository.log('HEAD', maxCount: 3);

  stdout.writeln('Repository: ${repository.gitDirectoryPath}');
  stdout.writeln('HEAD: ${head?.hex ?? '(unborn)'}');
  stdout.writeln('Status entries: ${status.entries.length}');
  stdout.writeln('Recent commits:');
  for (final entry in logEntries) {
    final subject = entry.commit.message.split('\n').first;
    stdout.writeln('- ${entry.objectId.hex.substring(0, 12)} $subject');
  }
}
