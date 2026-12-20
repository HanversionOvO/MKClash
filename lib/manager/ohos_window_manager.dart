import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/manager/ohos_tray.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class OhosWindowManager extends ConsumerStatefulWidget {
  const OhosWindowManager({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<OhosWindowManager> createState() => _OhosWindowManagerState();
}

class _OhosWindowManagerState extends ConsumerState<OhosWindowManager> {
  final _tray = OhosTray();
  final _progress = DockProgress();
  bool _queued = false;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      if (await OhosTray.channel.invokeMethod<bool>('isPc') != true ||
          !mounted) {
        return;
      }
    } on PlatformException catch (error) {
      commonPrint.log('OHOS window: ${error.code}');
      return;
    } on MissingPluginException {
      return;
    }
    trayPort = _tray;
    OhosTray.channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'menu' && call.arguments is String) {
        await _tray.select(call.arguments as String, ref.read);
      }
    });
    ref.listenManual<Locale?>(loadedLocaleProvider, _schedule);
    ref.listenManual(
      themeSettingProvider.select((s) => s.themeMode),
      _schedule,
    );
    ref.listenManual(
      appSettingProvider.select((s) => (s.minimizeOnExit, s.autoRun)),
      _schedule,
    );
    ref.listenManual(vpnSettingProvider.select((s) => s.enable), _schedule);
    ref.listenManual(initProvider, _schedule);
    ref.listenManual(trayStateProvider, _schedule);
    ref.listenManual(
      pendingDelayTestsProvider.select((value) => value.length),
      (_, pending) {
        final progress = _progress.update(pending);
        if (progress == null) return;
        unawaited(
          OhosTray.channel
              .invokeMethod<void>('progress', progress)
              .catchError(
                (Object error) =>
                    commonPrint.log('Dock: ${compactError(error)}'),
              ),
        );
      },
      fireImmediately: true,
    );
    ref.listenManual(trayDelaysProvider, _schedule);
    ref.listenManual(trayTitleStateProvider, (_, next) {
      unawaited(
        _tray
            .updateSpeed(
              next.showTrayTitle && ref.read(isStartProvider),
              next.traffic,
            )
            .catchError(
              (Object error) =>
                  commonPrint.log('OHOS speed: ${compactError(error)}'),
            ),
      );
    });
    await _sync();
  }

  // Flutter stops scheduling frames while the window is hidden.
  void _schedule(Object? previous, Object? next) {
    if (_queued) return;
    _queued = true;
    if (!_syncing) scheduleMicrotask(_sync);
  }

  Future<void> _sync() async {
    _syncing = true;
    do {
      if (!mounted) return;
      _queued = false;
      try {
        await _tray.update(
          trayState: ref.read(trayStateProvider),
          traffic: ref.read(trayTitleStateProvider).traffic,
          read: ref.read,
        );
      } on PlatformException catch (error) {
        commonPrint.log('OHOS window sync: ${error.code}');
      }
    } while (_queued);
    _syncing = false;
  }

  @override
  void dispose() {
    if (trayPort == _tray) {
      trayPort = null;
      unawaited(_tray.shutdown());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class DockProgress {
  int _total = 0;
  int _pending = 0;
  int _last = -1;

  int? update(int pending) {
    if (pending > _pending) _total += pending - _pending;
    _pending = pending;
    final value = pending == 0 || _total < 2
        ? -1
        : 100 * (_total - pending) ~/ _total;
    if (pending == 0) _total = 0;
    if (_last == value) return null;
    return _last = value;
  }
}
