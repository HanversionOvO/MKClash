import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/harmony_manager.dart';
import 'package:fl_clash/manager/ohos_window_manager.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('incoming shares accept a single URL or installation link', () {
    const url = 'https://example.org/sub?q=demo';
    expect(incomingProfileUrl(' $url '), url);
    expect(
      incomingProfileUrl(
        'mkclash://install-config?url=${Uri.encodeComponent(url)}',
      ),
      url,
    );
    for (final invalid in [
      'file:///private.yaml',
      '',
      'ftp://example.org/sub',
      '$url\n$url',
      'not a profile',
    ]) {
      expect(incomingProfileUrl(invalid), isNull);
    }
  });

  test('peer status accepts only bounded and known values', () {
    expect(parsePeerStatus('{"v":1,"running":false,"mode":"rule"}'), (
      running: false,
      mode: Mode.rule,
    ));
    for (final invalid in [
      '[]',
      '{',
      'declined',
      '{"v":2,"mode":"rule","running":true}',
      '{"v":1,"running":1,"mode":"rule"}',
      '{"v":1,"running":true,"mode":"unknown"}',
      'x' * 1025,
    ]) {
      expect(parsePeerStatus(invalid), isNull);
    }
  });

  test(
    'Dock reports completed work for overlapping batches and clears on cancel',
    () {
      final p = DockProgress();
      expect(p.update(0), isNull);
      expect(p.update(1), isNull);
      expect(p.update(0), isNull);
      expect(p.update(4), 0);
      expect(p.update(3), 25);
      expect(p.update(4), 20);
      expect(p.update(1), 80);
      expect(p.update(0), -1);
      expect(p.update(8), 0);
      expect(p.update(0), -1);
    },
  );

  testWidgets(
    'defers incoming pages until initialization and only shares mode and running',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      final container = ProviderContainer(
        overrides: [profilesProvider.overrideWith(TestProfiles.new)],
      );
      globalState.container = container;
      loadAppLocalizations(const Locale('en'));
      addTearDown(container.dispose);
      messenger.setMockMethodCallHandler(harmonyChannel, (call) async {
        calls.add(call);
        if (call.method == 'ready') {
          return [
            {'kind': 'page', 'value': 'profiles'},
          ];
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(harmonyChannel, null),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const HarmonyManager(child: SizedBox.shrink()),
        ),
      );
      expect(calls, isEmpty);
      container.read(initProvider.notifier).value = true;
      await tester.pumpAndSettle();
      expect(container.read(currentPageLabelProvider), PageLabel.profiles);
      final status = (calls.first.arguments as Map)['state'] as String;
      expect(jsonDecode(status), {'v': 1, 'running': false, 'mode': 'rule'});
      Future<void> send(String value) => messenger.handlePlatformMessage(
        harmonyChannel.name,
        harmonyChannel.codec.encodeMethodCall(
          MethodCall('event', {'kind': 'page', 'value': value}),
        ),
        (_) {},
      );
      await send('bad');
      await tester.pump();
      expect(container.read(currentPageLabelProvider), PageLabel.profiles);
      await send('proxies');
      await tester.pump();
      expect(container.read(currentPageLabelProvider), PageLabel.proxies);
    },
  );
}
