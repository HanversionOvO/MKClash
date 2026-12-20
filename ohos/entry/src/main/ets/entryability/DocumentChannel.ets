import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { MethodCall, MethodCallHandler, MethodResult } from '@ohos/flutter_ohos';

export class DocumentChannel implements MethodCallHandler {
  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    this.handle(call).then((value: string | null) => result.success(value)).catch((err: BusinessError) => {
      if (err.code === 1000500002 || err.code === 13900042) {
        result.success(null);
        return;
      }
      result.error('document', err.message, null);
    });
  }

  private async handle(call: MethodCall): Promise<string | null> {
    if (call.method === 'scan') {
      const options: scanBarcode.ScanOptions = { scanTypes: [scanCore.ScanType.QR_CODE], enableAlbum: true };
      const result = await scanBarcode.startScanForResult(this.context, options);
      return result.originalValue;
    }
    const path = call.argument('path') as string;
    const dialog = new picker.DocumentViewPicker(this.context);
    if (call.method === 'open') {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      const files = await dialog.select(options);
      if (!files.length) return null;
      const source = await fs.open(files[0], fs.OpenMode.READ_ONLY);
      try {
        await fs.copyFile(source.fd, path);
        return new fileUri.FileUri(files[0]).name;
      } finally {
        await fs.close(source);
      }
    }
    if (call.method === 'save') {
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = [call.argument('name') as string];
      const files = await dialog.save(options);
      if (!files.length) return null;
      const destination = await fs.open(files[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        await fs.copyFile(path, destination.fd);
        return files[0];
      } finally {
        await fs.close(destination);
      }
    }
    throw new Error('Unsupported document operation');
  }
}
