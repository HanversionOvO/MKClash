import { common, Want } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { harmonyShare, systemShare } from '@kit.ShareKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { appBundle } from '../vpn/Session';

export type Delivery = (item: Map<string, Object>) => void;
const MAX_BYTES = 16 * 1024 * 1024;

export function event(kind: string, value: string): Map<string, Object> {
  const item = new Map<string, Object>();
  item.set('kind', kind);
  item.set('value', value);
  return item;
}

export class ShareInbox {
  private context: common.UIAbilityContext;
  private send: Delivery;
  private receiver?: harmonyShare.RecvCapabilityRegistry;
  private destination: string;

  constructor(context: common.UIAbilityContext, deliver: Delivery) {
    this.context = context;
    this.send = deliver;
    this.destination = context.cacheDir + '/mk-received';
  }

  receive(want: Want): void {
    if (want.action === 'ohos.want.action.sendData') {
      const uri = want.uri ?? '';
      systemShare.getSharedData(want).then((data: systemShare.SharedData) => {
        if (data.getRecords().length === 0) this.fallback(uri);
        else this.records(data);
      }).catch(() => this.fallback(uri));
    } else if (want.action === 'ohos.want.action.viewData' && want.uri?.startsWith('file://')) {
      this.readFile(want.uri).catch(this.invalid);
    } else if (want.parameters?.['mkPage']) {
      const page = want.parameters['mkPage'];
      if (page === 'profiles' || page === 'proxies' || page === 'dashboard') {
        this.send(event('page', page as string));
      }
    }
  }

  async share(path: string): Promise<void> {
    const data = new systemShare.SharedData({
      utd: 'general.yaml', uri: fileUri.getUriFromPath(path), title: 'MKClash'
    });
    await new systemShare.ShareController(data).show(this.context, {});
  }

  private fallback(uri: string): void {
    if (uri.startsWith('file://')) {
      this.readFile(uri).catch(this.invalid);
    } else if (/^https?:\/\//i.test(uri) && uri.length <= 65536) {
      this.send(event('text', uri));
    } else {
      this.invalid();
    }
  }

  private invalid = (): void => {
    this.send(event('invalid', ''));
  };

  private records(data: systemShare.SharedData, point?: harmonyShare.CoordinateInfo,
    sandbox: boolean = false): void {
    const records = data.getRecords();
    if (records.length !== 1) return this.invalid();
    const record = records[0];
    const uri = record.uri ?? '';
    if (uri.startsWith('file://') || sandbox) {
      this.readFile(uri, point, sandbox).catch(this.invalid);
      return;
    }
    const text = uri || record.content || '';
    if (!text || text.length > 65536) return this.invalid();
    this.send(event('text', text));
  }

  private async readFile(uri: string, point?: harmonyShare.CoordinateInfo,
    sandbox: boolean = false): Promise<void> {
    if (!uri) throw new Error('Missing shared URI');
    const path = uri.startsWith('file://') ? new fileUri.FileUri(uri).path : uri;
    const name = path.slice(path.lastIndexOf('/') + 1);
    if (!/^[^/\\\x00-\x1f]{1,230}\.(ya?ml|txt)$/i.test(name)) throw new Error('Unsupported file');
    if (sandbox) {
      if (path !== this.destination + '/' + name) throw new Error('Invalid receive path');
    } else {
      const source = /^file:\/\/([a-zA-Z0-9._-]+)\//.exec(uri);
      if (!source || source[1] === appBundle || path.includes('/../') ||
        path.startsWith(this.context.filesDir + '/') || path.startsWith(this.context.cacheDir + '/')) {
        throw new Error('Invalid document URI');
      }
    }
    const file = await fs.open(sandbox ? path : uri, fs.OpenMode.READ_ONLY);
    try {
      const stat = await fs.stat(file.fd);
      if (!stat.isFile() || stat.size < 1 || stat.size > MAX_BYTES) throw new Error('Invalid document size');
      const buffer = new ArrayBuffer(stat.size);
      const size = await fs.read(file.fd, buffer);
      if (size !== stat.size) throw new Error('Incomplete document');
      const item = event('file', name);
      item.set('bytes', new Uint8Array(buffer));
      if (point) {
        item.set('x', point.screenX);
        item.set('y', point.screenY);
      }
      this.send(item);
    } finally {
      await fs.close(file);
      if (sandbox) await fs.unlink(path).catch(() => {});
    }
  }

  private onData = (target: harmonyShare.ReceivableTarget): void => {
    let point: harmonyShare.CoordinateInfo | undefined;
    try {
      point = target.getInfo().coordinate;
    } catch {
      point = undefined;
    }
    target.receive(this.destination, {
      onDataReceived: (data: systemShare.SharedData) => this.records(data, point, true)
    }).catch(this.invalid);
  };

  attach(windowId: number): void {
    if (deviceInfo.deviceType === 'phone' || !canIUse('SystemCapability.Collaboration.HarmonyShare')) return;
    try {
      if (!fs.accessSync(this.destination)) fs.mkdirSync(this.destination);
      const registry: harmonyShare.RecvCapabilityRegistry = {
        windowId, capabilities: [
          { utd: 'general.yaml', maxSupportedCount: 1 },
          { utd: 'general.plain-text', maxSupportedCount: 1 }
        ]
      };
      harmonyShare.on('dataReceive', registry, this.onData);
      this.receiver = registry;
    } catch {
      hilog.warn(0, 'MKShare', 'Near-field receiving unavailable');
    }
  }

  detach(): void {
    if (!this.receiver) return;
    try {
      harmonyShare.off('dataReceive', this.receiver, this.onData);
    } catch {
      hilog.warn(0, 'MKShare', 'Receiver already detached');
    }
    this.receiver = undefined;
  }
}
