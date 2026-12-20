import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/core/ohos_vpn.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _endpoint = (path: '/test/vpn.sock', token: 'test-token');

const _options = VpnOptions(
  enable: true,
  port: 7890,
  ipv6: false,
  dnsHijacking: false,
  allowBypass: false,
  accessControlProps: AccessControlProps(),
  systemProxy: false,
  bypassDomain: [],
  routeAddress: ['0.0.0.0/0', '::/0'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/mkclash/vpn');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test(
    'HarmonyOS sends one VPN app list and never widens an empty allow list',
    () {
      Map<String, dynamic> request(AccessControlProps rules) =>
          jsonDecode(
                OhosTunnelConfig(
                  _options.copyWith(accessControlProps: rules),
                ).request('test', _endpoint),
              )
              as Map<String, dynamic>;
      const allow = AccessControlProps(
        enable: true,
        mode: AccessControlMode.acceptSelected,
        acceptList: ['com.example.one', 'com.example.one'],
        rejectList: ['com.example.two'],
      );
      expect(request(allow)['trustedApplications'], ['com.example.one']);
      expect(request(allow), isNot(contains('blockedApplications')));
      final block = allow.copyWith(mode: AccessControlMode.rejectSelected);
      expect(request(block)['blockedApplications'], ['com.example.two']);
      expect(request(block), isNot(contains('trustedApplications')));
      expect(
        request(allow.copyWith(enable: false)),
        isNot(contains('trustedApplications')),
      );
      for (final bad in [
        <String>[],
        [ohosBundle],
        ['../../bad'],
        ['one'],
        List.generate(257, (i) => 'com.example.a$i'),
      ]) {
        expect(
          () => request(allow.copyWith(acceptList: bad)),
          throwsFormatException,
        );
      }
      expect(
        () => request(
          block.copyWith(
            rejectList: List.generate(256, (i) => 'com.example.a$i'),
          ),
        ),
        throwsFormatException,
      );
    },
  );

  test('system and Concord use matching MTU and address families', () {
    final v4 = OhosTunnelConfig(_options.copyWith(mtu: 9000));
    final request =
        jsonDecode(v4.request('run', _endpoint)) as Map<String, dynamic>;
    expect(request['endpoint'], _endpoint.path);
    expect(request['token'], _endpoint.token);
    expect(request['mtu'], 1500);
    expect(request['routes'], ['0.0.0.0/0']);
    expect(v4.params(22)['mtu'], request['mtu']);
    expect(v4.params(22)['source'], {'kind': 'inherited', 'handle': 22});
    expect(v4.params(22)['address'], ['198.18.0.1/30']);
    final dual = OhosTunnelConfig(_options.copyWith(ipv6: true, mtu: 10));
    expect(dual.mtu, 1280);
    expect(dual.routes, _options.routeAddress);
    expect(dual.params(7)['dns'], ['198.18.0.2', 'fdfe:dcba:9876::2']);
    expect(
      () => OhosTunnelConfig(_options.copyWith(routeAddress: ['::/0'])),
      throwsArgumentError,
    );
  });

  late OhosVpn vpn;
  late List<String> calls;
  late bool failCheck;
  late bool failAttach;

  setUp(() {
    calls = [];
    failCheck = false;
    failAttach = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'start' ? 13 : null;
    });
    vpn = OhosVpn(
      channel: channel,
      prepare: () async {
        calls.add('prepare');
        return _endpoint;
      },
      attach: () async {
        calls.add('attach');
        if (failAttach) throw StateError('no connection');
      },
      release: () async => calls.add('release'),
      command: (method, params) async {
        calls.add(method);
        if (method == 'tun.start') {
          expect(params['source'], {'kind': 'inherited', 'handle': 13});
        }
      },
      check: () async {
        calls.add('check');
        if (failCheck) throw StateError('not running');
      },
    );
  });

  tearDown(() async {
    await vpn.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('repeat start and stop keep one extension session', () async {
    await vpn.start(_options);
    await vpn.start(_options);
    await vpn.stop();
    await vpn.stop();
    expect(calls, [
      'prepare',
      'start',
      'attach',
      'tun.start',
      'check',
      'tun.stop',
      'stop',
      'release',
    ]);
  });

  test(
    'notification settings follow a confirmed tunnel without restarting it',
    () async {
      final notices = <Map>[];
      String? session;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'start') {
          session = jsonDecode(call.arguments as String)['id'] as String;
          return 13;
        }
        if (call.method == 'notification') {
          final data = call.arguments as Map;
          expect(data['id'], session);
          notices.add(jsonDecode(data['settings'] as String) as Map);
        }
        return null;
      });
      void configure(String stop, bool onlyProxy) => vpn.configureNotification(
        title: 'Connected',
        stopText: stop,
        onlyProxy: onlyProxy,
      );
      configure('Disconnect', false);
      expect(calls, isEmpty);
      await vpn.start(_options);
      expect(
        calls.indexOf('notification'),
        greaterThan(calls.indexOf('check')),
      );
      configure('Disconnect', false);
      configure('', true);
      await vpn.stop();
      configure('Disconnect', false);
      expect(calls.where((method) => method == 'start'), hasLength(1));
      expect(notices, [
        {'title': 'Connected', 'stopText': 'Disconnect', 'onlyProxy': false},
        {'title': 'Connected', 'stopText': '', 'onlyProxy': true},
      ]);
    },
  );

  test('notification denial does not turn off the VPN', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'notification') {
        throw PlatformException(code: 'disabled');
      }
      return call.method == 'start' ? 13 : null;
    });
    vpn.configureNotification(
      title: 'Connected',
      stopText: '',
      onlyProxy: true,
    );
    await vpn.start(_options);
    await vpn.openNotificationSettings();
    expect(vpn.active, isTrue);
    expect(
      calls,
      containsAllInOrder(['check', 'notification', 'notificationSettings']),
    );
  });

  test('rollback releases the extension on a failed status check', () async {
    failCheck = true;
    vpn.configureNotification(
      title: 'Connected',
      stopText: '',
      onlyProxy: false,
    );
    await expectLater(vpn.start(_options), throwsStateError);
    expect(calls, isNot(contains('notification')));
    expect(calls.sublist(calls.length - 3), ['tun.stop', 'stop', 'release']);
    expect(vpn.hasSession, isFalse);
  });

  test('denial closes the listener without touching the local core', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'start') throw PlatformException(code: 'denied');
      return null;
    });
    await expectLater(vpn.start(_options), throwsA(isA<PlatformException>()));
    expect(calls, ['prepare', 'start', 'stop', 'release']);
    expect(vpn.hasSession, isFalse);
  });

  test('failed extension setup closes both connections', () async {
    failAttach = true;
    await expectLater(vpn.start(_options), throwsStateError);
    expect(calls, ['prepare', 'start', 'attach', 'stop', 'release']);
    expect(vpn.hasSession, isFalse);
  });

  test('lost IPC and system revocation produce one stop request', () async {
    var revoked = 0;
    vpn.onRevoked = () => revoked++;
    vpn.revoke();
    await vpn.start(_options);
    expect(vpn.active, isTrue);
    vpn.revoke();
    vpn.revoke();
    expect(vpn.active, isFalse);
    expect(revoked, 1);
    await vpn.stop();
    expect(calls, isNot(contains('tun.stop')));
    expect(calls.last, 'release');
  });

  test('old system notifications cannot cancel a new session', () async {
    final ids = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'start') return null;
      final data = jsonDecode(call.arguments as String) as Map<String, dynamic>;
      ids.add(data['id'] as String);
      return 13;
    });
    Future<void> notify(String id) => messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall('revoked', id)),
      (_) {},
    );
    await vpn.start(_options);
    await vpn.stop();
    await vpn.start(_options);
    expect(ids.first, isNot(ids.last));
    await notify(ids.first);
    expect(vpn.active, isTrue);
    await notify(ids.last);
    expect(vpn.active, isFalse);
  });

  test('a handle arriving after cancellation cannot start a tunnel', () async {
    final requested = Completer<void>();
    final response = Completer<int>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'start') {
        requested.complete();
        return response.future;
      }
      return null;
    });
    final run = vpn.start(_options);
    await requested.future;
    await vpn.cancelPending();
    response.complete(13);
    await expectLater(run, throwsStateError);
    expect(calls, ['prepare', 'start', 'stop', 'stop', 'release']);
    expect(vpn.hasSession, isFalse);
  });
}
