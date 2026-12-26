import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Abstract artwork, independent of the recording and its volume.
class Ribbon extends CustomPainter {
  const Ribbon();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x805B42D1), Color(0x00281E51)],
          radius: 0.9,
        ).createShader(rect),
    );
    for (int layer = 0; layer < 2; layer++) {
      final shader = LinearGradient(
        colors: layer == 0
            ? const [
                Color(0xFF7375FE),
                Color(0xFF9D8BFF),
                Color(0xFFDCABFF),
                Color(0xFFFF8DAE),
              ]
            : const [
                Color(0xFF51D6FB),
                Color(0xFF7C89FF),
                Color(0xFFBC8DFF),
                Color(0xFFF596E4),
              ],
      ).createShader(rect);
      for (int i = 0; i < 38; ++i) {
        final t = i / 37;
        final curve = Path();
        for (int k = 0; k <= 200; k++) {
          final x = k / 200;
          final a = math.sin(math.pi * x);
          final y =
              0.5 +
              (0.11 + 0.21 * a) *
                  math.sin(x * math.pi * 3.9 - t * 2.1 + layer * 1.7 - 0.5) *
                  math.cos((x - .5) * math.pi * 2.4 + t * .7) +
              (t - .5) * .25 +
              layer * .03;
          if (k == 0) {
            curve.moveTo(0, y * h);
          } else {
            curve.lineTo(w * x, y * h);
          }
        }
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .78
          ..shader = shader
          ..color = Colors.white.withValues(
            alpha: .12 + .54 * math.pow(t, 4).toDouble(),
          );
        canvas.drawPath(curve, p);
      }
    }
  }

  @override
  bool shouldRepaint(Ribbon oldDelegate) => false;
}

class VoiceMark extends StatelessWidget {
  const VoiceMark({super.key});
  @override
  Widget build(BuildContext context) => Container(
    height: 38,
    width: 38,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(13),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFECDAFF), Color(0xFFA499FF)],
      ),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [8.0, 16.0, 24.0, 14.0, 8.0]
          .map(
            (v) => Container(
              height: v,
              width: 3,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: const Color(0xFF201636),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          )
          .toList(),
    ),
  );
}
