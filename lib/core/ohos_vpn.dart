import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/config.dart'
    show AccessControlProps, AccessControlPropsExt;
import 'package:fl_clash/models/core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

typedef VpnEndpoint = ({String path, String token});

typedef TunCommand =
    Future<void> Function(String method, Map<String, Object> params);

const ohosBundle = 'com.mikannqaq.mkclash';

bool validOhosBundle(String name) =>
    name != ohosBundle &&
    name.length <= 128 &&
    RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(?:[.][a-zA-Z0-9_]+)+$').hasMatch(name);

Map<String, List<String>> ohosAccessRules(AccessControlProps props) {
  if (!props.enable) return const {};
  final only = props.mode == AccessControlMode.acceptSelected;
  final names = props.currentList.toSet();
  if (names.any((name) => !validOhosBundle(name)) ||
      names.length > (only ? 256 : 255) ||
      (only && names.isEmpty)) {
    throw const FormatException('Invalid HarmonyOS VPN application list');
  }
  return {only ? 'trustedApplications' : 'blockedApplications': names.toList()};
}

final class OhosTunnelConfig {
  OhosTunnelConfig(VpnOptions options)
    : mtu = options.mtu <= 0 ? 1400 : options.mtu.clamp(1280, 1500),
      ipv6 = options.ipv6,
      dnsHijacking = options.dnsHijacking,
      congestion = options.congestionController,
      access = ohosAccessRules(options.accessControlProps),
      routes = options.routeAddress
          .where((cidr) => options.ipv6 || !cidr.contains(':'))
          .toSet()
          .toList() {
    if (routes.isEmpty || routes.length > 10000) {
      throw ArgumentError('VPN route count must be between 1 and 10000');
    }
  }

  final int mtu;
  final bool ipv6;
  final bool dnsHijacking;
  final String congestion;
  final List<String> routes;
  final Map<String, List<String>> access;

  String request(String id, VpnEndpoint endpoint) => jsonEncode({
    'id': id,
    'endpoint': endpoint.path,
    'token': endpoint.token,
    'mtu': mtu,
    'ipv6': ipv6,
    'routes': routes,
    ...access,
  });

  Map<String, Object> params(int handle) => {
    'source': {'kind': 'inherited', 'handle': handle},
    'mtu': mtu,
    'address': ['198.18.0.1/30', if (ipv6) 'fdfe:dcba:9876::1/126'],
    'dns': dnsHijacking
        ? ['0.0.0.0']
        : ['198.18.0.2', if (ipv6) 'fdfe:dcba:9876::2'],
    if (congestion.isNotEmpty) 'congestionController': congestion,
  };
}

final class OhosVpn {
  OhosVpn({
    required this.prepare,
    required this.attach,
    required this.release,
    required this.command,
    required this.check,
    this.channel = const MethodChannel('com.mikannqaq.mkclash/vpn'),
  }) {
    channel.setMethodCallHandler(_onEvent);
  }

  final MethodChannel channel;
  final Future<VpnEndpoint> Function() prepare;
  final Future<void> Function() attach;
  final Future<void> Function() release;
  final TunCommand command;
  final Future<void> Function() check;
  String? _id;
  String? _settings;
  String? _notification;
  bool _starting = false;
  bool _cancelled = false;
  bool _attached = false;
  void Function()? onRevoked;

  bool get hasSession => _id != null;
  bool get active => hasSession && _attached && !_cancelled;

  void configureNotification({
    required String title,
    required String stopText,
    required bool onlyProxy,
  }) {
    final value = jsonEncode({
      'title': title,
      'stopText': stopText,
      'onlyProxy': onlyProxy,
    });
    if (_notification == value) return;
    _notification = value;
    if (active && _settings != null) unawaited(_sendNotification());
  }

  Future<void> _sendNotification() async {
    if (_notification == null) return;
    try {
      await channel.invokeMethod<void>('notification', {
        'id': _id,
        'settings': _notification,
      });
    } catch (error) {
      if (kDebugMode) debugPrint('MKClash: notification unavailable: $error');
    }
  }

  Future<void> openNotificationSettings() =>
      channel.invokeMethod<void>('notificationSettings');

  void revoke() {
    if (!hasSession || _cancelled) return;
    _cancelled = true;
    onRevoked?.call();
  }

  Future<void> _onEvent(MethodCall call) async {
    if (call.method == 'revoked' && call.arguments == _id) {
      revoke();
    }
  }

  Future<void> cancelPending() async {
    if (!_starting) return;
    _cancelled = true;
    await channel.invokeMethod<void>('stop');
  }

  Future<void> start(VpnOptions options) async {
    final config = OhosTunnelConfig(options);
    final settings = jsonEncode(options.toJson());
    if (_id != null && settings == _settings && !_cancelled) return;
    if (_id != null) await stop();
    final rng = Random.secure();
    final id = List.generate(
      12,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _id = id;
    _starting = true;
    _cancelled = false;
    try {
      final endpoint = await prepare();
      if (_cancelled) throw StateError('VPN request cancelled');
      final handle = await channel.invokeMethod<int>(
        'start',
        config.request(id, endpoint),
      );
      if (handle == null || handle <= 0) throw StateError('Missing VPN handle');
      if (_cancelled) throw StateError('VPN request cancelled');
      await attach();
      _attached = true;
      if (_cancelled) throw StateError('VPN request cancelled');
      await command('tun.start', config.params(handle));
      await check();
      if (_cancelled) throw StateError('VPN request cancelled');
      _settings = settings;
      unawaited(_sendNotification());
      if (kDebugMode) debugPrint('MKClash: TUN running');
    } catch (error, stack) {
      try {
        await stop();
      } catch (cleanupError) {
        if (kDebugMode) {
          debugPrint('MKClash: VPN cleanup failed: $cleanupError');
        }
      }
      Error.throwWithStackTrace(error, stack);
    } finally {
      _starting = false;
    }
  }

  Future<void> stop() async {
    if (_id == null) return;
    _id = null;
    _settings = null;
    try {
      if (_attached && !_cancelled) await command('tun.stop', const {});
    } finally {
      _attached = false;
      try {
        await channel.invokeMethod<void>('stop');
      } finally {
        await release();
      }
    }
    if (kDebugMode) debugPrint('MKClash: TUN stopped');
  }

  Future<void> dispose() async {
    channel.setMethodCallHandler(null);
    onRevoked = null;
    await stop();
  }
}
