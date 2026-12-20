import { connection } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { MethodCall, MethodCallHandler, MethodChannel, MethodResult } from '@ohos/flutter_ohos';

const WIFI = connection.NetBearType.BEARER_WIFI;
const ETHERNET = connection.NetBearType.BEARER_ETHERNET;
const VPN = connection.NetBearType.BEARER_VPN;

async function snapshot(): Promise<Map<string, Object>> {
  const nets = await connection.getAllNets();
  const primary = await connection.getDefaultNet().then((net: connection.NetHandle) => net.netId).catch(() => -1);
  const addresses: string[] = [];
  let wifi = false;
  let vpn = false;
  for (const net of nets) {
    try {
      const types = (await connection.getNetCapabilities(net)).bearerTypes;
      if (types.includes(VPN)) {
        vpn = true;
        continue;
      }
      if (types.includes(WIFI)) wifi = true;
      if (!types.includes(WIFI) && !types.includes(ETHERNET)) continue;
      const properties = await connection.getConnectionProperties(net);
      const ips = properties.linkAddresses.map((link: connection.LinkAddress) => link.address.address);
      if (net.netId === primary) {
        addresses.unshift(...ips);
      } else {
        addresses.push(...ips);
      }
    } catch {
      // A network can disappear between enumeration and the property read.
      continue;
    }
  }
  const state = new Map<string, Object>();
  state.set('wifi', wifi);
  state.set('vpn', vpn);
  state.set('addresses', addresses);
  return state;
}

export class NetworkChannel implements MethodCallHandler {
  private channel: MethodChannel;
  private observer?: connection.NetConnection;

  constructor(channel: MethodChannel) {
    this.channel = channel;
    channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'read') {
      this.watch();
      snapshot().then((state: Map<string, Object>) => result.success(state))
        .catch((error: Error) => result.error('network', error.message, null));
    } else if (call.method === 'stop') {
      this.unwatch();
      result.success(null);
    } else {
      result.notImplemented();
    }
  }

  private changed = (): void => {
    if (this.observer) this.channel.invokeMethod('changed', null);
  };

  private watch(): void {
    if (this.observer) return;
    try {
      const observer = connection.createNetConnection({
        netCapabilities: { bearerTypes: [WIFI, ETHERNET, VPN] }
      });
      observer.on('netAvailable', this.changed);
      observer.on('netLost', this.changed);
      observer.on('netConnectionPropertiesChange', this.changed);
      this.observer = observer;
      observer.register((error) => {
        if (error) {
          if (this.observer === observer) this.observer = undefined;
          hilog.warn(0, 'MKNetwork', 'Network observer unavailable: %{public}d', error.code);
        } else if (this.observer !== observer) {
          observer.unregister(() => {});
        }
      });
    } catch {
      this.observer = undefined;
      hilog.warn(0, 'MKNetwork', 'Network observer setup failed');
    }
  }

  private unwatch(): void {
    const observer = this.observer;
    this.observer = undefined;
    observer?.unregister(() => {});
  }

  dispose(): void {
    this.channel.setMethodCallHandler(null);
    this.unwatch();
  }
}
