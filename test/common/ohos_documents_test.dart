import 'dart:io';

import 'package:fl_clash/common/link.dart';
import 'package:fl_clash/common/ohos_documents.dart';
import 'package:fl_clash/common/picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.mikannqaq.mkclash/documents');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory cache;

  setUp(() async {
    cache = await Directory.systemTemp.createTemp('mkclash-documents-test-');
    await useAppPaths(cache);
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await cache.delete(recursive: true);
  });

  test(
    'a picked profile is read from the sandbox and removed after use',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'open');
        await File(
          call.arguments['path'] as String,
        ).writeAsString('mode: rule');
        return 'test.yaml';
      });
      final file = (await OhosDocument.select())!;
      expect(file.name, 'test.yaml');
      expect(String.fromCharCodes(await file.readBytes()), 'mode: rule');
      expect(cache.listSync(), isEmpty);
    },
  );

  test('export keeps data until the picker returns, then removes it', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'save');
      expect(call.arguments['name'], 'backup.zip');
      final file = File(call.arguments['path'] as String);
      expect(await file.readAsBytes(), [1, 2, 3]);
      return 'file://docs/backup.zip';
    });
    final result = await OhosDocument.save(
      'dir/backup.zip',
      Uint8List.fromList([1, 2, 3]),
    );
    expect(result?.scheme, 'file');
    expect(cache.listSync(), isEmpty);
  });

  test('cancellation and transfer failure both clear staging', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    expect(await OhosDocument.select(), isNull);
    expect(await OhosDocument.scan(), isNull);
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'document');
    });
    await expectLater(
      OhosDocument.save('x', Uint8List(1)),
      throwsA(isA<PlatformException>()),
    );
    expect(cache.listSync(), isEmpty);
  });

  test('scan results go through the profile parser', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'scan');
      return ' https://example.com/test.yaml ';
    });
    expect(
      profileUrlFromQrCodes([await OhosDocument.scan()]),
      'https://example.com/test.yaml',
    );
    expect(profileUrlFromQrCodes(['not a subscription']), isNull);
  });
}
