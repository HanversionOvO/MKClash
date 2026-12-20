import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const harmonyChannel = MethodChannel('com.mikannqaq.mkclash/features');
final peerUpdates = StreamController<void>.broadcast();

typedef PeerStatus = ({bool running, Mode mode});

PeerStatus? parsePeerStatus(String text) {
  if (text.length > 1024) return null;
  try {
    final data = jsonDecode(text);
    if (data case {
      'v': 1,
      'running': final bool running,
      'mode': final String mode,
    }) {
      for (final value in Mode.values) {
        if (value.name == mode) return (running: running, mode: value);
      }
    }
  } on FormatException {
    return null;
  }
  return null;
}

String? incomingProfileUrl(String text) {
  final value = text.trim();
  if (value.length > 65536 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
    return null;
  }
  final url = profileUrlFromQrCodes([value]);
  if (url == null || url.startsWith('ftp:')) return null;
  return url;
}

class HarmonyManager extends ConsumerStatefulWidget {
  const HarmonyManager({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<HarmonyManager> createState() => _HarmonyManagerState();
}

class _HarmonyManagerState extends ConsumerState<HarmonyManager> {
  bool _connected = false;
  Future<void> _handling = Future.value();

  @override
  void initState() {
    super.initState();
    ref.listenManual(initProvider, (_, ready) {
      if (ready && !_connected) unawaited(_start());
    }, fireImmediately: true);
  }

  Future<void> _start() async {
    _connected = true;
    harmonyChannel.setMethodCallHandler((call) async {
      if (call.method == 'event' && call.arguments is Map) {
        _enqueue(call.arguments as Map);
      }
    });
    ref.listenManual(isStartProvider, _refresh);
    ref.listenManual(suspendProvider, _refresh);
    ref.listenManual(patchClashConfigProvider.select((v) => v.mode), _refresh);
    ref.listenManual(currentPageLabelProvider, _refresh);
    ref.listenManual<Locale?>(loadedLocaleProvider, _refresh);
    await _sync();
    if (!mounted) return;
    try {
      final initial = await harmonyChannel.invokeListMethod<Object?>('ready');
      for (final item in initial ?? const []) {
        if (item is Map) _enqueue(item);
      }
    } on Exception catch (error) {
      commonPrint.log('Harmony features: ${error.runtimeType}');
    }
  }

  void _refresh(Object? previous, Object? next) => unawaited(_sync());

  Future<void> _sync() async {
    final l = currentAppLocalizations;
    final page = ref.read(currentPageLabelProvider);
    final mode = ref.read(patchClashConfigProvider).mode;
    final running = ref.read(isStartProvider) && !ref.read(suspendProvider);
    final time = DateTime.now();
    final state = jsonEncode({'v': 1, 'running': running, 'mode': mode.name});
    try {
      await harmonyChannel.invokeMethod<void>('sync', {
        'page': _pages.contains(page) ? page.name : PageLabel.dashboard.name,
        'running': running,
        'status': running ? l.running : l.notRunning,
        'mode': mode.label,
        'stamp':
            '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
        'state': state,
      });
    } on Exception catch (error) {
      commonPrint.log('Harmony snapshot: ${error.runtimeType}');
    }
  }

  static const _pages = [
    PageLabel.dashboard,
    PageLabel.profiles,
    PageLabel.proxies,
  ];

  void _enqueue(Map<Object?, Object?> item) {
    _handling = _handling
        .then((_) async {
          if (mounted) await _handle(item);
        })
        .catchError((Object error) {
          commonPrint.log('Harmony event: ${error.runtimeType}');
        });
  }

  Future<void> _handle(Map<Object?, Object?> item) async {
    final l = currentAppLocalizations;
    final value = item['value'] as String? ?? '';
    final name = item['name'] as String?;
    switch (item['kind']) {
      case 'page':
        for (final page in _pages) {
          if (page.name != value) continue;
          globalState.navigatorKey.currentState?.popUntil(
            (route) => route.isFirst,
          );
          ref.read(currentPageLabelProvider.notifier).toPage(page);
          return;
        }
      case 'consent':
        final ok = await dialogs.showMessage(
          title: name ?? l.mkDevices,
          message: TextSpan(text: l.mkStatusConsent),
        );
        if (!mounted) return;
        await harmonyChannel.invokeMethod<void>('answer', {
          'id': value,
          'accepted': ok == true,
        });
      case 'peer':
      case 'peerError':
        peerUpdates.add(null);
        final status = parsePeerStatus(value);
        final message = status == null
            ? value == 'declined'
                  ? l.mkRejected
                  : value == 'timeout'
                  ? l.timeout
                  : l.mkUnavailable
            : '${l.status} · ${status.running ? l.running : l.notRunning}\n${l.mode} · ${status.mode.label}';
        await dialogs.showMessage(
          title: name ?? l.mkDevices,
          message: TextSpan(text: message),
        );
      case 'file':
        final bytes = item['bytes'];
        if (bytes is! Uint8List ||
            bytes.isEmpty ||
            bytes.length > 16 * 1024 * 1024) {
          return _invalid();
        }
        final point = item['x'] is num && item['y'] is num
            ? '\n${l.mkTouchPoint}  (${item['x']}, ${item['y']})'
            : '';
        final ok = await dialogs.showMessage(
          title: l.addProfile,
          message: TextSpan(text: '${l.mkSharedFile}\n$value$point'),
        );
        if (ok == true && mounted) {
          await ref
              .read(profilesActionProvider.notifier)
              .importProfileFile(value, bytes);
        }
      case 'text':
        final url = incomingProfileUrl(value);
        if (url == null) return _invalid();
        final uri = Uri.tryParse(url);
        final label = url.isShareLink
            ? '${url.split(':').first}://…'
            : '${uri?.scheme}://${uri?.host}/…';
        final ok = await dialogs.showMessage(
          title: l.addProfile,
          message: TextSpan(text: l.createProfileFromUrlTip(label)),
        );
        if (ok == true && mounted) {
          await ref
              .read(profilesActionProvider.notifier)
              .addProfileFromLink(url);
        }
      case 'invalid':
        await _invalid();
    }
  }

  Future<void> _invalid() async {
    final l = currentAppLocalizations;
    await dialogs.showMessage(
      title: l.addProfile,
      message: TextSpan(text: l.mkInvalidShare),
    );
  }

  @override
  void dispose() {
    if (_connected) harmonyChannel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
