import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: implementation_imports, depend_on_referenced_packages
import 'package:flutter_inappwebview_windows/src/in_app_webview/custom_platform_view.dart';

void main() {
  testWidgets('Windows WebView resizes on DPI changes without a logical resize',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const manager =
        MethodChannel('com.pichillilorenzo/flutter_inappwebview_manager');
    const surface =
        MethodChannel('com.pichillilorenzo/custom_platform_view_42');
    const events =
        MethodChannel('com.pichillilorenzo/custom_platform_view_42_events');
    final sizes = <List<Object?>>[];
    messenger.setMockMethodCallHandler(manager, (call) async => 42);
    messenger.setMockMethodCallHandler(events, (call) async => null);
    messenger.setMockMethodCallHandler(surface, (call) async {
      if (call.method == 'setSize') sizes.add(call.arguments as List<Object?>);
      return null;
    });
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    const view = Directionality(
      textDirection: TextDirection.ltr,
      child: CustomPlatformView(),
    );
    await tester.pumpWidget(view);
    await tester.pumpAndSettle();
    expect(sizes.last, [1920, 1080, 1]);

    sizes.clear();
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(3840, 2160);
    await tester.pumpAndSettle();
    expect(sizes, [
      [1920, 1080, 2]
    ]);

    tester.view.physicalSize = const Size(1439, 1080);
    await tester.pumpAndSettle();
    expect(sizes.last, [719.5, 540, 2]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
