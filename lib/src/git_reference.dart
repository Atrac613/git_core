import 'git_object_id.dart';

sealed class GitReferenceTarget {
  const GitReferenceTarget();
}

final class GitDirectReferenceTarget extends GitReferenceTarget {
  const GitDirectReferenceTarget(this.objectId);

  final GitObjectId objectId;

  @override
  bool operator ==(Object other) {
    return other is GitDirectReferenceTarget && other.objectId == objectId;
  }

  @override
  int get hashCode => objectId.hashCode;
}

final class GitSymbolicReferenceTarget extends GitReferenceTarget {
  const GitSymbolicReferenceTarget(this.referenceName);

  final String referenceName;

  @override
  bool operator ==(Object other) {
    return other is GitSymbolicReferenceTarget &&
        other.referenceName == referenceName;
  }

  @override
  int get hashCode => referenceName.hashCode;
}

final class GitReference {
  GitReference(String name, this.target) : name = _validateName(name);

  factory GitReference.direct(String name, GitObjectId objectId) {
    return GitReference(name, GitDirectReferenceTarget(objectId));
  }

  factory GitReference.symbolic(String name, String referenceName) {
    return GitReference(name, GitSymbolicReferenceTarget(referenceName));
  }

  final String name;
  final GitReferenceTarget target;

  bool get isDirect => target is GitDirectReferenceTarget;

  bool get isSymbolic => target is GitSymbolicReferenceTarget;

  static String _validateName(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        value,
        'name',
        'Reference name must not be empty.',
      );
    }
    if (trimmed.contains(' ')) {
      throw ArgumentError.value(
        value,
        'name',
        'Reference name must not contain spaces.',
      );
    }
    return trimmed;
  }

  @override
  bool operator ==(Object other) {
    return other is GitReference &&
        other.name == name &&
        other.target == target;
  }

  @override
  int get hashCode => Object.hash(name, target);

  @override
  String toString() => name;
}
