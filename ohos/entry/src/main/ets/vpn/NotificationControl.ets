import { common } from '@kit.AbilityKit';
import { BusinessError, commonEventManager } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { appBundle } from './Session';

export function settingsEvent(id: string): string {
  return appBundle + '.NOTIFICATION.' + id;
}

export function noticeId(id: string): number {
  return parseInt(id.substring(0, 7), 16) + 1;
}

export function removeNotice(id: string): void {
  notificationManager.cancel(noticeId(id)).catch((err: BusinessError) => {
    if (err.code !== 1600007) {
      hilog.warn(0x0000, 'MKClashVPN', 'Notification cleanup failed: %{public}d', err.code);
    }
  });
}

export class NotificationControl {
  private context: common.UIAbilityContext;
  private id: string = '';
  private data: string = '';
  private requested: boolean = false;
  private asking: boolean = false;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  update(id: string, settings: string): void {
    this.id = id;
    this.data = settings;
    this.deliver(true).catch((err: BusinessError) => {
      hilog.info(0x0000, 'MKClashVPN', 'Notification permission unavailable: %{public}d', err.code);
    });
  }

  async openSettings(): Promise<void> {
    await notificationManager.openNotificationSettingsWithResult(this.context);
    await this.deliver(false);
  }

  private async deliver(request: boolean): Promise<void> {
    if (!this.id || this.asking) return;
    if (!await notificationManager.isNotificationEnabled()) {
      if (!request || this.requested || !this.id) return;
      this.requested = true;
      this.asking = true;
      try {
        hilog.info(0x0000, 'MKClashVPN', 'Requesting notification permission');
        await notificationManager.requestEnableNotification(this.context);
      } finally {
        this.asking = false;
      }
    }
    if (!this.id) return;
    commonEventManager.publish(settingsEvent(this.id), { bundleName: appBundle, data: this.data }, (err) => {
      if (err) hilog.warn(0x0000, 'MKClashVPN', 'Notification settings not delivered: %{public}d', err.code);
    });
  }

  clear(): void {
    if (this.id) removeNotice(this.id);
    this.id = '';
    this.data = '';
  }
}
