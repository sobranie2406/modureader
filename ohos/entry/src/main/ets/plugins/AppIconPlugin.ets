import { FlutterPlugin, FlutterPluginBinding, MethodCall, MethodCallHandler,
  MethodChannel, MethodResult } from '@ohos/flutter_ohos';
import { bundleManager } from '@kit.AbilityKit';

export default class AppIconPlugin implements FlutterPlugin, MethodCallHandler {
  private channel: MethodChannel | null = null;

  getUniqueClassName(): string { return 'ModuAppIconPlugin'; }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'com.modu.reader/app_icon');
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'supported' && call.method !== 'set') {
      result.notImplemented();
      return;
    }
    this.handle(call, result);
  }

  private async handle(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      if (typeof bundleManager.getAlternateIcons !== 'function' ||
          typeof bundleManager.setAlternateIcon !== 'function') {
        result.success(false);
        return;
      }
      const icons = await bundleManager.getAlternateIcons();
      if (call.method === 'supported') {
        result.success(icons.length > 0);
        return;
      }
      const id = call.args as string;
      const name = id === 'modu' ? '' : id;
      const active = icons.find(icon => icon.enabled);
      if ((active?.iconName ?? '') !== name) {
        await bundleManager.setAlternateIcon(name);
      }
      result.success(null);
    } catch (_) {
      result.error('app_icon', 'Alternate icon unavailable', null);
    }
  }
}
