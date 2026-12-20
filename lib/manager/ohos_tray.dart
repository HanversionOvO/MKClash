import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/tray.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/services.dart';

typedef _Item = Map<String, Object>;
typedef _Node = ({String group, String name});

class OhosTray implements TrayPort {
  static const channel = MethodChannel('com.mikannqaq.mkclash/window');
  static const _limit = 20;
  final _nodeIds = <_Node, String>{};
  final _nodes = <String, _Node>{};
  int _nextId = 0;
  String? _previous;
  String? _speed;
  bool _closed = false;

  @override
  bool get listsGroups => true;

  @override
  Future<void> shutdown() async {
    _closed = true;
    channel.setMethodCallHandler(null);
  }

  static _Item _item(String title, String code, [bool? selected]) => {
    'title': title,
    'code': code,
    'selected': ?selected,
  };

  static String _withDelay(String title, int? delay) {
    if (delay == null) return title;
    return '$title   ${trayDelayText(delay)}${delay > 0 ? ' ms' : ''}';
  }

  _Item _group(Group group, String? selected, Map<String, int> delays) {
    // Reserve slots for the pinned selection and the link to the full list.
    final limit = group.all.length > _limit ? _limit - 2 : _limit;
    final names = trayProxyNames(group, selected, limit);
    final children = <_Item>[];
    for (final name in names) {
      final node = (group: group.name, name: name);
      final code = _nodeIds.putIfAbsent(node, () => 'p${_nextId++}');
      _nodes[code] = node;
      children.add(
        _item(_withDelay(name, delays[name]), code, name == selected),
      );
    }
    if (names.length < group.all.length) {
      children.add(
        _item(
          currentAppLocalizations.viewAllInApp(group.all.length),
          'all${_nodes.length}',
        ),
      );
    }
    return {
      'title': _withDelay(group.name, delays[selected]),
      'children': children,
    };
  }

  List<List<_Item>> _menu(TrayState state, ProviderReader read) {
    final l = currentAppLocalizations;
    final controls = [_item(l.show, 'show')];
    if (!read(initProvider)) return [controls];
    controls.addAll([
      state.isStart ? _item(l.stop, 'stop') : _item(l.start, 'start'),
      _item(l.speedStatistics, 'speed', state.showTrayTitle),
      _item(l.monochromeIcon, 'icon', state.monochromeTrayIcon),
    ]);
    final modes = [
      for (final mode in Mode.values)
        _item(mode.label, mode.name, mode == state.mode),
    ];
    final settings = [
      if (state.isStart) _item('VPN', 'vpn', read(vpnSettingProvider).enable),
      _item(l.autoRun, 'autoRun', read(appSettingProvider).autoRun),
      _item(l.copyEnvVar, 'copyEnv'),
    ];
    final groups = state.groups.where((group) => group.all.isNotEmpty).toList();
    final section = <_Item>[];
    if (groups.isNotEmpty) {
      final delays = read(trayDelaysProvider);
      final slots =
          _limit - controls.length - modes.length - settings.length - 1;
      final truncated = groups.length > slots;
      for (final group in groups.take(truncated ? slots - 1 : slots)) {
        section.add(
          _group(group, state.selectedNames[group.name], delays.of(group.name)),
        );
      }
      if (truncated) section.add(_item(l.viewAllInApp(groups.length), 'all'));
      section.add(_item(HotAction.delayTest.label, 'delay'));
    }
    return [controls, modes, if (section.isNotEmpty) section, settings];
  }

  @override
  Future<void> update({
    required TrayState trayState,
    required Traffic traffic,
    required ProviderReader read,
  }) async {
    if (_closed) return;
    final l = currentAppLocalizations;
    final running = trayState.isStart && !trayState.suspended;
    final status = running ? l.running : l.notRunning;
    final settings = read(appSettingProvider);
    _nodes.clear();
    final data = jsonEncode({
      'theme': read(themeSettingProvider).themeMode.name,
      'running': running,
      'minimizeOnExit': settings.minimizeOnExit,
      'tips': '$appDisplayName · $status · ${trayState.mode.label}',
      'monochrome':
          trayState.monochromeTrayIcon || !running || trayState.safeMode,
      'menu': _menu(trayState, read),
    });
    _nodeIds.removeWhere((_, code) => !_nodes.containsKey(code));
    final speed = updateSpeed(
      trayState.showTrayTitle && trayState.isStart,
      traffic,
    );
    await Future.wait([
      speed,
      if (data != _previous) channel.invokeMethod<void>('sync', data),
    ]);
    _previous = data;
  }

  Future<void> updateSpeed(bool enabled, Traffic traffic) async {
    final text = enabled
        ? '↑ ${traffic.up.shortTraffic.show}/s  ↓ ${traffic.down.shortTraffic.show}/s'
        : '';
    if (_closed || _speed == text) return;
    await channel.invokeMethod<void>('speed', text);
    _speed = text;
  }

  Future<void> select(String code, ProviderReader read) async {
    if (_closed || !read(initProvider)) return;
    switch (code) {
      case 'start':
      case 'stop':
        if (read(isStartProvider) != (code == 'start')) {
          read(commonActionProvider.notifier).toggleRunning();
        }
      case 'speed':
        read(commonActionProvider.notifier).updateSpeedStatistics();
      case 'icon':
        read(commonActionProvider.notifier).updateMonochromeTrayIcon();
      case 'vpn':
        if (read(isStartProvider)) {
          read(
            vpnSettingProvider.notifier,
          ).update((s) => s.copyWith(enable: !s.enable));
        }
      case 'autoRun':
        read(
          appSettingProvider.notifier,
        ).update((s) => s.copyWith(autoRun: !s.autoRun));
      case 'copyEnv':
        await read(systemActionProvider.notifier).copyProxyEnv();
      case 'delay':
        await read(
          proxiesActionProvider.notifier,
        ).delayTestGroups(read(trayStateProvider).groups);
      default:
        if (code.startsWith('all')) {
          read(currentPageLabelProvider.notifier).toPage(PageLabel.proxies);
          return;
        }
        final node = _nodes[code];
        if (node != null) {
          await read(
            proxiesActionProvider.notifier,
          ).changeProxy(groupName: node.group, proxyName: node.name);
          return;
        }
        for (final mode in Mode.values) {
          if (code == mode.name &&
              read(patchClashConfigProvider).mode != mode) {
            read(setupActionProvider.notifier).changeMode(mode);
            return;
          }
        }
    }
  }
}
