import 'dart:async';
import 'dart:ffi';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/models/core.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import 'api/channels/ffi_channel.dart';
import 'api/channels/socket_channel.dart';
import 'api/core_api.dart';
import 'api/core_client.dart';
import 'api/dto.dart';
import 'api/mapping.dart';
import 'api/rpc_core_api.dart';
import 'backend.dart';
import 'desktop/model.dart';
import 'desktop/transport.dart';
import 'ohos_vpn.dart';

typedef _Start = Int32 Function(Pointer<Void>, Pointer<Void>);
typedef _DartStart = int Function(Pointer<Void>, Pointer<Void>);

final class OhosCore extends CoreBackend {
  late final _library = DynamicLibrary.open('libconcord.so');
  final _frames = FfiFrameChannel();
  late final _client = CoreClient(_frames);
  late final _local = RpcCoreApi(_client);
  final _sessions = StreamController<void>.broadcast();
  Stream<void> get sessions => _sessions.stream;

  int sdkVersion = 0;
  SetupParams? profile;
  (SetupParams, ConfigPatch) Function()? settings;
  _VpnSession? _remote;
  bool _running = false;

  @override
  RpcCoreApi get api => _running ? _remote!.api : _local;

  late final vpn = OhosVpn(
    prepare: _prepare,
    attach: _attach,
    release: _release,
    command: (method, params) => _remote!.client.call<void>(
      method,
      params: params,
      decode: (_) {},
      timeout: const Duration(seconds: 15),
    ),
    check: _check,
  );

  Future<VpnEndpoint> _prepare() async {
    if (profile == null) throw StateError('Missing VPN profile');
    if ((await _local.engineStatus()).state == EngineState.running) {
      await _local.stopEngine();
    }
    final home = await appPath.homeDirPath;
    final path = '$home/vpn-ipc/control.sock';
    final token = createCoreSessionId();
    final remote = _remote = _VpnSession(path);
    await remote.transport.open();
    remote.transport.expectSession(token);
    return (path: path, token: token);
  }

  Future<void> _apply(RpcCoreApi target) async {
    final saved = profile!;
    final current = settings?.call();
    final params = current?.$1 ?? saved;
    await target.applyConfig(
      profilePath: saved.base?.path,
      overlay: saved.base?.overlay,
      selection: params.selectedMap,
      options: coreOptionsArgOf(params.options),
      host: params.host,
    );
    if (current != null) await target.patchConfig(current.$2);
  }

  Future<void> _attach() async {
    final remote = _remote!;
    await remote.client.ready();
    await remote.api.init(home: await appPath.homeDirPath, sdkInt: sdkVersion);
    await _apply(remote.api);
    if (kDebugMode) debugPrint('MKClash: VPN extension session ready');
  }

  Future<void> _check() async {
    final remote = _remote!;
    final status = await remote.api.engineStatus();
    if (status.state != EngineState.running) {
      throw StateError('Concord is not running');
    }
    for (final fault in status.faults) {
      if (fault.service == FaultService.tun) throw StateError(fault.message);
    }
    remote.events = remote.transport.events.listen((event) {
      if ((event is TransportDisconnected || event is TransportFailed) &&
          _running &&
          identical(remote, _remote) &&
          vpn.hasSession) {
        vpn.revoke();
      }
    });
    if (remote.transport.connection == null) {
      throw StateError('Lost VPN extension session');
    }
    _running = true;
    _sessions.add(null);
  }

  Future<void> _release() async {
    final remote = _remote;
    if (remote == null) return;
    final restore = _running && _closing == null;
    _running = false;
    _remote = null;
    try {
      await remote.close();
      if (restore) await _apply(_local);
    } finally {
      if (restore) _sessions.add(null);
    }
  }

  int _revision = 0;
  Future<CoreLifecycleResult>? _closing;

  @override
  int get lifecycleRevision => _revision;

  @override
  Future<CoreLifecycleResult> start() async {
    if (_closing != null) throw StateError('Core lifecycle is closed');
    final revision = ++_revision;
    final client = _client;
    final connected = _frames.generation != null;
    if (!connected) {
      final startCore = _library.lookupFunction<_Start, _DartStart>(
        'concord_start',
      );
      if (startCore(nullptr, nullptr) != 0) {
        throw StateError('Concord runtime initialization failed');
      }
      _frames.connect();
    }
    try {
      await client.ready();
      if (kDebugMode) debugPrint('MKClash: Concord session ready');
    } catch (_) {
      if (_revision == revision) _frames.disconnect();
      rethrow;
    }
    return CoreLifecycleResult(
      revision: revision,
      outcome: _revision != revision
          ? CoreLifecycleOutcome.superseded
          : connected
          ? CoreLifecycleOutcome.coalesced
          : CoreLifecycleOutcome.applied,
    );
  }

  @override
  Future<CoreLifecycleResult> restart() async {
    if (_closing != null) throw StateError('Core lifecycle is closed');
    await vpn.stop();
    _frames.disconnect();
    return start();
  }

  @override
  Future<CoreLifecycleResult> close() => _closing ??= _close();

  Future<CoreLifecycleResult> _close() async {
    final revision = ++_revision;
    try {
      await vpn.dispose();
      if (_frames.generation != null) await api.stopEngine();
    } finally {
      await _client.close();
      await _frames.close();
      await _sessions.close();
    }
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }
}

final class _VpnSession {
  _VpnSession(String path) : transport = IpcCoreTransport(address: path);

  final IpcCoreTransport transport;
  late final frames = SocketFrameChannel(transport);
  late final client = CoreClient(frames);
  late final api = RpcCoreApi(client);
  StreamSubscription<DesktopTransportEvent>? events;

  Future<void> close() async {
    await events?.cancel();
    await client.close();
    await frames.close();
    await transport.close();
  }
}
