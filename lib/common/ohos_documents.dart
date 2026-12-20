import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import 'path.dart';

const _documents = MethodChannel('com.mikannqaq.mkclash/documents');

Future<Directory> _stagingDirectory() async {
  final cache = await appPath.cacheDir.future;
  return cache.createTemp('mk-document-');
}

final class OhosDocument extends PlatformFile {
  OhosDocument._(this._file, this.name);

  final File _file;
  @override
  final String name;
  @override
  Uri get uri => _file.uri;
  @override
  XFile get xFile => XFile(_file.path);
  @override
  int? lengthSync() => _file.existsSync() ? _file.lengthSync() : null;
  @override
  Future<int?> length() async => await _file.exists() ? _file.length() : null;
  @override
  Future<Uint8List> readAsBytes() => _file.readAsBytes();
  @override
  Stream<Uint8List> readAsByteStream() => xFile.openRead();

  Future<void> release() async {
    if (await _file.parent.exists()) await _file.parent.delete(recursive: true);
  }

  static Future<OhosDocument?> select() async {
    final dir = await _stagingDirectory();
    final file = File(path.join(dir.path, 'import'));
    var selected = false;
    try {
      final name = await _documents.invokeMethod<String>('open', {
        'path': file.path,
      });
      if (name == null) return null;
      selected = true;
      return OhosDocument._(file, name);
    } finally {
      if (!selected) await dir.delete(recursive: true);
    }
  }

  static Future<Uri?> save(String name, Uint8List bytes) async {
    final dir = await _stagingDirectory();
    try {
      final file = await File(
        path.join(dir.path, 'export'),
      ).writeAsBytes(bytes);
      return await saveFrom(name, file.path);
    } finally {
      await dir.delete(recursive: true);
    }
  }

  static Future<Uri?> saveFrom(String name, String filePath) async {
    final result = await _documents.invokeMethod<String>('save', {
      'path': filePath,
      'name': path.basename(name),
    });
    return result == null ? null : Uri.parse(result);
  }

  static Future<String?> scan() => _documents.invokeMethod<String>('scan');
}
