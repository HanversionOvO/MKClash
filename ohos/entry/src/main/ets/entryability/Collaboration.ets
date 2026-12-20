import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { deviceInfo } from '@kit.BasicServicesKit';
import { abilityConnectionManager as ac, distributedDeviceManager as dm } from '@kit.DistributedServiceKit';
import { serviceInteraction as knock } from '@kit.ServiceCollaborationKit';
import { appBundle } from '../vpn/Session';
import { Delivery, event } from './ShareInbox';

const SERVICE = 'MKClash.Status.1';

export class Collaboration {
  private context: common.UIAbilityContext;
  private deliver: Delivery;
  private devices?: dm.DeviceManager;
  private online: Map<string, string> = new Map();
  private session?: number;
  private incoming: boolean = false;
  private peer: string = '';
  private timer?: number;
  private knockConfig?: knock.CollaborationConfig;
  private connection?: knock.Connection;
  private waiting: boolean = false;
  private pending: string = '';
  private sequence: number = 0;
  private closed: boolean = false;

  constructor(context: common.UIAbilityContext, deliver: Delivery) {
    this.context = context;
    this.deliver = deliver;
  }

  async discover(): Promise<Map<string, string>[]> {
    const auth = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(
      this.context, ['ohos.permission.DISTRIBUTED_DATASYNC']);
    if (auth.authResults[0] !== 0 || this.closed) throw new Error('permission');
    const manager = this.devices ?? dm.createDeviceManager(appBundle);
    this.devices = manager;
    const devices = await manager.getAvailableDeviceList();
    const items: Map<string, string>[] = [];
    this.online.clear();
    for (const device of devices) {
      if (!device.networkId) continue;
      const item = new Map<string, string>();
      item.set('id', device.networkId);
      item.set('name', device.deviceName);
      this.online.set(device.networkId, device.deviceName);
      items.push(item);
    }
    return items;
  }

  private timeout(): void {
    if (this.timer !== undefined) clearTimeout(this.timer);
    this.timer = setTimeout(() => this.finish('timeout'), 45000);
  }

  private finish(reason: string): void {
    if (this.timer !== undefined) clearTimeout(this.timer);
    this.timer = undefined;
    const id = this.session;
    this.session = undefined;
    this.waiting = false;
    this.pending = '';
    this.sequence++;
    if (id !== undefined) {
      try {
        ac.off('receiveMessage', id);
        ac.off('disconnect', id);
        ac.disconnect(id);
      } catch {}
      try {
        ac.destroyAbilityConnectionSession(id);
      } catch {}
    }
    const active = this.connection;
    this.connection = undefined;
    if (active) active.disconnect().catch(() => {});
    if (this.knockConfig) {
      try {
        knock.offServiceInteraction(this.knockConfig, this.knockCallbacks);
      } catch {}
      this.knockConfig = undefined;
    }
    if (reason && !this.closed) this.deliver(event('peerError', reason));
  }

  private bind(id: number, incoming: boolean): void {
    this.session = id;
    this.incoming = incoming;
    this.waiting = true;
    this.timeout();
    ac.on('disconnect', id, () => {
      if (this.session === id) this.finish(this.waiting && !this.incoming ? 'disconnected' : '');
    });
    ac.on('receiveMessage', id, (data: ac.EventCallbackInfo) => {
      if (id !== this.session || !this.waiting || !data.msg) return;
      if (this.incoming && data.msg === 'status?') {
        this.waiting = false;
        this.pending = String(++this.sequence);
        const item = event('consent', this.pending);
        item.set('name', this.peer);
        this.deliver(item);
      } else if (!this.incoming) {
        this.show(data.msg);
      }
    });
  }

  private show(message: string): void {
    const item = event('peer', message);
    item.set('name', this.peer);
    this.deliver(item);
    this.finish('');
  }

  async query(target: string): Promise<void> {
    const name = this.online.get(target);
    if (name === undefined) throw new Error('device');
    this.finish('');
    this.peer = name;
    const peerInfo: ac.PeerInfo = {
      deviceId: target, bundleName: appBundle, moduleName: 'entry', abilityName: 'EntryAbility', serviceName: SERVICE
    };
    const id = ac.createAbilityConnectionSession(SERVICE, this.context, peerInfo, {
      needSendData: true, startOptions: ac.StartOptionParams.START_IN_FOREGROUND
    });
    try {
      this.bind(id, false);
      const result = await ac.connect(id);
      if (this.session !== id) return;
      if (!result.isConnected) throw new Error('connection');
      await ac.sendMessage(id, 'status?');
    } catch {
      if (this.session !== id) return;
      this.finish('');
      throw new Error('connection');
    }
  }

  accept(params: Record<string, Object>): boolean {
    if (this.closed || this.session !== undefined || this.knockConfig) return false;
    const data = params['ohos.extra.param.key.supportCollaborateIndex'] as Record<string, Object>;
    if (!data) return false;
    const peer = data['PeerInfo'] as ac.PeerInfo;
    const token = data['ohos.dms.collabToken'] as string;
    if (!peer || peer.bundleName !== appBundle || !token ||
      (peer.serviceName && peer.serviceName !== SERVICE)) return false;
    try {
      this.peer = this.online.get(peer.deviceId) ?? 'MKClash';
      const id = ac.createAbilityConnectionSession(SERVICE, this.context, peer,
        data['ConnectOption'] as ac.ConnectOptions);
      this.bind(id, true);
      ac.acceptConnect(id, token).catch(() => {
        if (this.session === id) this.finish('connection');
      });
      return true;
    } catch {
      this.finish('');
      return false;
    }
  }

  async answer(key: string, status: string): Promise<void> {
    const id = this.session;
    if (id === undefined || !key || key !== this.pending || !this.incoming) return;
    this.pending = '';
    try {
      await ac.sendMessage(id, status || 'declined');
    } catch {
      if (this.session === id) this.finish('connection');
    }
  }

  private localStatus: string = '';
  private knockCallbacks: knock.ServiceInteractionCallback = {
    onDeviceConnect: (connection: knock.Connection) => {
      if (!this.knockConfig || this.connection) return;
      this.connection = connection;
      const bytes = new util.TextEncoder().encodeInto(this.localStatus);
      connection.sendMessage(bytes.buffer as ArrayBuffer).catch(() => {
        if (this.connection === connection) this.finish('knock');
      });
    },
    onDeviceDisconnect: (connection: knock.Connection, retCode: number) => {
      if (this.connection === connection) this.finish(this.waiting ? 'knock' : '');
    },
    onMessageReceive: (connection: knock.Connection, data: ArrayBuffer) => {
      if (connection !== this.connection || !this.waiting || data.byteLength > 1024) return;
      this.waiting = false;
      const message = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(data));
      this.deliver(event('peer', message));
      if (this.timer !== undefined) clearTimeout(this.timer);
      this.timer = setTimeout(() => this.finish(''), 1500);
    },
    onConnectFail: (retCode: number) => this.finish('knock')
  };

  canKnock(): boolean {
    return deviceInfo.deviceType === 'phone' && canIUse('SystemCapability.Collaboration.Connection');
  }

  beginKnock(windowId: number, status: string): void {
    if (!this.canKnock() || !status) throw new Error('unavailable');
    this.finish('');
    const config: knock.CollaborationConfig = { triggerType: knock.TriggerType.KNOCK, windowId, timeOut: 20 };
    this.localStatus = status;
    this.waiting = true;
    knock.onServiceInteraction(config, this.knockCallbacks);
    this.knockConfig = config;
    this.timeout();
  }

  cancel(): void {
    if (!this.incoming || this.knockConfig) this.finish('');
  }

  dispose(): void {
    this.closed = true;
    this.finish('');
    if (this.devices) {
      try {
        dm.releaseDeviceManager(this.devices);
      } catch {}
    }
  }
}
