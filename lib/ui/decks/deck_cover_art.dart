import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_tokens.dart';

/// Узор генеративной обложки колоды (B3, ORCH3).
enum DeckCoverPattern {
  /// Тонкая сетка с наклоном.
  grid,

  /// Мягкие волны.
  waves,

  /// Расходящиеся лучи из угла.
  rays,
}

/// Детерминированная спецификация обложки колоды (B3, ORCH3).
///
/// Узор и его параметры выводятся только из `deck.id`: одинаковый id всегда
/// даёт одинаковый seed, узор, шаг, наклон и фазу. Никакого `Random` без seed
/// и никаких зависимостей от времени/размера экрана — обложка не «мерцает»
/// между кадрами и пересборками.
@immutable
class DeckCoverSpec {
  /// Создаёт спецификацию напрямую (нужно тестам/превью).
  const DeckCoverSpec({required this.seed, required this.pattern});

  /// Выводит спецификацию из идентификатора колоды.
  factory DeckCoverSpec.fromId(String deckId) {
    final int seed = deckCoverSeed(deckId);
    return DeckCoverSpec(
      seed: seed,
      pattern: DeckCoverPattern.values[seed % DeckCoverPattern.values.length],
    );
  }

  /// Стабильный seed (FNV-1a по UTF-16 code units).
  final int seed;

  /// Узор обложки.
  final DeckCoverPattern pattern;

  /// Шаг сетки/волны в логических пикселях (14–30).
  double get spacing => 14 + (seed % 5) * 4;

  /// Наклон сетки/лучей в радианах (±0,06).
  double get tilt => (((seed >> 3) % 7) - 3) * 0.02;

  /// Фаза волны (0…2π).
  double get phase => ((seed >> 7) % 100) / 100 * math.pi * 2;

  @override
  bool operator ==(Object other) =>
      other is DeckCoverSpec && other.seed == seed && other.pattern == pattern;

  @override
  int get hashCode => Object.hash(seed, pattern);
}

/// Детерминированный хэш идентификатора колоды (FNV-1a, 31 бит).
///
/// `String.hashCode` не является контрактом платформы (на web/VM различается),
/// поэтому обложка использует собственный стабильный хэш.
int deckCoverSeed(String deckId) {
  int hash = 0x811c9dc5;
  for (final int unit in deckId.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash & 0x7fffffff;
}

/// Генеративная геометрическая обложка колоды (B3, ORCH3).
///
/// Рисуется [CustomPainter]-ом по seed из `deck.id`: тонкие линии в акцентных
/// цветах темы, мягко затухающие к краю. Детерминированно, легко (без
/// текстур/шейдеров/картинок) и стоит в `RepaintBoundary`, чтобы перерисовка
/// карточки не перерисовывала узор.
///
/// Виджет декоративный: семантику и указатель не перехватывает.
class DeckCoverArt extends StatelessWidget {
  /// Создаёт обложку колоды.
  const DeckCoverArt({
    required this.deckId,
    this.opacity = 1,
    this.pattern,
    super.key,
  });

  /// Идентификатор колоды — единственный источник узора.
  final String deckId;

  /// Множитель непрозрачности линий (0…1): фон не должен спорить с текстом.
  final double opacity;

  /// Перекрыть узор (превью); `null` — узор из [deckId].
  final DeckCoverPattern? pattern;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final DeckCoverSpec spec = DeckCoverSpec.fromId(deckId);
    return RepaintBoundary(
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: CustomPaint(
            key: ValueKey<String>('deck-cover-$deckId'),
            painter: DeckCoverPainter(
              spec: pattern == null
                  ? spec
                  : DeckCoverSpec(seed: spec.seed, pattern: pattern!),
              accent: AppColors.deckPrimary(scheme),
              secondary: AppColors.deckMintFill(scheme),
              brightness: scheme.brightness,
              opacity: opacity.clamp(0, 1),
            ),
          ),
        ),
      ),
    );
  }
}

/// Рисует узор обложки по [DeckCoverSpec].
class DeckCoverPainter extends CustomPainter {
  /// Создаёт painter.
  DeckCoverPainter({
    required this.spec,
    required this.accent,
    required this.secondary,
    required this.brightness,
    this.opacity = 1,
  });

  /// Спецификация узора.
  final DeckCoverSpec spec;

  /// Основной акцент темы.
  final Color accent;

  /// Второй акцент (мятный) — для лучей/пересечений.
  final Color secondary;

  /// Яркость темы: в тёмной линии чуть заметнее.
  final Brightness brightness;

  /// Множитель непрозрачности.
  final double opacity;

  static const double _lineWidth = 1;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !size.width.isFinite || !size.height.isFinite) return;
    // Узор не должен выходить за отведённую ему область: линии сетки/лучей
    // рисуются «с запасом» по длине, и без обрезки они закрашивали бы всю
    // карточку (рендер не клипует CustomPaint автоматически).
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final double base = brightness == Brightness.dark ? 0.20 : 0.14;
    final double alpha = (base * opacity).clamp(0, 0.35);

    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _lineWidth
      ..strokeCap = StrokeCap.round
      // Мягкое затухание к правому нижнему краю: линии не «обрубаются».
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, size.height),
        <Color>[
          accent.withValues(alpha: alpha),
          accent.withValues(alpha: alpha * 0.55),
          accent.withValues(alpha: 0),
        ],
        <double>[0, 0.45, 1],
      );

    switch (spec.pattern) {
      case DeckCoverPattern.grid:
        _paintGrid(canvas, size, paint);
      case DeckCoverPattern.waves:
        _paintWaves(canvas, size, paint);
      case DeckCoverPattern.rays:
        _paintRays(canvas, size, paint);
    }
    canvas.restore();
  }

  void _paintGrid(Canvas canvas, Size size, Paint paint) {
    final double step = spec.spacing;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(spec.tilt);
    // Рисуем с запасом: повёрнутая сетка не оставляет пустых углов.
    final double reach = size.width + size.height;
    for (double x = -reach; x <= reach; x += step) {
      canvas.drawLine(Offset(x, -reach), Offset(x, reach), paint);
    }
    for (double y = -reach; y <= reach; y += step) {
      canvas.drawLine(Offset(-reach, y), Offset(reach, y), paint);
    }
    // Одна «подчёркивающая» линия вторым акцентом — точка узнаваемости.
    canvas.drawLine(
      Offset(-reach, 0),
      Offset(reach, 0),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = ui.Gradient.linear(
          Offset(-reach, 0),
          Offset(reach, 0),
          <Color>[
            secondary.withValues(alpha: 0),
            secondary.withValues(alpha: 0.16 * opacity),
            secondary.withValues(alpha: 0),
          ],
          <double>[0, 0.5, 1],
        ),
    );
    canvas.restore();
  }

  void _paintWaves(Canvas canvas, Size size, Paint paint) {
    final double step = spec.spacing;
    final double amplitude = math.min(size.height * 0.16, 26);
    final int lines = (size.height / math.max(step, 8)).ceil().clamp(3, 12);
    for (int i = 0; i < lines; i++) {
      final double baseY =
          size.height * 0.15 + (i + 1) * (size.height * 0.8 / (lines + 1));
      final Path path = Path()..moveTo(0, baseY);
      final double phase = spec.phase + i * 0.7;
      for (double x = 0; x <= size.width + 12; x += 12) {
        final double y =
            baseY +
            amplitude *
                math.sin((x / (spec.spacing * 2.4)) + phase) *
                (1 - x / (size.width * 1.15));
        path.lineTo(x, y);
      }
      canvas.drawPath(path, paint);
    }
  }

  void _paintRays(Canvas canvas, Size size, Paint paint) {
    final Offset origin = Offset(size.width * 1.02, -size.height * 0.1);
    final double step = spec.spacing * 0.9;
    final Paint ray = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _lineWidth
      ..shader = ui.Gradient.linear(origin, Offset(0, size.height), <Color>[
        accent.withValues(alpha: 0.18 * opacity),
        accent.withValues(alpha: 0),
      ]);
    final double reach = size.height * 1.6 + size.width;
    for (double offset = -reach; offset <= reach; offset += step) {
      final double angle = math.pi * 0.62 + spec.tilt + offset / reach * 0.6;
      canvas.drawLine(
        origin,
        origin + Offset(math.cos(angle), math.sin(angle)) * reach,
        ray,
      );
    }
  }

  @override
  bool shouldRepaint(DeckCoverPainter oldDelegate) =>
      oldDelegate.spec != spec ||
      oldDelegate.accent != accent ||
      oldDelegate.secondary != secondary ||
      oldDelegate.brightness != brightness ||
      oldDelegate.opacity != opacity;
}
