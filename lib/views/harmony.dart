import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/ohos_vpn.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/harmony_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class HarmonyAccessView extends ConsumerStatefulWidget {
  const HarmonyAccessView({super.key});

  @override
  ConsumerState<HarmonyAccessView> createState() => _HarmonyAccessViewState();
}

class _HarmonyAccessViewState extends ConsumerState<HarmonyAccessView> {
  late AccessControlProps _draft = ref
      .read(vpnSettingProvider)
      .accessControlProps;

  bool _valid(AccessControlProps props) {
    try {
      ohosAccessRules(props.copyWith(enable: true));
      return true;
    } on FormatException {
      return false;
    }
  }

  Future<void> _add() async {
    final l = context.appLocalizations;
    AccessControlProps withInput(String input) {
      final names = input.split(RegExp(r'[\s,;]+')).where((v) => v.isNotEmpty);
      return _draft.copyWithNewList({..._draft.currentList, ...names}.toList());
    }

    final input = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: l.add,
        value: '',
        labelText: l.mkBundle,
        hintText: 'com.example.app',
        keyboardType: TextInputType.url,
        inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
        validator: (value) =>
            value != null && value.trim().isNotEmpty && _valid(withInput(value))
            ? null
            : l.mkInvalidBundle,
      ),
    );
    if (mounted && input != null) setState(() => _draft = withInput(input));
  }

  Future<void> _save() async {
    final l = context.appLocalizations;
    if (_draft.enable && !_valid(_draft)) {
      await dialogs.showMessage(
        title: l.appAccessControl,
        message: TextSpan(text: l.mkInvalidBundle),
      );
      return;
    }
    if (ref.read(isStartProvider) && ref.read(vpnSettingProvider).enable) {
      final ok = await dialogs.showMessage(
        title: l.appAccessControl,
        message: TextSpan(text: l.mkListHint),
      );
      if (!mounted || ok != true) return;
    }
    ref
        .read(vpnSettingProvider.notifier)
        .update((s) => s.copyWith(accessControlProps: _draft));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final allow = _draft.mode == AccessControlMode.acceptSelected;
    final packages = _draft.currentList;
    return Scaffold(
      title: l.appAccessControl,
      actions: [
        IconButton(
          icon: const GlyphIcon(AppGlyphs.check),
          tooltip: l.save,
          onPressed: _save,
        ),
      ],
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: context.bottomInset + 16,
        ),
        children: [
          generateSection(
            items: [
              ListItem.toggle(
                title: Text(l.accessControl),
                value: _draft.enable,
                onChanged: (v) =>
                    setState(() => _draft = _draft.copyWith(enable: v)),
              ),
              ListItem<AccessControlMode>.options(
                title: Text(l.mode),
                value: _draft.mode,
                options: AccessControlMode.values,
                textBuilder: (mode) => mode == AccessControlMode.acceptSelected
                    ? l.whitelistMode
                    : l.blacklistMode,
                onChanged: (mode) =>
                    setState(() => _draft = _draft.copyWith(mode: mode)),
              ),
            ],
            footer: allow
                ? l.accessControlAllowDesc
                : l.accessControlNotAllowDesc,
          ),
          generateSection(
            title: l.accessControlSelectedCount(packages.length),
            items: [
              ListItem(
                title: Text(l.mkBundle),
                leading: const GlyphIcon(AppGlyphs.add),
                onTap: _add,
              ),
              for (final package in packages)
                ListItem(
                  title: Text(package),
                  trailing: const GlyphIcon(AppGlyphs.removeCircle),
                  onTap: () => setState(() {
                    _draft = _draft.copyWithNewList(
                      packages.where((v) => v != package).toList(),
                    );
                  }),
                ),
            ],
            footer: l.mkListHint,
          ),
        ],
      ),
    );
  }
}

class HarmonyDevicesView extends StatefulWidget {
  const HarmonyDevicesView({super.key});

  @override
  State<HarmonyDevicesView> createState() => _HarmonyDevicesViewState();
}

class _HarmonyDevicesViewState extends State<HarmonyDevicesView> {
  late final StreamSubscription<void> _updates;
  List<({String name, String id})> _devices = [];
  bool _searching = false;
  bool _searched = false;
  bool _waiting = false;
  bool _canKnock = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _updates = peerUpdates.stream.listen((_) {
      if (mounted) setState(() => _waiting = false);
    });
    unawaited(_checkKnock());
  }

  Future<void> _checkKnock() async {
    try {
      final available = await harmonyChannel.invokeMethod<bool>('canKnock');
      if (mounted && available == true) setState(() => _canKnock = true);
    } on PlatformException {
      return;
    }
  }

  Future<void> _discover() async {
    if (_searching || _waiting) return;
    setState(() {
      _searching = true;
      _failed = false;
      _devices = [];
    });
    try {
      final result = await harmonyChannel.invokeListMethod<Object?>('discover');
      _devices = [
        for (final item in result ?? const [])
          if (item case {'id': final String id, 'name': final String name})
            (id: id, name: name),
      ];
    } on PlatformException {
      _failed = true;
    } finally {
      if (mounted) {
        setState(() {
          _searched = true;
          _searching = false;
        });
      }
    }
  }

  Future<void> _request([String? device]) async {
    if (_waiting || _searching) return;
    if (device == null) {
      final l = context.appLocalizations;
      final confirmed = await dialogs.showMessage(
        title: l.mkKnock,
        message: TextSpan(text: l.mkKnockInfo),
      );
      if (!mounted || confirmed != true) return;
    }
    setState(() {
      _failed = false;
      _waiting = true;
    });
    try {
      await harmonyChannel.invokeMethod<void>(
        device == null ? 'knock' : 'query',
        device,
      );
    } on PlatformException {
      if (mounted) {
        setState(() {
          _failed = true;
          _waiting = false;
        });
      }
    }
  }

  void _cancel() {
    unawaited(harmonyChannel.invokeMethod<void>('cancel'));
    setState(() => _waiting = false);
  }

  @override
  void dispose() {
    unawaited(_updates.cancel());
    if (_waiting) unawaited(harmonyChannel.invokeMethod<void>('cancel'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Scaffold(
      title: l.mkDevices,
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: context.bottomInset + 16,
        ),
        children: [
          generateSection(
            items: [
              ListItem(
                leading: const GlyphIcon(AppGlyphs.devices),
                title: Text(_searching ? l.loading : l.mkDiscover),
                trailing: const GlyphIcon(AppGlyphs.refresh),
                onTap: _discover,
              ),
              if (_waiting)
                ListItem(
                  title: Text(l.mkWaiting),
                  trailing: Text(l.cancel),
                  onTap: _cancel,
                ),
              if (_failed) ListItem(title: Text(l.mkUnavailable)),
              if (_searched && !_failed && !_searching && _devices.isEmpty)
                ListItem(title: Text(l.noData)),
              for (final device in _devices)
                ListItem(
                  title: Text(device.name),
                  trailing: Text(l.mkReadStatus),
                  onTap: () => _request(device.id),
                ),
            ],
            footer: l.mkDevicesInfo,
          ),
          if (_canKnock)
            generateSection(
              items: [
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.sync),
                  title: Text(l.mkKnock),
                  onTap: () => _request(),
                ),
              ],
              footer: l.mkKnockInfo,
            ),
        ],
      ),
    );
  }
}
