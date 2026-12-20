import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:rust_api/link.dart';

import 'constant.dart';
import 'protocol.dart';
import 'string.dart';
import 'system.dart';

const installConfigSchemes = ['mkclash', ...protocolSchemes];

String? profileUrlFromQrCodes(Iterable<String?> values) {
  for (final value in values) {
    final text = value?.trim();
    if (text == null || text.isEmpty) {
      continue;
    }
    if (text.isUrl || text.isShareLink) {
      return text;
    }
    final uri = Uri.tryParse(text);
    if (uri == null) {
      continue;
    }
    final url = _installConfigUrl(uri);
    if (url != null) {
      return url;
    }
  }
  return null;
}

final _linkControlChars = RegExp(r'[\x00-\x1F\x7F\u202A-\u202E\u2066-\u2069]');

String? _installConfigUrl(Uri uri) {
  if (!installConfigSchemes.contains(uri.scheme) ||
      uri.host != 'install-config' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    return null;
  }
  final String? url;
  try {
    url = uri.queryParametersAll['url']?.singleOrNull?.trim();
  } on FormatException {
    return null;
  }
  if (url == null ||
      url.isEmpty ||
      _linkControlChars.hasMatch(url) ||
      !(url.isUrl || url.isShareLink)) {
    return null;
  }
  return url;
}

const _androidLinkChannel = MethodChannel('$packageName/link');
const _ohosLinkChannel = MethodChannel('com.mikannqaq.mkclash/link');

/// Drain the launch links before delivering any new links received during the handoff.
@visibleForTesting
Stream<Uri> mobileLinks(MethodChannel channel) {
  late final StreamController<Uri> controller;
  final incoming = <Uri>[];
  var ready = false;
  void add(Object? link) {
    final uri = link is String ? Uri.tryParse(link) : null;
    if (uri == null || controller.isClosed) return;
    if (ready) {
      controller.add(uri);
    } else {
      incoming.add(uri);
    }
  }

  controller = StreamController<Uri>(
    onListen: () async {
      channel.setMethodCallHandler((call) async {
        if (call.method != 'link') {
          throw MissingPluginException();
        }
        add(call.arguments);
      });
      try {
        final pending = await channel.invokeListMethod<String>('takeLinks');
        ready = true;
        pending?.forEach(add);
      } on PlatformException {
        ready = true;
      } on MissingPluginException {
        ready = true;
      }
      if (!controller.isClosed) incoming.forEach(controller.add);
      incoming.clear();
    },
    onCancel: () {
      channel.setMethodCallHandler(null);
      return controller.close();
    },
  );
  return controller.stream;
}

class LinkManager {
  static LinkManager? _instance;
  StreamSubscription? subscription;

  LinkManager._internal();

  @visibleForTesting
  Stream<Uri> Function() uriLinkStream = () {
    if (system.isOhos) return mobileLinks(_ohosLinkChannel);
    if (Platform.isAndroid) return mobileLinks(_androidLinkChannel);
    return desktopLinks();
  };

  Future<void> initAppLinksListen(
    FutureOr<void> Function(String url) installConfigCallBack,
  ) async {
    destroy();
    subscription = uriLinkStream()
        .asyncMap<void>((uri) async {
          final url = _installConfigUrl(uri);
          if (url != null) await installConfigCallBack(url);
        })
        .listen(null);
  }

  void destroy() {
    if (subscription != null) {
      subscription?.cancel();
      subscription = null;
    }
  }

  factory LinkManager() {
    _instance ??= LinkManager._internal();
    return _instance!;
  }
}

final linkManager = LinkManager();
