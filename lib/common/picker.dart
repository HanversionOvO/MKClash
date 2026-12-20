import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'app_localizations.dart';
import 'exception.dart';
import 'file.dart';
import 'link.dart';
import 'ohos_documents.dart';
import 'path.dart';
import 'system.dart';

class Picker {
  Future<PlatformFile?> pickerFile() async {
    if (system.isOhos) return OhosDocument.select();
    return FilePicker.pickFile(initialDirectory: await appPath.downloadDirPath);
  }

  Future<Uri?> saveFile(String fileName, Uint8List bytes) async {
    if (system.isOhos) return OhosDocument.save(fileName, bytes);
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      initialDirectory: await appPath.downloadDirPath,
      bytes: bytes,
    );
    if (!system.isAndroid && uri != null && uri.scheme == 'file') {
      final file = File(uri.toFilePath());
      await file.safeWriteAsBytes(bytes);
    }
    return uri;
  }

  Future<Uri?> saveFileWithPath(String fileName, String localPath) async {
    final localFile = File(localPath);
    if (!await localFile.exists()) {
      await localFile.create(recursive: true);
    }
    if (system.isOhos) {
      try {
        return await OhosDocument.saveFrom(fileName, localFile.path);
      } finally {
        await localFile.safeDelete();
      }
    }
    final bytes = await localFile.readAsBytes();
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      initialDirectory: await appPath.downloadDirPath,
      bytes: bytes,
    );
    await localFile.safeDelete();
    return uri;
  }

  Future<String?> pickerConfigQRCode() async {
    if (system.isOhos) {
      final value = await OhosDocument.scan();
      if (value == null) return null;
      final url = profileUrlFromQrCodes([value]);
      if (url == null) {
        throw MessageException(currentAppLocalizations.pleaseUploadValidQrcode);
      }
      return url;
    }
    final xFile = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (xFile == null) {
      return null;
    }
    // Not through a throwaway MobileScannerController: disposing one clears
    // the platform scan window of a scanner page that is still open.
    final capture = await MobileScannerPlatform.instance.analyzeImage(
      xFile.path,
      formats: const [BarcodeFormat.qrCode],
    );
    final url = profileUrlFromQrCodes(
      capture?.barcodes.map((barcode) => barcode.rawValue) ?? const [],
    );
    if (url == null) {
      throw MessageException(currentAppLocalizations.pleaseUploadValidQrcode);
    }
    return url;
  }
}

extension PlatformFileExt on PlatformFile {
  Future<void> releaseDocument() async {
    if (this case final OhosDocument document) await document.release();
  }

  Future<Uint8List> readBytes() async {
    try {
      return await readAsBytes();
    } finally {
      await releaseDocument();
    }
  }
}

final picker = Picker();
