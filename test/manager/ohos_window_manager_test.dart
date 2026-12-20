import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/ohos_tray.dart';
import 'package:fl_clash/manager/ohos_window_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_profiles.dart';

class _Run extends CommonAction {
  int taps = 0;

  @override
  void build() {}

  @override
  void toggleRunning() => taps++;
}

class _Select extends ProxiesAction {
  (String, String)? selection;

  @override
  void build() {}

  @override
  Future<void> changeProxy({
    required String groupName,
    required String proxyName,
  }) async {
    selection = (groupName, proxyName);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = OhosTray.channel;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ProviderContainer container;
  late List<Map<String, dynamic>> states;
  late List<String> speeds;
  late _Run run;
  late _Select select;
  var pc = true;

  setUp(() {
    pc = true;
    run = _Run();
    select = _Select();
    states = [];
    speeds = [];
    loadAppLocalizations(const Locale('en'));
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        trayDelaysProvider.overrideWith(
          (ref) => const TrayDelays(
            urlOf: {'group0': 'url'},
            byUrl: {
              'url': {'proxy29': 42},
            },
          ),
        ),
        commonActionProvider.overrideWith(() => run),
        proxiesActionProvider.overrideWith(() => select),
      ],
    );
    globalState.container = container;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'isPc':
          return pc;
        case 'sync':
          states.add(
            jsonDecode(call.arguments as String) as Map<String, dynamic>,
          );
        case 'speed':
          speeds.add(call.arguments as String);
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    container.dispose();
    trayPort = null;
  });

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const OhosWindowManager(child: SizedBox.shrink()),
      ),
    );
    await tester.pump();
  }

  Future<void> click(String code) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall('menu', code)),
    (_) {},
  );

  testWidgets('phones and tablets never mount a desktop tray', (tester) async {
    pc = false;
    await mount(tester);
    expect(states, isEmpty);
    expect(trayPort, isNull);
  });

  testWidgets('window preferences sync without recreating the child', (
    tester,
  ) async {
    await mount(tester);
    expect(states.last['theme'], 'system');
    expect(states.last['minimizeOnExit'], true);
    container
        .read(appSettingProvider.notifier)
        .update((s) => s.copyWith(minimizeOnExit: false));
    container
        .read(themeSettingProvider.notifier)
        .update((s) => s.copyWith(themeMode: ThemeMode.dark));
    await tester.pump();
    expect(states.last['theme'], 'dark');
    expect(states.last['minimizeOnExit'], false);
    expect(find.byType(SizedBox), findsOneWidget);
  });

  testWidgets(
    'color follows the service without changing the menu preference',
    (tester) async {
      container.read(initProvider.notifier).value = true;
      await mount(tester);

      void checkIcon({required bool checked, required bool colored}) {
        final menu = states.last['menu'] as List;
        final controls = menu.first as List;
        final icon = controls.singleWhere((item) => item['code'] == 'icon');
        expect(icon['selected'], checked);
        expect(states.last['monochrome'], !colored);
      }

      checkIcon(checked: true, colored: false);
      await click('icon');
      await tester.pump();
      checkIcon(checked: false, colored: false);

      container.read(runTimeProvider.notifier).value = 1;
      await tester.pump();
      checkIcon(checked: false, colored: true);
      await click('icon');
      await tester.pump();
      checkIcon(checked: true, colored: false);
      await click('icon');
      await tester.pump();
      checkIcon(checked: false, colored: true);

      container.read(runTimeProvider.notifier).value = null;
      await tester.pump();
      checkIcon(checked: false, colored: false);
    },
  );

  test('suspension and safe mode suppress the running colors', () async {
    final tray = OhosTray();
    final active = container
        .read(trayStateProvider)
        .copyWith(isStart: true, monochromeTrayIcon: false);
    for (final state in [
      active,
      active.copyWith(suspended: true),
      active,
      active.copyWith(safeMode: true),
    ]) {
      await tray.update(
        trayState: state,
        traffic: const Traffic(),
        read: container.read,
      );
    }
    expect(states.map((s) => s['monochrome']), [false, true, false, true]);
  });

  testWidgets(
    'stale commands cannot invert the current run or start before consent',
    (tester) async {
      await mount(tester);
      await click('start');
      expect(run.taps, 0);
      container.read(initProvider.notifier).value = true;
      await click('stop');
      expect(run.taps, 0);
      await click('start');
      expect(run.taps, 1);
      container.read(runTimeProvider.notifier).value = 1;
      await tester.pump();
      await click('start');
      expect(run.taps, 1);
      await click('stop');
      expect(run.taps, 2);
      await click('speed');
      await click('icon');
      await tester.pump();
      expect(states.last['monochrome'], false);
      expect(speeds.last, isEmpty);
      expect(speeds, contains(contains('↑')));
    },
  );

  test(
    'large menus keep selection and delays and retire old node ids',
    () async {
      container.read(initProvider.notifier).value = true;
      final tray = OhosTray();
      const traffic = Traffic();
      final state = container
          .read(trayStateProvider)
          .copyWith(
            isStart: true,
            groups: [
              for (var g = 0; g < 25; g++)
                Group(
                  name: 'group$g',
                  type: GroupType.Selector,
                  all: [
                    for (var i = 0; i < 30; i++)
                      Proxy(name: 'proxy$i', type: 'Direct'),
                  ],
                ),
            ],
            selectedNames: {'group0': 'proxy29'},
          );
      await tray.update(
        trayState: state,
        traffic: traffic,
        read: container.read,
      );
      final rows = (states.last['menu'] as List)
          .expand((section) => section as List)
          .toList();
      expect(rows.length, lessThanOrEqualTo(20));
      final codes = <String>{};
      for (final row in rows) {
        final items = row['children'] as List? ?? [row];
        expect(items.length, lessThanOrEqualTo(20));
        for (final item in items) {
          expect(codes.add(item['code'] as String), isTrue);
        }
      }
      final group = rows.firstWhere((row) => row['title'] == 'group0   42 ms');
      final children = group['children'] as List;
      expect(children.first['title'], 'proxy29   42 ms');
      expect(children.first['selected'], true);
      expect(children.last['code'], startsWith('all'));
      final code = children[1]['code'] as String;
      await tray.select(code, container.read);
      expect(select.selection, ('group0', 'proxy0'));
      await tray.update(
        trayState: state.copyWith(groups: []),
        traffic: traffic,
        read: container.read,
      );
      select.selection = null;
      await tray.select(code, container.read);
      expect(select.selection, isNull);
    },
  );
}
