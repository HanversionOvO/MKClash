import { WantAgent, wantAgent } from '@kit.AbilityKit';
import { BusinessError, commonEventManager, power } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import pipe from 'libvpn_pipe.so';
import { appBundle } from './Session';
import { noticeId, removeNotice, settingsEvent } from './NotificationControl';

interface NoticeSettings {
  title: string;
  stopText: string;
  onlyProxy: boolean;
}

function rate(bytes: number): string {
  if (bytes < 1024) return Math.floor(bytes) + ' B/s';
  if (bytes < 1048576) return (bytes / 1024).toFixed(1) + ' KB/s';
  return (bytes / 1048576).toFixed(1) + ' MB/s';
}

export class VpnNotice {
  private id: string;
  private stopAction: string;
  private subscriber?: commonEventManager.CommonEventSubscriber;
  private settings?: NoticeSettings;
  private openAgent?: WantAgent;
  private stopAgent?: WantAgent;
  private totals: number[] = [];
  private sampled: number = 0;
  private last: string = '';
  private published: boolean = false;
  private busy: boolean = false;
  private closed: boolean = false;
  private started: number = Date.now();

  constructor(id: string) {
    this.id = id;
    this.stopAction = appBundle + '.DISCONNECT.' + id;
  }

  async listen(stop: () => void): Promise<void> {
    const subscriber = commonEventManager.createSubscriberSync({
      events: [settingsEvent(this.id), this.stopAction],
      publisherBundleName: appBundle
    });
    await commonEventManager.subscribeToEvent(subscriber, (event) => {
      if (this.closed) return;
      if (event.event === this.stopAction && this.settings?.stopText) {
        hilog.info(0x0000, 'MKClashVPN', 'Disconnect from notification');
        stop();
      } else if (event.event === settingsEvent(this.id) && event.data) {
        const next = JSON.parse(event.data) as NoticeSettings;
        if (next.onlyProxy !== this.settings?.onlyProxy) this.totals = [];
        this.settings = next;
        this.update();
      }
    });
    if (this.closed) commonEventManager.unsubscribe(subscriber);
    else this.subscriber = subscriber;
  }

  private speeds(onlyProxy: boolean): string {
    const totals = pipe.traffic(onlyProxy);
    const now = Date.now();
    const elapsed = (now - this.sampled) / 1000;
    const valid = this.totals.length === 2 && totals.length === 2 && elapsed > 0;
    const up = valid ? Math.max(0, totals[0] - this.totals[0]) / elapsed : 0;
    const down = valid ? Math.max(0, totals[1] - this.totals[1]) / elapsed : 0;
    this.totals = totals;
    this.sampled = now;
    return '↑ ' + rate(up) + '    ↓ ' + rate(down);
  }

  update(): void {
    if (this.closed || !this.settings || this.busy) return;
    this.busy = true;
    this.publish(this.settings).catch((err: BusinessError) => {
      if (err.code === 1600007 || err.code === 1600004 || err.code === 1600005) {
        this.settings = undefined;
      }
      hilog.warn(0x0000, 'MKClashVPN', 'Notification not published: %{public}d', err.code);
    }).finally(() => {
      this.busy = false;
    });
  }

  private async publish(settings: NoticeSettings): Promise<void> {
    if (this.published && !power.isActive()) {
      this.totals = [];
      return;
    }
    const text = this.speeds(settings.onlyProxy);
    const key = settings.title + settings.stopText + text;
    if (this.last === key) return;
    const id = noticeId(this.id);
    if (!this.openAgent) {
      this.openAgent = await wantAgent.getWantAgent({
        wants: [{ bundleName: appBundle, abilityName: 'EntryAbility' }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG]
      });
    }
    const buttons: notificationManager.NotificationActionButton[] = [];
    if (settings.stopText) {
      if (!this.stopAgent) {
        this.stopAgent = await wantAgent.getWantAgent({
          wants: [{ bundleName: appBundle, action: this.stopAction }],
          actionType: wantAgent.OperationType.SEND_COMMON_EVENT,
          requestCode: id,
          actionFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG]
        });
      }
      buttons.push({ title: settings.stopText, wantAgent: this.stopAgent });
    }
    if (this.closed || settings !== this.settings) return;
    await notificationManager.publish({
      id: id,
      notificationSlotType: notificationManager.SlotType.CONTENT_INFORMATION,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: { title: settings.title, text: text }
      },
      isAlertOnce: true,
      distributedOption: { isDistributed: false },
      tapDismissed: false,
      deliveryTime: this.started,
      updateOnly: this.published,
      wantAgent: this.openAgent,
      actionButtons: buttons
    });
    if (this.closed) {
      removeNotice(this.id);
      return;
    }
    if (!this.published) hilog.info(0x0000, 'MKClashVPN', 'VPN notification posted');
    this.last = key;
    this.published = true;
  }

  close(): void {
    if (this.closed) return;
    this.closed = true;
    if (this.published) removeNotice(this.id);
    if (this.subscriber) commonEventManager.unsubscribe(this.subscriber);
  }
}
