import 'dart:async';

import 'package:fl_clash/plugins/ohos_network.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rust_api/rust_api.dart' show NetworkState;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.mikannqaq.mkclash/network');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> notify() => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(const MethodCall('changed')),
    (_) {},
  );

  test('selects usable LAN addresses in preferred network order', () {
    expect(
      lanAddress(['2001:db8::5', '192.168.1.5', '10.0.0.5']),
      '192.168.1.5',
    );
    expect(lanAddress(['fe80::1', 'fd10::20']), 'fd10::20');
    expect(
      lanAddress([
        'invalid',
        '0.0.0.0',
        '127.0.0.1',
        '169.254.0.5',
        '255.255.255.255',
        '::1',
        '::',
        'ff02::1',
      ]),
      '',
    );
  });

  testWidgets(
    'reads at startup without a connectivity event and follows a new address',
    (tester) async {
      final calls = <String>[];
      final addresses = <String>[];
      final results = <NetworkState>[];
      var ip = '192.168.1.2';
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'stop') return null;
        return {
          'wifi': ip.isNotEmpty,
          'vpn': true,
          'addresses': [if (ip.isNotEmpty) ip],
        };
      });
      final subscription = ohosNetworkChanges(
        addresses.add,
      ).listen(results.add);
      await tester.pump();
      expect(addresses, ['192.168.1.2']);
      expect(results.single.wifi, isTrue);
      expect(results.single.vpn, isTrue);

      ip = '10.1.2.3';
      await notify();
      await notify();
      await tester.pump(const Duration(milliseconds: 250));
      expect(addresses, ['192.168.1.2', '10.1.2.3']);

      ip = '';
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 250));
      expect(addresses.last, '');
      expect(results.last.wifi, isFalse);
      await notify();
      await subscription.cancel();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, ['read', 'read', 'read', 'stop']);
    },
  );

  testWidgets('errors and timeout end loading and allow the next read', (
    tester,
  ) async {
    var count = 0;
    final addresses = <String>[];
    final slow = Completer<Object?>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'stop') return null;
      count++;
      if (count == 1) throw PlatformException(code: 'network');
      if (count == 2) return slow.future;
      return {
        'addresses': ['192.168.2.3'],
      };
    });
    final subscription = ohosNetworkChanges(addresses.add).listen((_) {});
    await tester.pump();
    expect(addresses, ['']);
    await notify();
    await tester.pump(const Duration(seconds: 4));
    expect(addresses, ['', '']);
    await notify();
    await tester.pump(const Duration(milliseconds: 250));
    slow.complete({
      'addresses': ['192.168.9.9'],
    });
    await tester.pump();
    expect(addresses, ['', '', '192.168.2.3']);
    await subscription.cancel();
  });

  testWidgets('a slow initial snapshot cannot overwrite a newer one', (
    tester,
  ) async {
    final pending = Completer<Object?>();
    final addresses = <String>[];
    var first = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'stop') return null;
      if (first) {
        first = false;
        return pending.future;
      }
      return {
        'addresses': ['10.0.0.7'],
      };
    });
    final subscription = ohosNetworkChanges(addresses.add).listen((_) {});
    await notify();
    await tester.pump(const Duration(milliseconds: 250));
    pending.complete({
      'addresses': ['10.0.0.2'],
    });
    await tester.pump();
    expect(addresses, ['10.0.0.7']);
    await subscription.cancel();
  });
}
