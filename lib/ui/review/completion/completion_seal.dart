import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/completion/session_completion_theme.dart';

/// Печать завершения C: белый круг, мятное кольцо, синяя галочка.
class CompletionSeal extends StatelessWidget {
  /// Создаёт печать.
  const CompletionSeal({this.compact = false, super.key});

  /// Компактный размер для 130–150 % и низких окон.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final double size = compact ? 64 : 104;
    final Color mint = SessionCompletionTheme.mintFill(context);
    final Color blue = SessionCompletionTheme.primary(context);
    return ExcludeSemantics(
      child: SizedBox(
        width: size + 46,
        height: size + 46,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: <Widget>[
            CustomPaint(
              size: Size(size + 46, size + 46),
              painter: _OrbitPainter(tint: mint),
            ),
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: SessionCompletionTheme.surface(context),
                shape: BoxShape.circle,
                border: Border.all(color: mint, width: 1.2),
                boxShadow: SessionCompletionTheme.sheetShadow(context),
              ),
              child: Center(
                child: Container(
                  width: size - 18,
                  height: size - 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: mint.withValues(alpha: 0.55)),
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: compact ? 26 : 38,
                    color: blue,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Мягкие орбиты вокруг печати; декоративны, не содержат данных.
class _OrbitPainter extends CustomPainter {
  const _OrbitPainter({required this.tint});

  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = tint.withValues(alpha: 0.55);
    final Rect outer = Rect.fromLTWH(4, 4, size.width - 8, size.height - 8);
    canvas.drawArc(outer, math.pi * 0.92, math.pi * 0.72, false, paint);
    final Rect inner = Rect.fromLTWH(
      size.width * 0.5 - 14,
      size.height * 0.5 - 14,
      28,
      28,
    );
    canvas.drawArc(inner, math.pi * 0.1, math.pi * 0.55, false, paint);
  }

  @override
  bool shouldRepaint(_OrbitPainter oldDelegate) => oldDelegate.tint != tint;
}
