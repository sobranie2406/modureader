import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

bool isNewYearHoliday(DateTime localDate) =>
    localDate.year == 2027 && localDate.month == 1 && localDate.day <= 3;

void showNewYearGreeting(BuildContext context, SharedPreferences prefs,
    DateTime localDate, String version,
    {required bool eInk}) {
  if (!isNewYearHoliday(localDate) ||
      eInk ||
      MediaQuery.maybeOf(context)?.disableAnimations == true) {
    return;
  }
  const key = 'newYear2027Versions';
  final seen = prefs.getStringList(key) ?? const <String>[];
  final release = version.split('+').first;
  if (seen.contains(release)) return;
  final navigator = Navigator.of(context);
  late final DialogRoute<void> route;
  route = DialogRoute<void>(
    context: context,
    barrierColor: const Color(0x8005151d),
    builder: (_) => _Greeting(onEnd: () {
      if (route.isCurrent) {
        navigator.pop();
      } else if (route.isActive) {
        navigator.removeRoute(route);
      }
    }),
  );
  unawaited(navigator.push(route));
  unawaited(
      prefs.setStringList(key, [...seen, release]).catchError((_) => false));
}

const _gold = Color(0xffffe3a4);

class _Greeting extends StatelessWidget {
  const _Greeting({required this.onEnd});
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final chinese = Localizations.localeOf(context).languageCode == 'zh';
    const serif = TextStyle(
        fontFamily: 'SourceHanSerif',
        color: _gold,
        fontWeight: FontWeight.bold,
        height: 1.1);
    return Dialog(
      insetPadding: const EdgeInsets.all(22),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
            width: 332,
            height: 408,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 4600),
              onEnd: onEnd,
              builder: (_, t, child) => Transform.scale(
                scale:
                    .91 + .09 * Curves.easeOut.transform((t * 12).clamp(0, 1)),
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: CustomPaint(
                        painter: _Fireworks(t * 4.6), child: child)),
              ),
              child: Stack(children: [
                Positioned(
                    top: 7,
                    right: 7,
                    child: IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        onPressed: onEnd,
                        color: const Color(0xbffff5d8),
                        icon: const Icon(Icons.close_rounded, size: 21))),
                Positioned(
                    left: 22,
                    right: 22,
                    top: 193,
                    bottom: 87,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            ShaderMask(
                                shaderCallback: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xffe8ab56),
                                    Color(0xfffff2c4),
                                    Color(0xffefb666)
                                  ],
                                ).createShader,
                                blendMode: BlendMode.srcIn,
                                child: Text('2027',
                                    style: serif.copyWith(fontSize: 69))),
                            if (chinese)
                              Container(
                                  margin:
                                      const EdgeInsets.only(left: 9, top: 16),
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                      color: const Color(0xffb93f2e),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                          color: const Color(0xffeb9772))),
                                  child: Text('年',
                                      style: serif.copyWith(fontSize: 18))),
                          ]),
                          const SizedBox(height: 12),
                          Text(L10n.of(context).newYearGreeting,
                              style: serif.copyWith(
                                  fontSize: chinese ? 30 : 25,
                                  letterSpacing: chinese ? 9 : 1)),
                        ]))),
              ]),
            )),
      ),
    );
  }
}

class _Fireworks extends CustomPainter {
  _Fireworks(this.seconds);
  final double seconds;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final paint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -.34),
        radius: .86,
        colors: [Color(0xff194451), Color(0xff08222e), Color(0xff04131f)],
      ).createShader(bounds);
    canvas.drawRect(bounds, paint);
    paint.shader = null;
    final random = math.Random(2027);
    for (var i = 0; i < 80; i++) {
      final p = Offset(random.nextDouble() * 332, random.nextDouble() * 390);
      canvas.drawCircle(
          p,
          .4 + random.nextDouble() * .8,
          paint
            ..color =
                _gold.withValues(alpha: .36 + .22 * math.sin(seconds * 3 + i)));
    }
    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .85
      ..color = const Color(0x99eac88a);
    canvas.drawRRect(
        RRect.fromRectAndRadius(bounds.deflate(6), const Radius.circular(21)),
        paint);
    for (final side in [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(166, 369);
      canvas.scale(side, 1);
      paint
        ..strokeWidth = .85
        ..color = const Color(0x99eac88a);
      canvas.drawLine(const Offset(38, -7), const Offset(94, -7), paint);
      canvas.drawPath(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(11, -6, 26, -4)
            ..lineTo(26, -20)
            ..quadraticBezierTo(10, -22, 0, -15)
            ..close()
            ..moveTo(0, 0)
            ..quadraticBezierTo(12, -3, 30, 0)
            ..lineTo(30, -16),
          paint
            ..strokeWidth = 1.5
            ..color = _gold);
      canvas.restore();
    }
    for (final (start, x, y, radius, color) in const [
      (.0, 131.0, 92.0, 90.0, _gold),
      (.54, 247.0, 119.0, 70.0, Color(0xffff957c)),
      (1.15, 62.0, 145.0, 57.0, Color(0xff77fce0)),
      (1.86, 194.0, 77.0, 84.0, _gold),
      (2.48, 90.0, 100.0, 85.0, Color(0xffffa284)),
      (2.84, 249.0, 139.0, 61.0, Color(0xff91eadf)),
    ]) {
      final age = seconds - start;
      if (age < 0 || age > 1.8) continue;
      final center = Offset(x, y);
      final rng = math.Random(x.toInt());
      if (age < .34) {
        final a = age / .34;
        final tip = Offset.lerp(
            const Offset(166, 194), center, Curves.easeOut.transform(a))!;
        canvas.drawLine(
            Offset.lerp(tip, const Offset(166, 194), .3)!,
            tip,
            paint
              ..color = color.withValues(alpha: .6)
              ..strokeWidth = 1.2);
        canvas.drawCircle(tip, 1.5, paint);
        continue;
      }
      final t = (age - .34) / 1.46;
      final extent = 1 - math.pow(1 - t, 4).toDouble();
      for (var i = 0; i < 76; i++) {
        final ray = Offset.fromDirection(
            (i + rng.nextDouble() * .6) * math.pi * 2 / 76,
            radius * (.35 + .65 * rng.nextDouble()));
        final alpha = (1 - t * t) * (.7 + .3 * math.sin(29 * t + i));
        paint
          ..strokeWidth = 1 + rng.nextDouble()
          ..color = (i % 4 == 0 ? _gold : color).withValues(alpha: alpha);
        final tip = center + ray * extent + Offset(0, 32 * t * t);
        canvas.drawLine(tip,
            tip - ray * (.16 * (1 - t) * extent) - Offset(0, 3 * t), paint);
        paint
          ..strokeWidth = .9
          ..color = paint.color.withValues(alpha: alpha * .6);
        canvas.drawCircle(tip - ray * (.25 * extent), .5, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Fireworks oldDelegate) => seconds != oldDelegate.seconds;
}
