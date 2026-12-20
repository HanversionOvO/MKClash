import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:rust_api/rust_api.dart' show NetworkState;

const _channel = MethodChannel('com.mikannqaq.mkclash/network');

String lanAddress(Iterable<String> addresses) {
  String? ipv6;
  for (final value in addresses) {
    final ip = InternetAddress.tryParse(value);
    if (ip == null || ip.isLoopback || ip.isLinkLocal || ip.isMulticast) {
      continue;
    }
    if (ip.type == InternetAddressType.IPv4) {
      if (ip.rawAddress.first == 0 || ip.rawAddress.first >= 240) continue;
      return ip.address;
    }
    if (ip.address != '::') ipv6 ??= ip.address;
  }
  return ipv6 ?? '';
}

Stream<NetworkState> ohosNetworkChanges(ValueChanged<String> onAddress) {
  late final StreamController<NetworkState> events;
  late final AppLifecycleListener lifecycle;
  Timer? timer;
  var revision = 0;

  Future<void> refresh() async {
    final id = ++revision;
    Map<String, Object?>? state;
    try {
      state = await _channel
          .invokeMapMethod<String, Object?>('read')
          .timeout(const Duration(seconds: 3));
    } on Exception {
      // A missing address is a completed lookup, including on permission errors.
      state = null;
    }
    if (!events.hasListener || revision != id) return;
    final addresses = state?['addresses'] as List? ?? const [];
    onAddress(lanAddress(addresses.whereType<String>()));
    events.add(
      NetworkState(wifi: state?['wifi'] == true, vpn: state?['vpn'] == true),
    );
  }

  void scheduleRefresh() {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 200), refresh);
  }

  events = StreamController<NetworkState>(
    onListen: () {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') scheduleRefresh();
      });
      lifecycle = AppLifecycleListener(onResume: scheduleRefresh);
      unawaited(refresh());
    },
    onCancel: () async {
      revision++;
      timer?.cancel();
      lifecycle.dispose();
      unawaited(events.close());
      _channel.setMethodCallHandler(null);
      try {
        await _channel.invokeMethod<void>('stop');
      } on Exception {
        // The engine may already have detached.
      }
    },
  );
  return events.stream;
}
