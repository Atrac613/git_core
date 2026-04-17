import 'dart:io';

import 'package:git_core/git_core.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> arguments) async {
  final config = _BenchmarkConfig.parse(arguments);
  final root = await Directory.systemTemp.createTemp(
    'git_core_benchmark_remote_sync_',
  );

  try {
    final sourceWorkTree = await Directory(
      p.join(root.path, 'source'),
    ).create(recursive: true);
    final remoteDirectory = await Directory(
      p.join(root.path, 'remote.git'),
    ).create(recursive: true);
    final cloneRoot = await Directory(
      p.join(root.path, 'clones'),
    ).create(recursive: true);

    await _createRepositoryLayout(p.join(sourceWorkTree.path, '.git'));
    await _createRepositoryLayout(remoteDirectory.path);

    final sourceRepository = GitRepository.workTree(sourceWorkTree.path);
    final remoteRepository = GitRepository.bare(remoteDirectory.path);
    final readme = File(p.join(sourceWorkTree.path, 'README.md'));

    await sourceRepository.setRemote(
      GitRemote(
        name: 'origin',
        url: remoteDirectory.path,
      ),
    );

    for (var index = 0; index < config.commits; index++) {
      await readme.writeAsString(
        'benchmark commit $index\n${'x' * (config.payloadBytes + index)}\n',
      );
      await sourceRepository.add(['README.md']);
      await sourceRepository.commit(
        author: _signature(1700000000 + index),
        message: 'Benchmark commit $index\n',
      );
    }
    await sourceRepository.push('origin');

    if (config.packRemote) {
      await _packAllLooseObjects(remoteRepository);
    }

    final fetchDurations = <Duration>[];
    final cloneDurations = <Duration>[];

    for (var round = 0; round < config.rounds; round++) {
      final fetchFixture = await _createWorkTreeRepository(
        p.join(root.path, 'fetch_$round'),
      );
      final fetchWatch = Stopwatch()..start();
      await fetchFixture.repository.setRemote(
        GitRemote(
          name: 'origin',
          url: remoteDirectory.path,
        ),
      );
      await fetchFixture.repository.fetch('origin');
      fetchWatch.stop();
      fetchDurations.add(fetchWatch.elapsed);

      final clonePath = p.join(cloneRoot.path, 'clone_$round');
      final cloneWatch = Stopwatch()..start();
      await GitRepository.clone(
        remoteDirectory.path,
        clonePath,
      );
      cloneWatch.stop();
      cloneDurations.add(cloneWatch.elapsed);
    }

    stdout.writeln(
      'git_core remote sync benchmark '
      '(commits=${config.commits}, rounds=${config.rounds}, '
      'packRemote=${config.packRemote})',
    );
    stdout.writeln(_summarizeDurations('fetch', fetchDurations));
    stdout.writeln(_summarizeDurations('clone', cloneDurations));
  } finally {
    await root.delete(recursive: true);
  }
}

final class _BenchmarkConfig {
  const _BenchmarkConfig({
    required this.commits,
    required this.rounds,
    required this.payloadBytes,
    required this.packRemote,
  });

  factory _BenchmarkConfig.parse(List<String> arguments) {
    var commits = 30;
    var rounds = 3;
    var payloadBytes = 512;
    var packRemote = true;

    for (var index = 0; index < arguments.length; index++) {
      final argument = arguments[index];
      switch (argument) {
        case '--commits':
          commits = int.parse(arguments[++index]);
        case '--rounds':
          rounds = int.parse(arguments[++index]);
        case '--payload-bytes':
          payloadBytes = int.parse(arguments[++index]);
        case '--no-pack':
          packRemote = false;
        case '--help':
          stdout.writeln(
            'Usage: dart run tool/benchmark_remote_sync.dart '
            '[--commits N] [--rounds N] [--payload-bytes N] [--no-pack]',
          );
          exit(0);
      }
    }

    if (commits <= 0 || rounds <= 0 || payloadBytes < 0) {
      throw ArgumentError(
        'commits and rounds must be positive, payload-bytes must be non-negative.',
      );
    }

    return _BenchmarkConfig(
      commits: commits,
      rounds: rounds,
      payloadBytes: payloadBytes,
      packRemote: packRemote,
    );
  }

  final int commits;
  final int rounds;
  final int payloadBytes;
  final bool packRemote;
}

String _summarizeDurations(String label, List<Duration> durations) {
  final totalMicros = durations.fold<int>(
    0,
    (sum, duration) => sum + duration.inMicroseconds,
  );
  final averageMicros = totalMicros ~/ durations.length;
  final fastest = durations.reduce(
    (left, right) => left <= right ? left : right,
  );
  final slowest = durations.reduce(
    (left, right) => left >= right ? left : right,
  );
  return '$label: avg=${_formatDuration(Duration(microseconds: averageMicros))} '
      'min=${_formatDuration(fastest)} '
      'max=${_formatDuration(slowest)}';
}

String _formatDuration(Duration duration) {
  final milliseconds = duration.inMicroseconds / 1000;
  return '${milliseconds.toStringAsFixed(1)}ms';
}

Future<({GitRepository repository, Directory workTree})>
    _createWorkTreeRepository(
  String path,
) async {
  final workTree = await Directory(path).create(recursive: true);
  await _createRepositoryLayout(p.join(workTree.path, '.git'));
  return (
    repository: GitRepository.workTree(workTree.path),
    workTree: workTree,
  );
}

Future<void> _createRepositoryLayout(String gitDirectoryPath) async {
  final gitDirectory = Directory(gitDirectoryPath);
  await Directory(p.join(gitDirectory.path, 'objects')).create(recursive: true);
  await Directory(p.join(gitDirectory.path, 'refs')).create(recursive: true);
  await Directory(p.join(gitDirectory.path, 'info')).create(recursive: true);
  await File(p.join(gitDirectory.path, 'HEAD')).writeAsString(
    'ref: refs/heads/main\n',
  );
}

Future<void> _packAllLooseObjects(GitRepository repository) async {
  final objectIds = <GitObjectId>[];
  final objectDirectory = Directory(repository.objectDirectoryPath);
  await for (final entity in objectDirectory.list(followLinks: false)) {
    if (entity is! Directory) {
      continue;
    }
    final directoryName = p.basename(entity.path);
    if (directoryName == 'pack' || directoryName.length != 2) {
      continue;
    }
    await for (final child in entity.list(followLinks: false)) {
      if (child is! File) {
        continue;
      }
      final hex = '$directoryName${p.basename(child.path)}';
      if (GitObjectId.isValidHex(hex)) {
        objectIds.add(GitObjectId.fromHex(hex));
      }
    }
  }
  if (objectIds.isEmpty) {
    return;
  }

  final objects = <GitObject>[];
  for (final objectId in objectIds) {
    final object = await repository.readLooseObject(objectId);
    if (object == null) {
      throw StateError('Missing loose object for packing: $objectId.');
    }
    objects.add(object);
  }

  final packBytes = const GitPackCodec().encode(
    GitPack(
      entries: [
        for (final object in objects) GitPackObjectEntry(object),
      ],
    ),
  );
  final index = const GitPackIndexCodec().build(
    packBytes,
    objectIdsInPackOrder: objectIds,
  );
  final packDirectory = await Directory(
    p.join(repository.objectDirectoryPath, 'pack'),
  ).create(recursive: true);
  final packBaseName = 'pack-${index.packChecksum!.hex}';
  await File(p.join(packDirectory.path, '$packBaseName.pack')).writeAsBytes(
    packBytes,
    flush: true,
  );
  await File(p.join(packDirectory.path, '$packBaseName.idx')).writeAsBytes(
    const GitPackIndexCodec().encode(index),
    flush: true,
  );

  for (final objectId in objectIds) {
    final looseFile = File(repository.resolveLooseObjectPath(objectId));
    if (await looseFile.exists()) {
      await looseFile.delete();
    }
  }
}

GitCommitSignature _signature(int timestampSeconds) {
  return GitCommitSignature(
    name: 'Benchmark Bot',
    email: 'benchmark@example.com',
    timestampSeconds: timestampSeconds,
    timezoneOffset: '+0000',
  );
}
