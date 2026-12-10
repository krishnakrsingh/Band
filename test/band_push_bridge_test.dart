// The push -> band bridge: only a category byte may ever be sent, and only
// when the native side said the band should buzz.
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/device_features.dart';
import 'package:h59/push.dart';

void main() {
  group('BandPushBridge', () {
    test('sends the category byte when the event says buzz', () async {
      final sent = <int>[];
      final bridge = BandPushBridge(send: (type) async {
        sent.add(type);
        return true;
      });
      await bridge.handle(const PushEvent(
          kind: PushKind.notification, type: PushType.whatsapp, buzz: true));
      expect(sent, <int>[PushType.whatsapp]);
    });

    test('sends nothing when the band should not buzz', () async {
      final sent = <int>[];
      final bridge = BandPushBridge(send: (type) async {
        sent.add(type);
        return true;
      });
      await bridge.handle(const PushEvent(
          kind: PushKind.notification, type: PushType.sms, buzz: false));
      await bridge.handle(const PushEvent(
          kind: PushKind.notification, type: PushType.sms, dnd: true));
      expect(sent, isEmpty);
    });

    test('sends nothing for events without a category', () async {
      final sent = <int>[];
      final bridge = BandPushBridge(send: (type) async {
        sent.add(type);
        return true;
      });
      await bridge.handle(const PushEvent(
          kind: PushKind.listener, state: 'connected', buzz: true));
      expect(sent, isEmpty);
    });

    test('fromMap reads buzz only when it is literally true', () {
      expect(
          PushEvent.fromMap(<Object?, Object?>{'kind': 'sms', 'buzz': true})
              .buzz,
          isTrue);
      expect(
          PushEvent.fromMap(<Object?, Object?>{'kind': 'sms', 'buzz': 'yes'})
              .buzz,
          isFalse);
      expect(
          PushEvent.fromMap(<Object?, Object?>{'kind': 'sms'}).buzz, isFalse);
    });
  });

  group('category-only band frame', () {
    test('encodes the push key and the type byte alone', () {
      final frame = DeviceControl().notifyCategory(PushType.call);
      expect(frame.length, 16);
      expect(frame[0], 0x72);
      // Payload starts right after the command byte: the category, no text.
      expect(frame[1], PushType.call);
      expect(frame.sublist(2, 15).every((b) => b == 0), isTrue);
    });
  });
}
