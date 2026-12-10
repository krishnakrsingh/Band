// Band-alerts rules screen: master switch, notification-access row and one
// switch per category, all driven through the injectable PushRulesGateway.
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/features.dart';
import 'package:h59/push.dart';
import 'package:h59/store.dart';
import 'package:h59/ui.dart';

class FakeGateway implements PushRulesGateway {
  PushStatus statusResult = const PushStatus(
    notificationAccess: true,
    enabled: true,
  );
  Map<int, bool> categoriesResult = const <int, bool>{};
  final List<(int, bool)> setCalls = <(int, bool)>[];
  int startCalls = 0;
  int stopCalls = 0;
  int openSettingsCalls = 0;

  @override
  Future<PushStatus> status() async => statusResult;

  @override
  Future<Map<int, bool>> categories() async => categoriesResult;

  @override
  Future<void> setCategoryEnabled(int type, bool enabled) async {
    setCalls.add((type, enabled));
  }

  @override
  Future<void> start() async {
    startCalls++;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<bool> openNotificationSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Future<bool> requestPhonePermissions() async => false;

  @override
  Future<bool> openAppSettings() async => true;
}

void main() {
  test('category list matches the vendor PushTypes order and defaults', () {
    expect(kPushCategories.map((c) => c.type).toList(), <int>[
      0x00,
      0x01,
      0x02,
      0x03,
      0x04,
      0x05,
      0x06,
      0x07,
      0x08,
      0x09,
      0x0a,
      0x0b,
      0x0c,
      0x0d,
      0x0e,
    ]);
    // Mirrors CategoryPrefs.DEFAULT_ENABLED on the native side.
    expect(kPushDefaultEnabled, <int>{
      PushType.call,
      PushType.sms,
      PushType.qq,
      PushType.wechat,
      PushType.facebook,
      PushType.whatsapp,
      PushType.other,
    });
  });

  test('PushStatus.fromMap never treats a missing field as enabled', () {
    final s = PushStatus.fromMap(<Object?, Object?>{});
    expect(s.enabled, isFalse);
    expect(s.notificationAccess, isFalse);
  });

  testWidgets('loads state and toggling a category writes through',
      (tester) async {
    final gw = FakeGateway()
      ..categoriesResult = <int, bool>{PushType.whatsapp: false};
    final messages = <String>[];
    final store = AppStore()..setSyncIntervalMinutes(0);
    addTearDown(store.dispose);

    await tester.pumpWidget(CupertinoApp(
      home: PermissionsAlertsScreen(
        store: store,
        gateway: gw,
        onMessage: messages.add,
      ),
    ));
    await tester.binding.setSurfaceSize(const Size(800, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();

    // All 15 category switches render (labels can legitimately collide with
    // other text on the consolidated permissions screen, so match the switch).
    for (final c in kPushCategories) {
      expect(
        find.byWidgetPredicate((w) => w is SwitchRow && w.title == c.label),
        findsOneWidget,
      );
    }

    // Toggle WhatsApp on. Switch order: master (0), then categories in
    // kPushCategories order — WhatsApp is category index 6.
    final whatsappSwitch = find
        .byType(CupertinoSwitch)
        .at(1 + kPushCategories.indexWhere((c) => c.type == PushType.whatsapp));
    await tester.tap(whatsappSwitch);
    await tester.pumpAndSettle();
    expect(gw.setCalls, <(int, bool)>[(PushType.whatsapp, true)]);
    expect(messages, contains('WhatsApp on'));
  });

  testWidgets('empty native map falls back to documented defaults',
      (tester) async {
    final gw = FakeGateway(); // categories() -> {}
    final store = AppStore()..setSyncIntervalMinutes(0);
    addTearDown(store.dispose);
    await tester.pumpWidget(
        CupertinoApp(home: PermissionsAlertsScreen(store: store, gateway: gw)));
    await tester.binding.setSurfaceSize(const Size(800, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();

    // Twitter (0x07) is NOT in the default set: toggling it must send
    // enabled=true with the right type byte.
    final twitterSwitch = find
        .byType(CupertinoSwitch)
        .at(1 + kPushCategories.indexWhere((c) => c.type == PushType.twitter));
    await tester.tap(twitterSwitch);
    await tester.pumpAndSettle();
    expect(gw.setCalls, <(int, bool)>[(PushType.twitter, true)]);
  });

  testWidgets('master switch drives start/stop and access row is tappable',
      (tester) async {
    final gw = FakeGateway()
      ..statusResult = const PushStatus(
        notificationAccess: false,
        enabled: false,
      );
    final store = AppStore()..setSyncIntervalMinutes(0);
    addTearDown(store.dispose);
    await tester.pumpWidget(
        CupertinoApp(home: PermissionsAlertsScreen(store: store, gateway: gw)));
    await tester.binding.setSurfaceSize(const Size(800, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();

    expect(find.text('Needed'), findsAtLeastNWidgets(1)); // access not granted
    expect(find.text('Buzz the band for alerts'), findsOneWidget);

    // Master switch is the first switch on the page.
    await tester.tap(find.byType(CupertinoSwitch).first);
    await tester.pumpAndSettle();
    expect(gw.startCalls, 1);
    expect(gw.stopCalls, 0);

    await tester.tap(find.text('Notification access'));
    await tester.pumpAndSettle();
    expect(gw.openSettingsCalls, 1);
  });
}
