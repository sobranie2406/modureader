import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/plugins/plugin_ui_driver.dart';

/// Proves the UI driver works against a real widget tree.
///
/// This is the claim that matters for an agent: it can see what is on screen
/// and press it without a mouse or a model that can read pixels.
void main() {
  Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('a snapshot reports labels, ids and the actions a node takes',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(app(Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextButton(onPressed: () => taps++, child: const Text('插件')),
        const Text('只读文字'),
      ]),
    )));
    await tester.pumpAndSettle();

    final nodes = await PluginUiDriver().read();
    final texts = nodes.map((node) => node.text).toList();
    expect(texts, contains('插件'));
    expect(texts, contains('只读文字'));

    final button = nodes.firstWhere((node) => node.label == '插件');
    expect(button.actions, contains('tap'));
    expect(button.id, greaterThan(0));

    // A plain label advertises nothing to press.
    final label = nodes.firstWhere((node) => node.label == '只读文字');
    expect(label.actions, isEmpty);
    expect(taps, 0);
  });

  testWidgets('perform taps the node the snapshot named', (tester) async {
    var taps = 0;
    await tester.pumpWidget(app(Center(
      child: TextButton(onPressed: () => taps++, child: const Text('确认')),
    )));
    await tester.pumpAndSettle();

    final driver = PluginUiDriver();
    final button = (await driver.read()).firstWhere((n) => n.label == '确认');
    await driver.perform(button.id, 'tap');
    await tester.pumpAndSettle();

    expect(taps, 1);
  });

  testWidgets('perform rejects an action the node never advertised',
      (tester) async {
    await tester.pumpWidget(app(const Center(child: Text('只是文字'))));
    await tester.pumpAndSettle();

    final driver = PluginUiDriver();
    final label = (await driver.read()).firstWhere((n) => n.label == '只是文字');
    await expectLater(
        driver.perform(label.id, 'tap'), throwsA(isA<StateError>()));
  });

  testWidgets('perform rejects an invented action name', (tester) async {
    await tester.pumpWidget(app(Center(
      child: TextButton(onPressed: () {}, child: const Text('目标')),
    )));
    await tester.pumpAndSettle();

    final driver = PluginUiDriver();
    final node = (await driver.read()).firstWhere((n) => n.label == '目标');
    await expectLater(
        driver.perform(node.id, 'launchMissiles'), throwsA(isA<StateError>()));
  });

  testWidgets('setText enters text into a field', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(app(Center(
      child: TextField(controller: controller, autofocus: true),
    )));
    await tester.pumpAndSettle();

    final driver = PluginUiDriver();
    final field =
        (await driver.read()).firstWhere((n) => n.actions.contains('setText'));
    await driver.perform(field.id, 'setText', text: '你好');
    await tester.pumpAndSettle();

    expect(controller.text, '你好');
  });

  testWidgets('an id that is not on screen fails instead of guessing',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(app(Center(
      child: TextButton(onPressed: () => taps++, child: const Text('唯一按钮')),
    )));
    await tester.pumpAndSettle();

    final driver = PluginUiDriver();
    final live = (await driver.read()).firstWhere((n) => n.label == '唯一按钮');
    // A second snapshot names the same control, so an agent may reuse the id.
    expect((await driver.read()).map((n) => n.id), contains(live.id));

    await expectLater(
        driver.perform(live.id + 10000, 'tap'), throwsA(isA<StateError>()));
    expect(taps, 0, reason: 'a failed lookup must not tap something else');
  });

  testWidgets('a capture without a mounted boundary fails clearly',
      (tester) async {
    await tester.pumpWidget(app(const Center(child: Text('没有边界'))));
    await tester.pumpAndSettle();
    await expectLater(PluginUiCapture().png(), throwsA(isA<StateError>()));
  });

  testWidgets('a capture returns PNG bytes from the boundary it was given',
      (tester) async {
    await tester.pumpWidget(RepaintBoundary(
      key: PluginUiCapture.boundaryKey,
      child: app(const Center(child: Text('截图'))),
    ));
    await tester.pumpAndSettle();

    // Encoding a frame needs the real engine, not the fake clock the widget
    // tester installs; runAsync is the documented way to reach it.
    final bytes = await tester.runAsync(() => PluginUiCapture().png());
    expect(bytes, isNotNull);
    expect(bytes, isNotEmpty);
    // PNG magic: an agent can hand these bytes straight to an image decoder.
    expect(bytes!.take(4), [0x89, 0x50, 0x4E, 0x47]);
  });

  testWidgets('a pointer tap is hit-tested and routed like a real finger',
      (tester) async {
    final hits = <String>[];
    await tester.pumpWidget(app(Center(
      child: Listener(
        onPointerDown: (_) => hits.add('down'),
        onPointerUp: (_) => hits.add('up'),
        child: Container(width: 200, height: 200, color: Colors.blue),
      ),
    )));
    await tester.pumpAndSettle();

    // The test surface is 800x600 and the box is centred at (400,300); a point
    // outside it would hit nothing and prove nothing.
    await PluginPointerDriver().tap(const Offset(400, 300));
    // Down and up land in the same frame, so one pump renders the first and a
    // second lets the recogniser resolve the second.
    await tester.pump();
    await tester.pump();
    expect(hits, ['down', 'up'],
        reason: 'the tap must reach the widget under the point');

    hits.clear();
    await PluginPointerDriver().tap(const Offset(10, 10));
    await tester.pump();
    await tester.pump();
    expect(hits, isEmpty, reason: 'a miss must not be delivered elsewhere');
  });
}
