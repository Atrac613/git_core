import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' as archive;

import 'git_hash_algorithm.dart';
import 'git_object.dart';
import 'git_object_id.dart';
import 'git_pack.dart';

final class GitPackCodec {
  const GitPackCodec({
    this.checksumAlgorithm = GitHashAlgorithm.sha1,
  });

  static const String signature = 'PACK';

  final GitHashAlgorithm checksumAlgorithm;

  Uint8List encode(GitPack pack) {
    if (pack.version != 2 && pack.version != 3) {
      throw ArgumentError.value(
        pack.version,
        'pack.version',
        'Pack version must be 2 or 3.',
      );
    }
    if (pack.checksumAlgorithm != checksumAlgorithm) {
      throw ArgumentError.value(
        pack.checksumAlgorithm,
        'pack.checksumAlgorithm',
        'Pack checksum algorithm must match the codec checksum algorithm.',
      );
    }

    final bytes = BytesBuilder();
    bytes.add(signature.codeUnits);
    bytes.add(_encodeUint32(pack.version));
    bytes.add(_encodeUint32(pack.entries.length));

    for (final entry in pack.entries) {
      final entryBytes = _encodeEntry(entry);
      bytes.add(entryBytes);
    }

    final withoutChecksum = bytes.takeBytes();
    final checksum = GitObjectId.compute(
      withoutChecksum,
      algorithm: pack.checksumAlgorithm,
    );
    return Uint8List.fromList([...withoutChecksum, ...checksum.toBytes()]);
  }

  GitPack decode(List<int> bytes) {
    if (bytes.length < 12 + checksumAlgorithm.digestLength) {
      throw const FormatException('Pack file is too short.');
    }

    final input = archive.InputMemoryStream(
      Uint8List.fromList(bytes),
      byteOrder: archive.ByteOrder.bigEndian,
    );

    final actualSignature = input.readString(size: 4, utf8: false);
    if (actualSignature != signature) {
      throw FormatException('Pack signature is invalid.', actualSignature);
    }

    final version = input.readUint32();
    if (version != 2 && version != 3) {
      throw FormatException('Unsupported pack version.', version);
    }

    final objectCount = input.readUint32();
    final packBodyEnd = bytes.length - checksumAlgorithm.digestLength;
    final entries = <GitPackEntry>[];

    while (input.position < packBodyEnd && entries.length < objectCount) {
      entries.add(_decodeEntry(input));
    }

    if (entries.length != objectCount) {
      throw FormatException(
        'Pack object count does not match the number of decoded entries.',
        entries.length,
      );
    }

    if (input.position != packBodyEnd) {
      throw FormatException(
        'Pack decoder did not stop at the checksum trailer boundary.',
        input.position,
      );
    }

    final expectedChecksum = GitObjectId.compute(
      bytes.sublist(0, packBodyEnd),
      algorithm: checksumAlgorithm,
    );
    final actualChecksum = GitObjectId.fromBytes(bytes.sublist(packBodyEnd));
    if (expectedChecksum != actualChecksum) {
      throw FormatException(
        'Pack checksum does not match the pack contents.',
        actualChecksum.hex,
      );
    }

    return GitPack(
      version: version,
      checksumAlgorithm: checksumAlgorithm,
      entries: entries,
      checksum: actualChecksum,
    );
  }

  Uint8List _encodeEntry(GitPackEntry entry) {
    final bytes = BytesBuilder();
    bytes.add(_encodeEntryHeader(entry.type, entry.objectSize));

    switch (entry) {
      case GitPackObjectEntry(:final object):
        bytes.add(zlib.encode(object.bytes));
      case GitPackOffsetDeltaEntry(
          :final baseOffsetDistance,
          :final deltaBytes,
        ):
        bytes.add(_encodeOffsetDistance(baseOffsetDistance));
        bytes.add(zlib.encode(deltaBytes));
      case GitPackReferenceDeltaEntry(
          :final baseObjectId,
          :final deltaBytes,
        ):
        if (baseObjectId.algorithm != checksumAlgorithm) {
          throw ArgumentError.value(
            baseObjectId,
            'entry.baseObjectId',
            'Pack delta base object id must use the pack checksum algorithm.',
          );
        }
        bytes.add(baseObjectId.toBytes());
        bytes.add(zlib.encode(deltaBytes));
    }

    return bytes.takeBytes();
  }

  GitPackEntry _decodeEntry(archive.InputStream input) {
    final header = _decodeEntryHeader(input);
    switch (header.type) {
      case GitPackEntryType.commit ||
            GitPackEntryType.tree ||
            GitPackEntryType.blob ||
            GitPackEntryType.tag:
        final body = _inflateOneStream(input);
        if (body.length != header.objectSize) {
          throw FormatException(
            'Pack object size does not match the decoded body size.',
            body.length,
          );
        }
        return GitPackObjectEntry(
          GitObject(header.type.objectType!, body),
        );
      case GitPackEntryType.offsetDelta:
        final baseOffsetDistance = _decodeOffsetDistance(input);
        final deltaBytes = _inflateOneStream(input);
        return GitPackOffsetDeltaEntry(
          baseOffsetDistance: baseOffsetDistance,
          deltaBytes: deltaBytes,
          objectSize: header.objectSize,
        );
      case GitPackEntryType.referenceDelta:
        final baseObjectId = GitObjectId.fromBytes(
          input.readBytes(checksumAlgorithm.digestLength).toUint8List(),
        );
        final deltaBytes = _inflateOneStream(input);
        return GitPackReferenceDeltaEntry(
          baseObjectId: baseObjectId,
          deltaBytes: deltaBytes,
          objectSize: header.objectSize,
        );
    }
  }

  Uint8List _inflateOneStream(archive.InputStream input) {
    final cmf = input.readByte();
    final flg = input.readByte();
    final method = cmf & 0x0f;
    final hasDictionary = (flg & 0x20) != 0;

    if (method != 8) {
      throw FormatException('Unsupported zlib compression method.', method);
    }
    if (((cmf << 8) + flg) % 31 != 0) {
      throw const FormatException('Invalid zlib header checksum.');
    }
    if (hasDictionary) {
      throw const FormatException(
          'Zlib preset dictionaries are not supported.');
    }

    final output = archive.Inflate.stream(input).getBytes();
    final expectedAdler32 = input.readUint32();
    final actualAdler32 = archive.getAdler32(output);
    if (expectedAdler32 != actualAdler32) {
      throw FormatException(
        'Zlib Adler-32 checksum does not match the inflated output.',
        expectedAdler32,
      );
    }
    return output;
  }

  Uint8List _encodeUint32(int value) {
    final byteData = ByteData(4)..setUint32(0, value, Endian.big);
    return byteData.buffer.asUint8List();
  }

  Uint8List _encodeEntryHeader(GitPackEntryType type, int objectSize) {
    if (objectSize < 0) {
      throw ArgumentError.value(
        objectSize,
        'objectSize',
        'Pack entry object size must not be negative.',
      );
    }

    final bytes = <int>[];
    var remaining = objectSize;
    var byte = (type.code << 4) | (remaining & 0x0f);
    remaining >>= 4;
    if (remaining > 0) {
      byte |= 0x80;
    }
    bytes.add(byte);

    while (remaining > 0) {
      var nextByte = remaining & 0x7f;
      remaining >>= 7;
      if (remaining > 0) {
        nextByte |= 0x80;
      }
      bytes.add(nextByte);
    }

    return Uint8List.fromList(bytes);
  }

  ({GitPackEntryType type, int objectSize}) _decodeEntryHeader(
    archive.InputStream input,
  ) {
    var byte = input.readByte();
    final type = GitPackEntryType.fromCode((byte >> 4) & 0x07);
    var objectSize = byte & 0x0f;
    var shift = 4;

    while ((byte & 0x80) != 0) {
      byte = input.readByte();
      objectSize |= (byte & 0x7f) << shift;
      shift += 7;
    }

    return (type: type, objectSize: objectSize);
  }

  Uint8List _encodeOffsetDistance(int value) {
    if (value <= 0) {
      throw ArgumentError.value(
        value,
        'value',
        'Pack offset delta base distance must be positive.',
      );
    }

    final bytes = <int>[value & 0x7f];
    var remaining = value;
    while ((remaining >>= 7) != 0) {
      remaining -= 1;
      bytes.add(0x80 | (remaining & 0x7f));
    }
    return Uint8List.fromList(bytes.reversed.toList(growable: false));
  }

  int _decodeOffsetDistance(archive.InputStream input) {
    var byte = input.readByte();
    var value = byte & 0x7f;

    while ((byte & 0x80) != 0) {
      byte = input.readByte();
      value = ((value + 1) << 7) | (byte & 0x7f);
    }

    return value;
  }
}
