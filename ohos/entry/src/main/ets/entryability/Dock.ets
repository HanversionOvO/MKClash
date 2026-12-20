import { common } from '@kit.AbilityKit';
import { quickBarManager } from '@kit.DeskTopExtensionKit';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

export class Dock {
  private context: common.UIAbilityContext;
  private running: boolean = false;
  private progress: number = -1;
  private applied?: boolean;
  private percentage?: number;
  private timer?: number;
  private busy: boolean = false;
  private disposed: boolean = false;
  private available?: boolean;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  update(running: boolean, progress: number): void {
    this.running = running;
    this.progress = progress;
    if (this.busy || this.disposed || this.timer !== undefined || this.available === false) return;
    this.timer = setTimeout(() => {
      this.timer = undefined;
      this.apply();
    }, 180);
  }

  private async icon(file: string): Promise<image.PixelMap> {
    const data = await this.context.resourceManager.getRawFileContent(file);
    const source = image.createImageSource(data.buffer);
    try {
      return await source.createPixelMap();
    } finally {
      await source.release();
    }
  }

  private async apply(): Promise<void> {
    const running = this.running;
    const progress = this.progress;
    this.busy = true;
    try {
      if (this.available === undefined) {
        this.available = await quickBarManager.isQuickBarCapabilitySupported(this.context);
      }
      if (!this.available || this.disposed) return;
      if (this.applied !== running) {
        const icon = await this.icon(running ? 'dock_active.png' : 'dock_idle.png');
        const plate = await this.icon('dock_plate.png');
        try {
          if (this.disposed) return;
          await quickBarManager.setQuickBarLayeredIcon(this.context, icon, plate);
          this.applied = running;
        } finally {
          await icon.release();
          await plate.release();
        }
      }
      if (progress !== this.percentage && !this.disposed) {
        if (progress < 0 || this.percentage === undefined || this.percentage < 0) {
          await quickBarManager.setProgressState(this.context, progress < 0 ?
            quickBarManager.ProgressState.NO_PROGRESS : quickBarManager.ProgressState.NORMAL);
        }
        if (progress >= 0) await quickBarManager.setProgressValue(this.context, progress, 100);
        this.percentage = progress;
      }
    } catch (error) {
      hilog.warn(0, 'MKDock', 'Dock update failed: %{public}s', String(error));
    } finally {
      this.busy = false;
      if (running !== this.running || progress !== this.progress) this.update(this.running, this.progress);
    }
  }

  dispose(): void {
    this.disposed = true;
    if (this.timer !== undefined) clearTimeout(this.timer);
    if (this.available && this.percentage !== -1) {
      quickBarManager.setProgressState(this.context, quickBarManager.ProgressState.NO_PROGRESS).catch(() => {});
    }
  }
}
