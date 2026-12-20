import { common, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { vpnExtension } from '@kit.NetworkKit';
import { MethodCall, MethodCallHandler, MethodChannel, MethodResult } from '@ohos/flutter_ohos';
import pipe from 'libvpn_pipe.so';
import { NotificationControl } from './NotificationControl';
import { clearSession, pipePath, saveSession, Session, vpnWant } from './Session';

// Releasing several VpnObserver wrappers crashes the API 26.0.0 native finalizer.
let observer: vpnExtension.VpnObserver | undefined;
let onDenial: (() => void) | undefined;

function observeDenial(callback: () => void): void {
  if (!observer) {
    const instance = vpnExtension.createVpnObserver();
    instance.onAuthorizationResult((accepted: boolean) => {
      if (!accepted) onDenial?.();
    });
    observer = instance;
  }
  onDenial = callback;
}

export class VpnChannel implements MethodCallHandler {
  private root: string;
  private channel: MethodChannel;
  private pending?: MethodResult;
  private timer: number = -1;
  private activeId: string = '';
  private notifications: NotificationControl;

  constructor(context: common.UIAbilityContext, channel: MethodChannel) {
    this.root = context.filesDir;
    this.notifications = new NotificationControl(context);
    this.channel = channel;
    channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'notificationSettings') {
      this.notifications.openSettings().then(() => result.success(null))
        .catch((err: Error) => result.error('notificationSettings', err.message, null));
      return;
    }
    if (call.method === 'notification') {
      if (this.activeId && call.argument('id') === this.activeId && !this.pending) {
        this.notifications.update(this.activeId, call.argument('settings') as string);
      }
      result.success(null);
      return;
    }
    if (call.method === 'stop') {
      this.stop().then(() => result.success(null)).catch((err: Error) => result.error('stop', err.message, null));
      return;
    }
    if (call.method !== 'start') {
      result.notImplemented();
      return;
    }
    if (this.activeId.length > 0) {
      result.error('busy', 'VPN session already exists', null);
      return;
    }
    try {
      this.begin(JSON.parse(call.args as string) as Session, result);
    } catch (err) {
      if (this.pending) {
        this.fail('vpn_start', String(err));
      } else {
        result.error('vpn_start', String(err), null);
      }
    }
  }

  private begin(req: Session, result: MethodResult): void {
    const path = pipePath(this.root, req.id);
    if (!pipe.listen(path)) throw new Error('Cannot open VPN control channel');
    this.activeId = req.id;
    this.pending = result;
    saveSession(this.root, req);
    observeDenial(() => {
      if (this.activeId === req.id && this.pending) this.fail('denied', 'VPN permission denied');
    });
    const want: Want = { bundleName: vpnWant.bundleName, abilityName: vpnWant.abilityName,
      parameters: { sessionId: req.id } };
    const deadline = Date.now() + 60000;
    this.timer = setInterval(() => this.receive(req.id, deadline), 100);
    vpnExtension.startVpnExtensionAbility(want).catch((err: Error) => {
      if (this.activeId === req.id && this.pending) this.fail('vpn_start', err.message);
    });
  }

  private receive(id: string, deadline: number): void {
    if (this.activeId !== id || !this.pending) return;
    const handle: number = pipe.receive();
    if (handle === -1 && Date.now() < deadline) return;
    if (handle < 0) {
      this.fail('vpn_setup', handle === -1 ? 'VPN authorization timed out' : 'System VPN setup failed');
      return;
    }
    const reply = this.pending;
    this.pending = undefined;
    this.resetListener();
    this.timer = setInterval(() => {
      if (this.activeId === id && !pipe.connected()) {
        this.stop();
        this.channel.invokeMethod('revoked', id);
      }
    }, 1500);
    reply.success(handle);
  }

  private resetListener(): void {
    clearInterval(this.timer);
    clearSession(this.root);
    onDenial = undefined;
  }

  private fail(code: string, message: string): void {
    const reply = this.pending;
    this.pending = undefined;
    this.stop().then(() => reply?.error(code, message, null));
  }

  async stop(): Promise<void> {
    if (!this.activeId) return;
    this.activeId = '';
    this.notifications.clear();
    this.resetListener();
    pipe.close();
    const reply = this.pending;
    this.pending = undefined;
    reply?.error('cancelled', 'VPN start was cancelled', null);
    try {
      await vpnExtension.stopVpnExtensionAbility(vpnWant);
    } catch (err) {
      hilog.warn(0x0000, 'MKClashVPN', 'VPN not running or permission revoked: %{public}s', String(err));
    }
  }

  dispose(): void {
    this.stop();
    this.channel.setMethodCallHandler(null);
  }
}
