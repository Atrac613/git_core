final class GitObjectId {
  GitObjectId._(this.hex);

  final String hex;

  static final RegExp _hexPattern = RegExp(r'^(?:[0-9a-f]{40}|[0-9a-f]{64})$');

  static bool isValidHex(String value) {
    return _hexPattern.hasMatch(value);
  }

  factory GitObjectId.fromHex(String value) {
    final normalized = value.trim().toLowerCase();
    if (!isValidHex(normalized)) {
      throw FormatException(
        'Git object id must be a 40- or 64-character lowercase hex string.',
        value,
      );
    }
    return GitObjectId._(normalized);
  }

  int get length => hex.length;

  bool get isSha1 => length == 40;

  bool get isSha256 => length == 64;

  @override
  bool operator ==(Object other) {
    return other is GitObjectId && other.hex == hex;
  }

  @override
  int get hashCode => hex.hashCode;

  @override
  String toString() => hex;
}
