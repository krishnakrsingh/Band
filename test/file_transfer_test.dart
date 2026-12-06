// File transfer to the band (bc 49/50/51) + the pure-Dart LZO1X-1 codec.
// LZO vectors below were generated with the VENDOR's own
// `org.jvcompress.lzo.MiniLZO.lzo1x_1_compress` from
// `qring_sdk_1.0.0.60.aar!/classes.jar` (java -cp classes.jar LzoVec, seed 42),
// so the encoder is pinned byte-for-byte against the reference.
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/lzo.dart';
import 'package:h59/models.dart';
import 'package:h59/protocol.dart';
import 'package:h59/store.dart';

Uint8List unhex(String h) => Uint8List.fromList(List<int>.generate(
    h.length ~/ 2, (i) => int.parse(h.substring(2 * i, 2 * i + 2), radix: 16)));

String hexOf(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('lzo1xCompress matches vendor MiniLZO vectors', () {
    // (input hex, expected output hex) from the AAR's own encoder
    const vectors = <List<String>>[
      ['', '110000'],
      ['ba', '12ba110000'],
      ['0dae', '130dae110000'],
      ['0c4ff1', '140c4ff1110000'],
      ['46b5aa17', '1546b5aa17110000'],
      ['e7735e6146', '16e7735e6146110000'],
      [
        'b076c3c8ffeb266f70bfee62cc2d269856',
        '22b076c3c8ffeb266f70bfee62cc2d269856110000',
      ],
    ];
    for (final v in vectors) {
      test('len=${v[0].length ~/ 2}', () {
        expect(hexOf(lzo1xCompress(unhex(v[0]))), v[1]);
      });
    }

    test('L=239 uses extended literal run 00 dd … 11 00 00', () {
      final rnd = Random(42);
      // reproduce the vendor vector's input stream position is overkill; just
      // check the framing for an arbitrary 239-byte buffer
      final input = Uint8List.fromList(
          List<int>.generate(239, (i) => rnd.nextInt(256)));
      final out = lzo1xCompress(input);
      expect(out[0], 0x00);
      expect(out[1], 239 - 18); // 0xdd
      expect(out.length, 2 + 239 + 3);
      expect(hexOf(out.sublist(out.length - 3)), '110000');
    });

    test('L=238 uses single-byte header 0xff', () {
      final input = Uint8List.fromList(List<int>.generate(238, (i) => i & 0xFF));
      final out = lzo1xCompress(input);
      expect(out[0], 0xFF); // 17 + 238
      expect(out.length, 1 + 238 + 3);
    });
  });

  group('lzo1xDecompress round-trips the encoder', () {
    test('random buffers of many lengths', () {
      final rnd = Random(7);
      for (final len in [0, 1, 2, 3, 4, 15, 16, 17, 238, 239, 255, 300, 1000, 1024, 2048, 5000]) {
        final input = Uint8List.fromList(
            List<int>.generate(len, (_) => rnd.nextInt(256)));
        final dec = lzo1xDecompress(lzo1xCompress(input));
        expect(dec, input, reason: 'len=$len');
      }
    });

    test('compressible (zeros) round-trips', () {
      final input = Uint8List(1024);
      expect(lzo1xDecompress(lzo1xCompress(input)), input);
    });

    test('truncated stream throws, no garbage', () {
      expect(() => lzo1xDecompress(unhex('12ba11')), throwsFormatException);
    });
  });

  group('file transfer frames (vendor FileHandle layout)', () {
    test('bc-49 init frame: [BC][31][len][crc][1, le32(total), nameLen, name]', () {
      final f = buildFileInitFrame('a.mp3', 5000);
      expect(f[0], 0xBC);
      expect(f[1], 0x31);
      final len = f[2] | (f[3] << 8);
      expect(len, 1 + 4 + 1 + 5);
      final body = f.sublist(6, 6 + len);
      expect(body[0], 1);
      expect(body[1] | (body[2] << 8) | (body[3] << 16) | (body[4] << 24), 5000);
      expect(body[5], 5);
      expect(String.fromCharCodes(body.sublist(6)), 'a.mp3');
      expect(f[4] | (f[5] << 8), crc16Modbus(body));
    });

    test('bc-51 end frame is exactly BC 33 00 00 FF FF (vendor null-body)', () {
      expect(hexOf(buildFileEndFrame()), 'bc330000ffff');
    });

    test('bc-50 data frame: [le16(idx)][lzo(chunk)] with 1024-byte chunks', () {
      final chunk = Uint8List(1024);
      final f = buildFileDataFrame(3, chunk);
      expect(f[1], 0x32);
      final len = f[2] | (f[3] << 8);
      final body = f.sublist(6, 6 + len);
      expect(body[0] | (body[1] << 8), 3);
      // lzo of 1024 zeros (literal-only): 00 00 00 00 f1 + 1024 zeros + 110000
      expect(hexOf(body.sublist(2, 7)), '00000000f1');
      expect(body.length, 2 + 5 + 1024 + 3);
      expect(lzo1xDecompress(body.sublist(2)), chunk);
    });

    test('chunkForBle splits into 240-byte writes', () {
      final frame = Uint8List(1000);
      final chunks = chunkForBle(frame);
      expect(chunks.length, 5);
      expect(chunks.sublist(0, 4).every((c) => c.length == 240), isTrue);
      expect(chunks.last.length, 1000 - 4 * 240);
    });

    test('FileTransferPlan: init + ceil(n/1024) data frames + end', () {
      final bytes = Uint8List(2500);
      final plan = FileTransferPlan.build('song.mp3', bytes);
      expect(plan.frames.length, 1 + 3 + 1);
      expect(plan.dataBytes, [0, 1024, 1024, 452, 0]);
      expect(plan.frames[1][1], 0x32);
      expect(plan.frames[1][6] | (plan.frames[1][7] << 8), 1); // index 1
      expect(plan.frames.last[1], 0x33); // end
    });
  });

  group('AppStore.sendFileToBand wiring', () {
    test('ok result → true + honest toast; progress cleared after', () async {
      final fake = _FakeSource();
      final store = AppStore(source: fake, demo: false);
      addTearDown(store.dispose);
      store.setSyncIntervalMinutes(0);

      final ok = await store.sendFileToBand('x.mp3', Uint8List(10));
      expect(ok, isTrue);
      expect(store.toast, contains('Sent "x.mp3"'));
      expect(store.toast, contains('not confirmed'));
      expect(store.fileTransferProgress, isNull);
      expect(fake.lastProgress, 10);
    });

    test('failed result → false + error surfaced', () async {
      final fake = _FakeSource(fail: true);
      final store = AppStore(source: fake, demo: false);
      addTearDown(store.dispose);
      store.setSyncIntervalMinutes(0);

      final ok = await store.sendFileToBand('x.mp3', Uint8List(10));
      expect(ok, isFalse);
      expect(store.lastError, contains('File transfer failed'));
    });
  });
}

class _FakeSource implements BandSource {
  _FakeSource({this.fail = false});
  final bool fail;
  int? lastProgress;
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();

  @override
  Stream<BandStatus> get status => _status.stream;
  @override
  Stream<BandReading> get readings => _readings.stream;
  @override
  String? preferredDeviceId;
  @override
  String? get lastSyncDetail => null;
  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> startLiveHr() async {}
  @override
  Future<void> stopHr() async {}
  @override
  Future<void> sync() async {}
  @override
  Future<List<SportSession>> syncSportPlus({
    Duration timeout = const Duration(seconds: 45),
  }) async =>
      const <SportSession>[];

  @override
  Future<FileTransferResult> sendFile(String name, Uint8List bytes,
      {void Function(int sent, int total)? onProgress}) async {
    onProgress?.call(0, bytes.length);
    lastProgress = bytes.length;
    onProgress?.call(bytes.length, bytes.length);
    return fail
        ? FileTransferResult(0, bytes.length, false, 'SPP write failed mid-transfer')
        : FileTransferResult(bytes.length, bytes.length, true, null);
  }

  @override
  Future<bool> sendRaw(List<int> bytes) async => true;
  @override
  Future<BandReading> measure(int rtype, {int count = 10}) async =>
      const BandReading();
  @override
  Future<void> unbind({List<int>? bandFrame}) async {}
  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}
