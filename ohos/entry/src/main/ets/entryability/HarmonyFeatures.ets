import { AbilityConstant, common, Want, wantConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { MethodCall, MethodCallHandler, MethodChannel, MethodResult } from '@ohos/flutter_ohos';
import { ShareInbox } from './ShareInbox';
import { Collaboration } from './Collaboration';
import { publishStatus, StatusSnapshot } from './StatusForm';

export class HarmonyFeatures implements MethodCallHandler {
  private channel: MethodChannel;
  private inbox: ShareInbox;
  private peers: Collaboration;
  private root: string;
  private windowId: number = -1;
  private ready: boolean = false;
  private closed: boolean = false;
  private pending: Map<string, Object>[] = [];
  private page: string = 'dashboard';
  private state: string = '';
  private lastCard: string = '';
  private writes: Promise<void> = Promise.resolve();

  constructor(context: common.UIAbilityContext, channel: MethodChannel) {
    this.channel = channel;
    this.root = context.filesDir;
    this.inbox = new ShareInbox(context, this.deliver);
    this.peers = new Collaboration(context, this.deliver);
    channel.setMethodCallHandler(this);
  }

  private deliver = (item: Map<string, Object>): void => {
    if (this.closed) return;
    if (this.ready) {
      this.channel.invokeMethod('event', item);
    } else if (this.pending.length < 4) {
      this.pending.push(item);
    }
  };

  receive(want: Want): void {
    this.inbox.receive(want);
  }

  attach(stage: window.WindowStage): void {
    this.windowId = stage.getMainWindowSync().getWindowProperties().id;
    this.inbox.attach(this.windowId);
  }

  detach(): void {
    this.inbox.detach();
    this.windowId = -1;
  }

  continuePage(params: Record<string, Object>): AbilityConstant.OnContinueResult {
    params[wantConstant.Params.SUPPORT_CONTINUE_SOURCE_EXIT_KEY] = false;
    params[wantConstant.Params.SUPPORT_CONTINUE_PAGE_STACK_KEY] = false;
    params['mkPage'] = this.page;
    return AbilityConstant.OnContinueResult.AGREE;
  }

  collaborate(params: Record<string, Object>): AbilityConstant.CollaborateResult {
    return this.peers.accept(params) ? AbilityConstant.CollaborateResult.ACCEPT :
      AbilityConstant.CollaborateResult.REJECT;
  }

  private update(call: MethodCall): void {
    this.page = call.argument('page') as string;
    this.state = call.argument('state') as string;
    const snapshot: StatusSnapshot = {
      running: call.argument('running') as boolean,
      status: call.argument('status') as string,
      mode: call.argument('mode') as string,
      stamp: call.argument('stamp') as string
    };
    const key = snapshot.status + '/' + snapshot.mode;
    if (this.lastCard === key) return;
    this.lastCard = key;
    this.writes = this.writes.then(() => publishStatus(this.root, snapshot)).catch(() => {
      this.lastCard = '';
      hilog.warn(0, 'MKForm', 'Unable to refresh snapshot');
    });
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    this.handle(call).then((value: Object | null) => result.success(value)).catch((err: Error) => {
      result.error(err.message === 'permission' ? 'permission' : call.method, 'Feature unavailable', null);
    });
  }

  private async handle(call: MethodCall): Promise<Object | null> {
    switch (call.method) {
      case 'ready':
        this.ready = true;
        return this.pending.splice(0);
      case 'sync':
        this.update(call);
        return null;
      case 'share':
        await this.inbox.share(call.args as string);
        return null;
      case 'discover':
        return await this.peers.discover();
      case 'query':
        await this.peers.query(call.args as string);
        return null;
      case 'answer':
        await this.peers.answer(call.argument('id') as string, call.argument('accepted') ? this.state : '');
        return null;
      case 'canKnock':
        return this.peers.canKnock();
      case 'knock':
        this.peers.beginKnock(this.windowId, this.state);
        return null;
      case 'cancel':
        this.peers.cancel();
        return null;
      default:
        throw new Error('Unknown operation');
    }
  }

  dispose(): void {
    this.closed = true;
    this.peers.dispose();
    this.detach();
    this.pending = [];
    this.channel.setMethodCallHandler(null);
  }
}
