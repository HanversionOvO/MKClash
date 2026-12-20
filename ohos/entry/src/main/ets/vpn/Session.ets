import { Want } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';

export const appBundle = 'com.mikannqaq.mkclash';
export const vpnWant: Want = { bundleName: appBundle, abilityName: 'MKClashVpn' };

export interface Session {
  id: string;
  endpoint: string;
  token: string;
  mtu: number;
  ipv6: boolean;
  routes: string[];
  trustedApplications?: string[];
  blockedApplications?: string[];
}

export function pipePath(root: string, id: string): string {
  if (!/^[0-9a-f]{24}$/.test(id)) {
    throw new Error('Invalid VPN session');
  }
  return root + '/vpn-' + id;
}

export function saveSession(root: string, session: Session): void {
  const file = fs.openSync(root + '/vpn-request.json', fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    const data = JSON.stringify(session);
    if (fs.writeSync(file.fd, data) !== data.length) {
      throw new Error('Incomplete VPN request');
    }
  } finally {
    fs.closeSync(file);
  }
}

export function readSession(root: string): Session {
  return JSON.parse(fs.readTextSync(root + '/vpn-request.json')) as Session;
}

export function clearSession(root: string): void {
  try {
    fs.unlinkSync(root + '/vpn-request.json');
  } catch {
    // The request may already have been consumed.
  }
}
