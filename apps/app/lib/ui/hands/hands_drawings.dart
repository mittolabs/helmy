import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../data/repositories/hands_repository.dart';
import '../../domain/hands.dart';
import '../core/ashlar/theme.dart';
import 'hands_bar.dart';

/// What Hands draws over the screen: where its pointer is going, and what it
/// shows the person. Sits over every app and lets clicks through.
class HandsDrawings extends StatelessWidget {
  const HandsDrawings({super.key, required this.hands, required this.pace});
  final HandsRepository hands;
  final Duration pace;

  /// Its own color: it is over other apps, light and dark, not over Helmy.
  static const ink = Color(0xFFE8452C);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hands,
    builder: (context, _) {
      return Stack(
        fit: .expand,
        children: [
          for (final m in hands.marks) ...[
            Positioned.fill(
              child: IgnorePointer(child: CustomPaint(painter: _MarkPainter(m, _colorOf(m)))),
            ),
            if (m.words.isNotEmpty) _words(context, m, _colorOf(m)),
            Positioned(
              left: m.box.x - 22,
              top: m.box.y - 22,
              child: HandsX(onPressed: () => hands.clear(m)),
            ),
          ],
          if (hands.aim case final at?) ...[
            AnimatedPositioned(
              duration: pace,
              curve: Curves.easeOutCubic,
              left: at.x + at.w / 2 - 2,
              top: at.y + at.h / 2 - 2,
              child: IgnorePointer(
                child: CustomPaint(size: const Size(22, 26), painter: const _PointerPainter()),
              ),
            ),
          ],
        ],
      );
    },
  );

  static Color _colorOf(HandsMark m) =>
      m.color.isEmpty ? ink : Color(0xFF000000 | int.parse(m.color.substring(1), radix: 16));

  /// The words, under what they are about, or over it at the screen's foot.
  Widget _words(BuildContext context, HandsMark m, Color color) {
    final t = AshlarTheme.of(context);
    final screen = MediaQuery.sizeOf(context);
    final low = m.box.y + m.box.h + 90 > screen.height;
    const width = 260.0;
    final left = math.max(
      8.0,
      math.min(m.box.x + m.box.w / 2 - width / 2, screen.width - width - 8),
    );
    return Positioned(
      left: left,
      width: width,
      top: low ? null : m.box.y + m.box.h + 14,
      bottom: low ? screen.height - m.box.y + 14 : null,
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: const .symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: color,
              borderRadius: .circular(10),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8)],
            ),
            child: Text(
              m.words,
              textAlign: .center,
              style: t.text.sm.copyWith(
                fontWeight: .w600,
                color: color.computeLuminance() > .45
                    ? const Color(0xFF111111)
                    : const Color(0xFFFFFFFF),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.mark, this.color);
  final HandsMark mark;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final b = mark.box;
    final r = Rect.fromLTWH(b.x, b.y, b.w, b.h).inflate(6);
    final line = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 3.5
      ..strokeCap = .round;
    switch (mark.kind) {
      case 'box':
        canvas.drawRRect(.fromRectAndRadius(r, const .circular(8)), line);
      case 'circle':
        canvas.drawOval(r.inflate(math.min(r.shortestSide * .25, 14)), line);
      case 'arrow':
        // From the side with more room, ending at the edge.
        final fromLeft = r.left > size.width / 2;
        final tip = fromLeft ? r.centerLeft : r.centerRight;
        final away = fromLeft ? -1 : 1;
        final tail = tip + Offset(away * 90, -50);
        canvas.drawPath(
          Path()
            ..moveTo(tail.dx, tail.dy)
            ..quadraticBezierTo(tip.dx + away * 60, tip.dy, tip.dx, tip.dy)
            ..moveTo(tip.dx + away * 14, tip.dy - 9)
            ..lineTo(tip.dx, tip.dy)
            ..lineTo(tip.dx + away * 14, tip.dy + 9),
          line,
        );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.mark != mark || old.color != color;
}

/// Its pointer: an arrow in its own color, edged in white to show on anything.
class _PointerPainter extends CustomPainter {
  const _PointerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final arrow = Path()
      ..moveTo(2, 2)
      ..lineTo(w - 2, h * .58)
      ..lineTo(w * .52, h * .64)
      ..lineTo(w * .3, h - 2)
      ..close();
    canvas
      ..drawShadow(arrow, const Color(0xFF000000), 3, true)
      ..drawPath(arrow, Paint()..color = HandsDrawings.ink)
      ..drawPath(
        arrow,
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..style = .stroke
          ..strokeWidth = 2
          ..strokeJoin = .round,
      );
  }

  @override
  bool shouldRepaint(_PointerPainter old) => false;
}
