import { AbilityConstant, bundleManager, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { FlutterAbility, FlutterEngine, MethodCall, MethodChannel, MethodCallHandler, MethodResult } from '@ohos/flutter_ohos';
import { VpnChannel } from '../vpn/VpnChannel';
import { DocumentChannel } from './DocumentChannel';
import { HarmonyFeatures } from './HarmonyFeatures';
import { LinkChannel } from './LinkChannel';
import { NetworkChannel } from './NetworkChannel';
import { PcWindow } from './PcWindow';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';

class PackageInfoHandler implements MethodCallHandler {
  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'getAll') {
      result.notImplemented();
      return;
    }
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      const details: Map<string, string> = new Map<string, string>();
      details.set('appName', 'MKClash');
      details.set('packageName', info.name);
      details.set('version', info.versionName);
      details.set('buildNumber', info.versionCode.toString());
      result.success(details);
    } catch (error) {
      result.error('package_info', String(error), null);
    }
  }
}

export default class EntryAbility extends FlutterAbility {
  private features?: HarmonyFeatures;
  private network?: NetworkChannel;
  private pc?: PcWindow;
  private vpn?: VpnChannel;
  private links: LinkChannel = new LinkChannel();

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.links.receive(want);
    super.onCreate(want, launchParam);
    this.features?.receive(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    super.onNewWant(want, launchParam);
    this.pc?.restore();
    this.features?.receive(want);
    this.links.receive(want);
  }

  onContinue(params: Record<string, Object>): AbilityConstant.OnContinueResult {
    return this.features?.continuePage(params) ?? AbilityConstant.OnContinueResult.REJECT;
  }

  onCollaborate(params: Record<string, Object>): AbilityConstant.CollaborateResult {
    this.pc?.restore();
    return this.features?.collaborate(params) ?? AbilityConstant.CollaborateResult.REJECT;
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    super.onWindowStageCreate(stage);
    this.pc?.attach(stage);
    this.features?.attach(stage);
  }

  onWindowStageWillDestroy(stage: window.WindowStage): void {
    this.features?.detach();
    this.pc?.detach();
    super.onWindowStageWillDestroy(stage);
  }

  cleanUpFlutterEngine(engine: FlutterEngine): void {
    this.features?.dispose();
    this.features = undefined;
    this.network?.dispose();
    this.network = undefined;
    this.pc?.dispose();
    this.pc = undefined;
    this.links.detach();
    this.vpn?.dispose();
    this.vpn = undefined;
    super.cleanUpFlutterEngine(engine);
  }

  configureFlutterEngine(engine: FlutterEngine): void {
    super.configureFlutterEngine(engine);
    GeneratedPluginRegistrant.registerWith(engine);
    this.features = new HarmonyFeatures(this.context, new MethodChannel(engine.getDartExecutor(), 'com.mikannqaq.mkclash/features'));
    this.network = new NetworkChannel(new MethodChannel(engine.getDartExecutor(), 'com.mikannqaq.mkclash/network'));
    this.pc = new PcWindow(this.context, new MethodChannel(engine.getDartExecutor(), 'com.mikannqaq.mkclash/window'));
    this.links.attach(new MethodChannel(engine.getDartExecutor(), 'com.mikannqaq.mkclash/link'));
    const infoChannel = new MethodChannel(engine.getDartExecutor(), 'dev.fluttercommunity.plus/package_info');
    infoChannel.setMethodCallHandler(new PackageInfoHandler());
    const documents = new MethodChannel(engine.getDartExecutor(), 'com.mikannqaq.mkclash/documents');
    documents.setMethodCallHandler(new DocumentChannel(this.context));
    const vpn = new MethodChannel(engine.getDartExecutor(), 'com.mikannqaq.mkclash/vpn');
    this.vpn = new VpnChannel(this.context, vpn);
  }
}
