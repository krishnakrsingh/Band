// Generic file transfer to the band (music / ebook / any file), recovered
// from the vendor AAR `qring_sdk_1.0.0.60.aar` → `FileHandle`
// (`cmdFileInit` / `readNextBigPocket` / `cmdCheck`). All frames go on the
// bc/SPP channel with the same `BC|type|len|crc16|body` framing as sleep.
//
//   bc 49  file init : body = [1][le32(totalBytes)][nameLen u8][name utf8]
//   bc 50  data pocket: body = [le16(pocketIndex, 1-based)][lzo1x(chunk)],
//                      chunk ≤ 1024 bytes (EqConstants.CodeIndex.REALTIME_EQ_2)
//   bc 51  file end : empty body (vendor writes len=0, crc=0xFFFF — our
//                      crc16Modbus of an empty body is exactly 0xFFFF)
//
// Wire format pinned against the AAR; whether the H59 accepts bc 49/50/51 for
// music/ebook files is UNVERIFIED on air (phone not connected at write time) —
// the UI reports the band's actual response honestly.
import 'dart:convert';
import 'dart:typed_data';

import 'lzo.dart';
import 'protocol.dart';

const int bcFileInit = 49; // 0x31
const int bcFileData = 50; // 0x32
const int bcFileEnd = 51; // 0x33

/// Vendor pocket size: `EqConstants.CodeIndex.REALTIME_EQ_2` = 1024 bytes of
/// raw file data per bc-50 packet.
const int fileChunkSize = 1024;

/// BLE write chunk size, matching the vendor's `JPackageManager` package
/// length (the bc frame bytes are split into this many bytes per write).
const int blePackageLength = 240;

/// bc-49 init frame: `[1][le32(totalBytes)][nameLen u8][name utf8]`.
Uint8List buildFileInitFrame(String name, int totalBytes) {
  final nameBytes = utf8.encode(name);
  if (nameBytes.length > 255) {
    throw const FormatException('file name longer than 255 bytes');
  }
  final body = BytesBuilder(copy: false)
    ..addByte(1)
    ..add(<int>[
      totalBytes & 0xFF,
      (totalBytes >> 8) & 0xFF,
      (totalBytes >> 16) & 0xFF,
      (totalBytes >> 24) & 0xFF,
    ])
    ..addByte(nameBytes.length)
    ..add(nameBytes);
  return bcFrame(bcFileInit, body.toBytes());
}

/// bc-50 data pocket: `[le16(index, 1-based)][lzo1x(chunk)]`, chunk ≤ 1024.
Uint8List buildFileDataFrame(int index1Based, List<int> chunk) {
  if (chunk.length > fileChunkSize) {
    throw const FormatException('file chunk larger than 1024 bytes');
  }
  final compressed = lzo1xCompress(chunk);
  final body = BytesBuilder(copy: false)
    ..add(<int>[index1Based & 0xFF, (index1Based >> 8) & 0xFF])
    ..add(compressed);
  return bcFrame(bcFileData, body.toBytes());
}

/// bc-51 end frame (empty body; crc16 of empty = 0xFFFF as the vendor writes).
Uint8List buildFileEndFrame() => bcFrame(bcFileEnd, const <int>[]);

/// Splits a bc frame into BLE write chunks of [blePackageLength] bytes —
/// exactly what the vendor's `BleDataBean(frame, mPackageLength)` does.
List<Uint8List> chunkForBle(List<int> frame) {
  final out = <Uint8List>[];
  for (var i = 0; i < frame.length; i += blePackageLength) {
    final end = (i + blePackageLength < frame.length)
        ? i + blePackageLength
        : frame.length;
    out.add(Uint8List.fromList(frame.sublist(i, end)));
  }
  return out;
}

/// One planned transfer: ordered bc frames + progress mapping.
class FileTransferPlan {
  FileTransferPlan._(this.frames, this.dataBytes, this.totalBytes, this.name);

  final String name;
  final int totalBytes;

  /// Ordered frames: init, data pockets, end.
  final List<Uint8List> frames;

  /// File bytes carried by each frame (0 for init/end frames).
  final List<int> dataBytes;

  static FileTransferPlan build(String name, Uint8List bytes) {
    final frames = <Uint8List>[buildFileInitFrame(name, bytes.length)];
    final dataBytes = <int>[0];
    for (var i = 0; i < bytes.length; i += fileChunkSize) {
      final end =
          (i + fileChunkSize < bytes.length) ? i + fileChunkSize : bytes.length;
      frames.add(buildFileDataFrame(i ~/ fileChunkSize + 1, bytes.sublist(i, end)));
      dataBytes.add(end - i);
    }
    frames.add(buildFileEndFrame());
    dataBytes.add(0);
    return FileTransferPlan._(frames, dataBytes, bytes.length, name);
  }
}

/// Result of a transfer attempt. [acked] is true only if every frame was
/// written to the SPP characteristic; the band's own acceptance (bc-level ACK)
/// is not part of this protocol, so the UI says "sent", never "installed".
class FileTransferResult {
  const FileTransferResult(this.sentBytes, this.totalBytes, this.ok, this.error);

  final int sentBytes;
  final int totalBytes;
  final bool ok;
  final String? error;

  double get progress => totalBytes == 0 ? 1 : sentBytes / totalBytes;
}
