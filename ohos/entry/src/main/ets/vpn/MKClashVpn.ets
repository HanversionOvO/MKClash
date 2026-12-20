import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { connection, vpnExtension, VpnExtensionAbility } from '@kit.NetworkKit';
import pipe from 'libvpn_pipe.so';
import { VpnNotice } from './VpnNotice';
import { appBundle, pipePath, readSession, Session, vpnWant } from './Session';

function address(cidr: string): connection.LinkAddress {
  const parts = cidr.split('/');
  const family = parts[0].includes(':') ? 2 : 1;
  const prefix = Number(parts[1]);
  if (parts.length !== 2 || !Number.isInteger(prefix) || prefix < 0 || prefix > (family === 2 ? 128 : 32)) {
    throw new Error('Invalid route prefix');
  }
  return { address: { address: parts[0], family: family }, prefixLength: prefix };
}

function route(cidr: string): connection.RouteInfo {
  const dest = address(cidr);
  const family = dest.address.family;
  return {
    interface: '',
    destination: dest,
    gateway: { address: family === 2 ? '::' : '0.0.0.0', family: family },
    hasGateway: false,
    isDefaultRoute: dest.prefixLength === 0
  };
}

function config(request: Session): vpnExtension.VpnConfig {
  const addresses: connection.LinkAddress[] = [address('198.18.0.1/30')];
  const dns: string[] = ['198.18.0.2'];
  if (request.ipv6) {
    addresses.push(address('fdfe:dcba:9876::1/126'));
    dns.push('fdfe:dcba:9876::2');
  }
  if (request.routes.length === 0 || request.routes.length > 10000 || request.mtu < 1280 || request.mtu > 1500) {
    throw new Error('Invalid route count or MTU');
  }
  const config: vpnExtension.VpnConfig = {
    addresses: addresses,
    routes: request.routes.map((cidr: string): connection.RouteInfo => route(cidr)),
    dnsAddresses: dns,
    mtu: request.mtu,
    isIPv4Accepted: true,
    isIPv6Accepted: request.ipv6,
    isBlocking: false
  };
  const trusted = request.trustedApplications;
  const blocked = request.blockedApplications;
  if (trusted !== undefined) {
    if (blocked !== undefined || !trusted.length || trusted.length > 256 || trusted.includes(appBundle)) {
      throw new Error('Invalid VPN allow list');
    }
    config.trustedApplications = trusted;
  } else {
    if (blocked && blocked.length > 255) throw new Error('Invalid VPN exclusion list');
    config.blockedApplications = [appBundle, ...(blocked ?? [])];
  }
  return config;
}

export default class MKClashVpn extends VpnExtensionAbility {
  private vpn?: vpnExtension.VpnConnection;
  private network?: connection.NetConnection;
  private notice?: VpnNotice;
  private timer: number = -1;
  private ended: boolean = false;

  onCreate(want: Want): void {
    this.launch(want).catch((err: Error) => {
      hilog.error(0x0000, 'MKClashVPN', 'VPN extension start failed: %{public}s', err.message);
      this.finish();
    });
  }

  private async launch(want: Want): Promise<void> {
    const req = readSession(this.context.filesDir);
    const id = want.parameters?.sessionId;
    if (id && id !== req.id) {
      throw new Error('Stale VPN start');
    }
    if (!pipe.connect(pipePath(this.context.filesDir, req.id))) {
      throw new Error('Unable to reach VPN client');
    }
    const vpn = vpnExtension.createVpnConnection(this.context);
    this.vpn = vpn;
    await vpn.protectProcessNet();
    if (this.ended) return;
    this.notice = new VpnNotice(req.id);
    try {
      await this.notice.listen(() => this.finish());
    } catch {
      hilog.warn(0x0000, 'MKClashVPN', 'Notification listener unavailable');
    }
    if (this.ended) return;
    const fd = await vpn.create(config(req));
    // destroy() owns the original descriptor. Concord adopts only a duplicate.
    if (this.ended || !pipe.serve(fd, req.endpoint, req.token)) {
      throw new Error('Cannot start Concord in VPN extension');
    }
    hilog.info(0x0000, 'MKClashVPN', 'Concord is serving inside VPN extension');
    this.observeNetwork();
    this.timer = setInterval(() => {
      if (!pipe.connected()) this.finish();
      else this.notice?.update();
    }, 2000);
  }

  private observeNetwork(): void {
    try {
      const network = connection.createNetConnection();
      let previous = connection.getDefaultNetSync().netId;
      let lost = false;
      network.on('netLost', (net: connection.NetHandle) => {
        if (net.netId === previous) lost = true;
      });
      network.on('netAvailable', (net: connection.NetHandle) => {
        if (this.ended || net.netId === 0 || (!lost && net.netId === previous)) return;
        previous = net.netId;
        lost = false;
        if (!pipe.networkChanged()) {
          hilog.warn(0x0000, 'MKClashVPN', 'Network change not delivered');
        }
      });
      network.register((err) => {
        if (err) {
          hilog.warn(0x0000, 'MKClashVPN', 'Network observer unavailable: %{public}d', err.code);
        } else if (this.ended) {
          network.unregister(() => {});
        } else {
          this.network = network;
          hilog.info(0x0000, 'MKClashVPN', 'Default network observer ready');
        }
      });
    } catch {
      hilog.warn(0x0000, 'MKClashVPN', 'Network observer setup failed');
    }
  }

  private finish(): void {
    if (this.ended) return;
    this.cleanup();
    vpnExtension.stopVpnExtensionAbility(vpnWant).catch((err: Error) => {
      hilog.warn(0x0000, 'MKClashVPN', 'Extension stop failed: %{public}s', err.message);
    });
  }

  private cleanup(): void {
    this.ended = true;
    clearInterval(this.timer);
    try {
      this.notice?.close();
    } catch {
      hilog.warn(0x0000, 'MKClashVPN', 'Notification listener already closed');
    }
    this.notice = undefined;
    const network = this.network;
    this.network = undefined;
    try {
      network?.unregister(() => {});
    } catch {
      hilog.warn(0x0000, 'MKClashVPN', 'Network observer already closed');
    }
    pipe.close();
    const vpn = this.vpn;
    this.vpn = undefined;
    if (vpn) {
      vpn.destroy().catch((err: Error) => {
        hilog.warn(0x0000, 'MKClashVPN', 'VPN destroy failed: %{public}s', err.message);
      });
    }
  }

  onDestroy(): void {
    this.cleanup();
  }
}
