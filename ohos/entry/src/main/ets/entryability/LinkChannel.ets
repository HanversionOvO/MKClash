import { Want } from '@kit.AbilityKit';
import { MethodCall, MethodCallHandler, MethodChannel, MethodResult } from '@ohos/flutter_ohos';

export class LinkChannel implements MethodCallHandler {
  private channel?: MethodChannel;
  private listening: boolean = false;
  private pending: string[] = [];

  attach(channel: MethodChannel): void {
    this.detach();
    this.channel = channel;
    channel.setMethodCallHandler(this);
  }

  detach(): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = undefined;
    this.listening = false;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'takeLinks') {
      result.notImplemented();
      return;
    }
    this.listening = true;
    const links = this.pending;
    this.pending = [];
    result.success(links);
  }

  private hold(uri: string): void {
    if (this.pending.length < 8 && !this.pending.includes(uri)) this.pending.push(uri);
  }

  receive(want: Want): void {
    const uri = want.uri;
    if (!uri || !/^(mkclash|clash|clashmeta|flclash):\/\/install-config\/?\?/i.test(uri)) return;
    if (!this.listening || !this.channel) {
      this.hold(uri);
      return;
    }
    const reply: MethodResult = {
      success: () => {},
      error: () => this.hold(uri),
      notImplemented: () => this.hold(uri)
    };
    this.channel.invokeMethod('link', uri, reply);
  }
}
