import 'package:git_core/git_core.dart';
import 'package:test/test.dart';

void main() {
  group('GitObjectId', () {
    test('accepts SHA-1 values', () {
      final objectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef01234567',
      );

      expect(objectId.isSha1, isTrue);
      expect(objectId.isSha256, isFalse);
    });

    test('accepts SHA-256 values', () {
      final objectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      );

      expect(objectId.isSha1, isFalse);
      expect(objectId.isSha256, isTrue);
    });

    test('rejects malformed values', () {
      expect(
        () => GitObjectId.fromHex('not-a-valid-oid'),
        throwsFormatException,
      );
    });
  });

  group('GitRepository', () {
    test('builds work tree layout paths', () {
      final repository = GitRepository.workTree('/tmp/example');

      expect(repository.bare, isFalse);
      expect(repository.gitDirectoryPath, '/tmp/example/.git');
      expect(repository.objectDirectoryPath, '/tmp/example/.git/objects');
      expect(repository.referenceDirectoryPath, '/tmp/example/.git/refs');
    });

    test('builds bare layout paths', () {
      final repository = GitRepository.bare('/tmp/example.git');

      expect(repository.bare, isTrue);
      expect(repository.gitDirectoryPath, '/tmp/example.git');
      expect(repository.objectDirectoryPath, '/tmp/example.git/objects');
    });
  });

  group('GitReference', () {
    test('builds direct references', () {
      final objectId = GitObjectId.fromHex(
        '0123456789abcdef0123456789abcdef01234567',
      );
      final reference = GitReference.direct('refs/heads/main', objectId);

      expect(reference.isDirect, isTrue);
      expect(reference.isSymbolic, isFalse);
    });

    test('builds symbolic references', () {
      final reference = GitReference.symbolic('HEAD', 'refs/heads/main');

      expect(reference.isDirect, isFalse);
      expect(reference.isSymbolic, isTrue);
      expect(reference.name, 'HEAD');
    });

    test('normalizes reference names', () {
      final reference = GitReference.symbolic(' HEAD ', 'refs/heads/main');

      expect(reference.name, 'HEAD');
    });
  });
}
