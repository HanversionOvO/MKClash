import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BusinessError, deviceInfo, emitter } from '@kit.BasicServicesKit';
import { statusBarManager } from '@kit.DeskTopExtensionKit';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { MethodCall, MethodCallHandler, MethodChannel, MethodResult } from '@ohos/flutter_ohos';

import { Dock } from './Dock';

const STATUS_BAR_RATE_LIMIT = 1010710003;

interface MenuItem {
  title: string;
  code: string;
  selected?: boolean;
  children?: MenuItem[];
}

interface WindowState {
  theme: string;
  running: boolean;
  minimizeOnExit: boolean;
  tips: string;
  monochrome: boolean;
  menu: MenuItem[][];
}

function warn(operation: string, error: Object): void {
  hilog.warn(0, 'MKWindow', '%{public}s: %{public}s', operation, String(error));
}

function menuAction(): statusBarManager.StatusBarMenuAction {
  return { abilityName: 'EntryAbility', notifyOnly: true };
}

function menuEntry(row: MenuItem): statusBarManager.StatusBarMenuItem {
  const item: statusBarManager.StatusBarMenuItem = { title: row.title };
  if (row.children) {
    item.subMenu = row.children.map((child: MenuItem) => {
      const sub: statusBarManager.StatusBarSubMenuItem = {
        subTitle: child.title, menuCode: child.code, menuAction: menuAction()
      };
      if (child.selected !== undefined) sub.options = { selected: child.selected };
      return sub;
    });
  } else {
    item.menuCode = row.code;
    item.menuAction = menuAction();
    if (row.selected !== undefined) item.options = { selected: row.selected };
  }
  return item;
}

function menu(state: WindowState): statusBarManager.StatusBarGroupMenu[] {
  return state.menu.map((section: MenuItem[]) => section.map(menuEntry));
}

export class PcWindow implements MethodCallHandler {
  private readonly isPc: boolean = deviceInfo.deviceType === '2in1' || deviceInfo.deviceType === 'pc';
  private context: common.UIAbilityContext;
  private channel: MethodChannel;
  private dock?: Dock;
  private progress: number = -1;
  private main?: window.Window;
  private state?: WindowState;
  private speed: string = '';
  private tipsTimer?: number;
  private iconTimer?: number;
  private registered: boolean = false;
  private registering: boolean = false;
  private disposed: boolean = false;
  private monochrome?: statusBarManager.StatusBarIcon;
  private color?: statusBarManager.StatusBarIcon;

  constructor(context: common.UIAbilityContext, channel: MethodChannel) {
    this.context = context;
    this.channel = channel;
    if (this.isPc) this.dock = new Dock(context);
    channel.setMethodCallHandler(this);
  }

  attach(stage: window.WindowStage): void {
    if (!this.isPc) return;
    try {
      this.main = stage.getMainWindowSync();
      this.main.on('windowWillClose', this.onClose);
    } catch (error) {
      warn('attach', error);
    }
  }

  detach(): void {
    try {
      this.main?.off('windowWillClose', this.onClose);
    } catch (error) {
      warn('detach', error);
    }
    this.main = undefined;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'isPc') {
      result.success(this.isPc);
      return;
    }
    if (!this.isPc || this.disposed) {
      result.notImplemented();
      return;
    }
    try {
      if (call.method === 'sync') {
        this.sync(JSON.parse(call.args as string) as WindowState);
      } else if (call.method === 'progress') {
        this.progress = call.args as number;
        if (this.state) this.dock?.update(this.state.running, this.progress);
      } else if (call.method === 'speed') {
        this.speed = call.args as string;
        if (this.registered) this.scheduleTips();
      } else {
        result.notImplemented();
        return;
      }
      result.success(null);
    } catch (error) {
      warn('sync', error);
      result.error('window_sync', String(error), null);
    }
  }

  private sync(state: WindowState): void {
    const previous = this.state;
    this.state = state;
    if (state.running !== previous?.running) this.dock?.update(state.running, this.progress);
    if (previous?.theme !== state.theme) {
      const mode = state.theme === 'dark' ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
        state.theme === 'light' ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT :
        ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
      try {
        this.context.setColorMode(mode);
      } catch (error) {
        warn('theme', error);
      }
    }
    if (this.registered) {
      this.update(state, previous);
    } else if (!this.registering) {
      this.registering = true;
      this.register().catch((error: Error) => {
        this.registering = false;
        warn('register', error);
      });
    }
  }

  private onClose = async (): Promise<boolean> => {
    if (!this.registered || !this.state?.minimizeOnExit) return false;
    try {
      await this.context.hideAbility();
      return true;
    } catch (error) {
      warn('hide', error);
      return false;
    }
  };

  restore(): void {
    if (this.registered) this.onIcon();
  }

  private onIcon = (): void => {
    this.context.showAbility().catch((error: Error) => warn('show', error));
  };

  private onMenu = (event: emitter.EventData): void => {
    const code = event.data?.['menuCode'] as string;
    if (!code || this.disposed) return;
    if (code === 'show') {
      this.onIcon();
    } else if (code === 'start' || code === 'vpn' || code.startsWith('all')) {
      this.context.showAbility().then(() => {
        if (!this.disposed) this.channel.invokeMethod('menu', code);
      }).catch((error: Error) => warn('show', error));
    } else {
      this.channel.invokeMethod('menu', code);
    }
  };

  private async icon(name: string): Promise<image.PixelMap> {
    let source: image.ImageSource | undefined;
    try {
      const data = await this.context.resourceManager.getRawFileContent(name);
      source = image.createImageSource(data.buffer);
      return await source.createPixelMap();
    } finally {
      await source?.release();
    }
  }

  private tips(state: WindowState): string {
    return this.speed ? state.tips + '  ' + this.speed : state.tips;
  }

  private async register(): Promise<void> {
    if (!canIUse('SystemCapability.PCService.StatusBarManager') ||
      !await statusBarManager.isStatusBarCapabilitySupported(this.context)) {
      this.registering = false;
      return;
    }
    const white = await this.icon('tray_white.png');
    const black = await this.icon('tray_black.png');
    const color = await this.icon('tray_color.png');
    const state = this.state;
    if (this.disposed || !state) return;
    this.monochrome = { white, black };
    this.color = { white: color, black: color };
    const initialTips = this.tips(state);
    statusBarManager.addToStatusBar(this.context, {
      icons: state.monochrome ? this.monochrome : this.color,
      quickOperation: { title: 'MKClash', height: 1, abilityName: '' },
      hoverTips: initialTips,
      statusBarGroupMenu: menu(state)
    }, (error) => {
      this.registering = false;
      if (error) {
        warn('add', error);
        return;
      }
      if (this.disposed) {
        statusBarManager.removeFromStatusBar(this.context);
        return;
      }
      statusBarManager.on('statusBarIconClick', this.onIcon);
      statusBarManager.on('rightMenuClick', this.onMenu);
      this.registered = true;
      hilog.info(0, 'MKWindow', 'Status bar ready');
      if (this.state) {
        this.update(this.state, state);
        if (initialTips !== this.tips(this.state)) this.scheduleTips();
      }
    });
  }

  // Speed and service state arrive separately. Read both after the channel has drained.
  private scheduleTips(delay: number = 80): void {
    if (this.tipsTimer !== undefined || this.disposed) return;
    this.tipsTimer = setTimeout(() => {
      this.tipsTimer = undefined;
      if (!this.registered || !this.state) return;
      statusBarManager.updateStatusBarHoverTips(this.context, this.tips(this.state))
        .catch((error: BusinessError) => {
          if (error.code === STATUS_BAR_RATE_LIMIT && delay < 4000) {
            this.scheduleTips(Math.max(1000, delay * 2));
          } else {
            warn('tips', error);
          }
        });
    }, delay);
  }

  private updateIcon(retry: boolean = true): void {
    if (!this.registered || !this.state) return;
    const icon = this.state.monochrome ? this.monochrome : this.color;
    if (!icon) return;
    statusBarManager.updateStatusBarIcon(this.context, icon, (error) => {
      if (!error || this.disposed) return;
      if (error.code === STATUS_BAR_RATE_LIMIT && retry) {
        if (this.iconTimer !== undefined) clearTimeout(this.iconTimer);
        this.iconTimer = setTimeout(() => {
          this.iconTimer = undefined;
          this.updateIcon(false);
        }, 1200);
      } else {
        warn('icon', error);
      }
    });
  }

  private update(state: WindowState, previous?: WindowState): void {
    if (state === previous) return;
    if (state.monochrome !== previous?.monochrome) this.updateIcon();
    statusBarManager.updateStatusBarMenu(this.context, menu(state), (error) => {
      if (error) warn('menu', error);
    });
    if (state.tips !== previous?.tips) this.scheduleTips();
  }

  dispose(): void {
    this.disposed = true;
    this.dock?.dispose();
    if (this.tipsTimer !== undefined) clearTimeout(this.tipsTimer);
    if (this.iconTimer !== undefined) clearTimeout(this.iconTimer);
    this.channel.setMethodCallHandler(null);
    if (!this.registered) return;
    this.registered = false;
    statusBarManager.off('statusBarIconClick', this.onIcon);
    statusBarManager.off('rightMenuClick', this.onMenu);
    statusBarManager.removeFromStatusBar(this.context, (error) => {
      if (error) warn('remove', error);
    });
  }
}
