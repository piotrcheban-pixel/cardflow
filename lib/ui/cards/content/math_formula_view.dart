import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Предел локального уменьшения формулы: не меньше 90 % исходного размера.
///
/// Это верхняя граница допустимого сжатия, а не требование уменьшать каждую
/// формулу: пока формула помещается, масштаб остаётся 1.0.
const double kMathFormulaMinScale = 0.9;

/// Ширина мягкого затемнения у края прокручиваемой формулы (P3-07).
///
/// Индикатор не занимает места в раскладке и не перехватывает жесты: это
/// маска отрисовки ([ShaderMask]), а не overlay.
const double kMathFormulaFadeExtent = 24;

/// Доли непрозрачности краёв формулы по текущей позиции прокрутки (P3-07).
///
/// Возвращает `(leading, trailing)`: 1 — край полностью виден, 0 — край
/// «растворён» и подсказывает, что содержимое продолжается за ним. Значения
/// меняются плавно на протяжении [fadeExtent] пикселей, поэтому переход между
/// состояниями не мигает.
///
/// * [maxScrollExtent] ≤ 0 — прокручивать нечего: оба края полностью видимы
///   (индикатора нет);
/// * `pixels == 0` — `(1, 0)`: продолжение справа;
/// * середина — `(0, 0)`: продолжение в обе стороны;
/// * `pixels == maxScrollExtent` — `(0, 1)`: продолжение слева.
({double leading, double trailing}) mathFormulaFadeFractions({
  required double pixels,
  required double maxScrollExtent,
  double fadeExtent = kMathFormulaFadeExtent,
}) {
  if (!maxScrollExtent.isFinite || maxScrollExtent <= 0.5) {
    return (leading: 1, trailing: 1);
  }
  final double extent = math.max(1, fadeExtent);
  final double offset = pixels.clamp(0, maxScrollExtent);
  // Поля с точностью до субпикселя: «у края» — это край, иначе индикатор
  // мигал бы на остатке 1e-15 px.
  final double fromStart = offset <= 0.5 ? 0 : offset;
  final double remaining = maxScrollExtent - offset;
  final double toEnd = remaining <= 0.5 ? 0 : remaining;
  final double leading = 1 - (fromStart / extent).clamp(0, 1);
  final double trailing = 1 - (toEnd / extent).clamp(0, 1);
  return (leading: leading, trailing: trailing);
}

/// Мягкие края формулы: подсказка, что выражение можно прокрутить (P3-07).
///
/// Маска применяется **только** когда формула действительно шире видимой
/// области (иначе компонент не создаётся вовсе), не меняет размеров, не
/// перехватывает указатель и не перекрывает содержимое цветом: растворяется
/// сама формула, поэтому работают и светлая, и тёмная тема, и любые
/// поверхности карточек.
class MathFormulaScrollFade extends StatelessWidget {
  /// Создаёт маску краёв.
  const MathFormulaScrollFade({
    required this.leading,
    required this.trailing,
    required this.child,
    super.key,
  });

  /// Непрозрачность левого края: 1 — виден, 0 — растворён.
  final double leading;

  /// Непрозрачность правого края: 1 — виден, 0 — растворён.
  final double trailing;

  /// Прокручиваемое содержимое.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // B2 (ORCH3): в `BlendMode.dstIn` участвует только альфа источника, а не
    // его RGB. Поэтому цвет здесь — носитель непрозрачности, и он берётся из
    // темы, а не из белого литерала: маска работает и в светлой, и в тёмной
    // теме и не превращается в «белую заливку», если режим смешивания однажды
    // поменяют.
    final Color carrier = Theme.of(context).colorScheme.surface;
    return ShaderMask(
      key: const ValueKey<String>('math-formula-scroll-fade'),
      // Маска умножает альфу содержимого: непрозрачный носитель — без изменений.
      blendMode: BlendMode.dstIn,
      shaderCallback: (Rect bounds) {
        final double width = bounds.width;
        final double extent = width <= 0
            ? 0
            : math.min(kMathFormulaFadeExtent, width / 2);
        final double stop = width <= 0 ? 0 : extent / width;
        return LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            carrier.withValues(alpha: leading.clamp(0, 1)),
            carrier,
            carrier,
            carrier.withValues(alpha: trailing.clamp(0, 1)),
          ],
          stops: <double>[0, stop, 1 - stop, 1],
        ).createShader(bounds);
      },
      child: child,
    );
  }
}

/// Формула в пределах доступной ширины без глобального изменения текста.
///
/// `flutter_math_fork` не переносит и не масштабирует выражение: `RenderLine`
/// получает ограничение ширины, рисует формулу шире контейнера и сообщает
/// overflow (AUD-18-02: `A RenderLine overflowed by 9.9 pixels on the right.`
/// на 320×720 при кегле 150 %). Этот компонент решает только локальную задачу
/// ширины математического блока и не трогает системный `TextScaler`, стиль
/// текста карточки и соседние `TextSpan`.
///
/// Три состояния (решаются по фактической ширине после раскладки):
///
/// * **A — формула помещается.** Размер не меняется, масштаб 1.0, лишних
///   отступов нет; для inline-формулы baseline-поведение прежнее
///   ([WidgetSpan] с `PlaceholderAlignment.middle`).
/// * **B — небольшое превышение.** Формула уменьшается ровно до доступной
///   ширины, но не меньше [minScale] (по умолчанию 0.9). Это позволяет
///   сохранить целой формулу, которая шире колонки на 5–10 %.
/// * **C — значительное превышение.** Формула не уменьшается дальше, а
///   получает локальную горизонтальную прокрутку: размер символов остаётся
///   читаемым, начало и конец выражения достижимы. Прокрутка не создаёт
///   горизонтального overflow карточки и не перекрывает жесты родителя.
///
/// Математическая строка не меняется: компонент не режет выражение по
/// символам, не переставляет элементы, не теряет индексы/дроби/скобки — он
/// только вписывает или прокручивает целый блок ([Math.texBreak] не
/// используется: он рвёт выражение на самостоятельные `Math` с общей
/// baseline-проблемой).
///
/// Внутри `Text.rich` (`WidgetSpan`) Flutter сам масштабирует inline-виджет на
/// системный кегль (`_RenderScaledInlineWidget`): компонент получает
/// «неразмасштабированную» ширину и возвращает размер, который Flutter
/// увеличивает. Поэтому одна и та же логика работает и для inline-, и для
/// display-формул.
class MathFormulaView extends StatelessWidget {
  /// Оборачивает [child] (обычно `Math.tex(...)`) адаптацией по ширине.
  const MathFormulaView({
    required this.child,
    this.minScale = kMathFormulaMinScale,
    super.key,
  }) : assert(minScale > 0 && minScale <= 1, 'minScale вне (0, 1]');

  /// Формула (`Math` из `flutter_math_fork`) или её fallback-виджет.
  final Widget child;

  /// Минимальный масштаб состояния B: ниже — включается прокрутка.
  final double minScale;

  @override
  Widget build(BuildContext context) {
    return _MathFormulaFitBox(
      minScale: minScale,
      child: ScrollConfiguration(
        behavior: const _MathFormulaScrollBehavior(),
        child: _MathFormulaScroller(
          child: _MathFormulaWheelRelay(child: child),
        ),
      ),
    );
  }
}

/// Горизонтальная прокрутка формулы с индикатором продолжения (P3-07).
///
/// Состояния A и B (формула помещается или уменьшена) остаются прежними:
/// маска не создаётся, пока `maxScrollExtent == 0`. Состояние C получает
/// мягкие края по фактической позиции прокрутки. Индикатор — маска отрисовки:
/// размеры формулы и карточки не меняются, жесты не перехватываются.
class _MathFormulaScroller extends StatefulWidget {
  const _MathFormulaScroller({required this.child});

  final Widget child;

  @override
  State<_MathFormulaScroller> createState() => _MathFormulaScrollerState();
}

class _MathFormulaScrollerState extends State<_MathFormulaScroller> {
  final ScrollController _controller = ScrollController();
  double _pixels = 0;
  double _maxExtent = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_sync);
  }

  @override
  void dispose() {
    _controller.removeListener(_sync);
    _controller.dispose();
    super.dispose();
  }

  void _sync() {
    if (!mounted || !_controller.hasClients) return;
    final ScrollPosition position = _controller.position;
    if (!position.hasContentDimensions) return;
    final double pixels = position.pixels;
    final double max = position.maxScrollExtent;
    if (pixels == _pixels && max == _maxExtent) return;
    setState(() {
      _pixels = pixels;
      _maxExtent = max;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Метрики меняются после раскладки: первый кадр узнаёт о прокручиваемости
    // из post-frame-синхронизации, дальше — из слушателя контроллера.
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    final ({double leading, double trailing}) fades = mathFormulaFadeFractions(
      pixels: _pixels,
      maxScrollExtent: _maxExtent,
    );
    final Widget scrollView = SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      physics: const ClampingScrollPhysics(),
      clipBehavior: Clip.hardEdge,
      child: widget.child,
    );
    if (fades.leading >= 1 && fades.trailing >= 1) return scrollView;
    return MathFormulaScrollFade(
      leading: fades.leading,
      trailing: fades.trailing,
      child: scrollView,
    );
  }
}

/// Жесты прокрутки формулы: touch/stylus и мышь.
///
/// `ScrollBehavior.dragDevices` по умолчанию исключает мышь, из-за чего на
/// десктопе локальную формулу нельзя было бы протянуть курсором. Глоу-эффект
/// отключён: прокрутка живёт внутри карточки и не должна выходить за её край.
class _MathFormulaScrollBehavior extends ScrollBehavior {
  const _MathFormulaScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.unknown,
  };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

/// Колесо мыши с Shift прокручивает формулу по горизонтали.
///
/// Нативный `Scrollable` для горизонтальной оси принимает только
/// `PointerScrollEvent.dx` (тачпад), поэтому обычное колесо мыши формулу не
/// двигало бы. Обрабатываем только `Shift`+колесо: вертикальный скролл
/// страницы над формулой остаётся прежним. Событие берётся через
/// `pointerSignalResolver` и только если прокрутка действительно возможна —
/// иначе жест уходит родителю.
class _MathFormulaWheelRelay extends StatelessWidget {
  const _MathFormulaWheelRelay({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ScrollableState? scrollable = Scrollable.maybeOf(context);
    return Listener(
      onPointerSignal: (PointerSignalEvent event) {
        if (event is! PointerScrollEvent || event.scrollDelta.dx != 0) return;
        if (!HardwareKeyboard.instance.isShiftPressed) return;
        final ScrollPosition? position = scrollable?.position;
        if (position == null || !position.hasContentDimensions) return;
        final double target = (position.pixels + event.scrollDelta.dy).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
        if (target == position.pixels) return;
        GestureBinding.instance.pointerSignalResolver.register(event, (
          PointerSignalEvent _,
        ) {
          position.jumpTo(target);
        });
      },
      child: child,
    );
  }
}

/// Раскладывает формулу по трём состояниям и при необходимости масштабирует.
class _MathFormulaFitBox extends SingleChildRenderObjectWidget {
  const _MathFormulaFitBox({
    required this.minScale,
    required Widget super.child,
  });

  final double minScale;

  @override
  _RenderMathFormulaFit createRenderObject(BuildContext context) =>
      _RenderMathFormulaFit(minScale);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMathFormulaFit renderObject,
  ) {
    renderObject.minScale = minScale;
  }
}

/// Render-объект адаптации: измеряет формулу, вписывает или отдаёт прокрутке.
///
/// Измерение идёт в один проход раскладки: ребёнок (горизонтальный
/// `SingleChildScrollView` с `Math` внутри) получает неограниченную ширину и
/// сообщает естественный размер — `RenderLine` при этом не считает overflow.
/// Никакого post-frame замера и пересборки из `LayoutBuilder` нет, поэтому
/// первый кадр карточки уже итоговый.
class _RenderMathFormulaFit extends RenderProxyBox {
  _RenderMathFormulaFit(this._minScale);

  double get minScale => _minScale;
  double _minScale;

  set minScale(double value) {
    if (value == _minScale) return;
    _minScale = value;
    markNeedsLayout();
  }

  /// Масштаб отрисовки: 1.0 — без изменений (состояния A и C).
  double _scale = 1;

  /// Естественная ширина формулы (в координатах ребёнка) после измерения.
  double _naturalWidth = 0;

  /// Ребёнку отдана прокрутка (состояние C).
  bool _scrollable = false;

  static BoxConstraints _measureConstraints(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: 0,
        maxWidth: double.infinity,
        minHeight: constraints.minHeight,
        maxHeight: constraints.maxHeight,
      );

  @override
  void performLayout() {
    final RenderBox? child = this.child;
    final BoxConstraints constraints = this.constraints;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    if (!constraints.hasBoundedWidth) {
      // Нечего вписывать: прежнее поведение прокси.
      child.layout(constraints, parentUsesSize: true);
      size = constraints.constrain(child.size);
      _naturalWidth = child.size.width;
      _scale = 1;
      _scrollable = false;
      return;
    }
    final double available = constraints.maxWidth;
    child.layout(_measureConstraints(constraints), parentUsesSize: true);
    final double naturalWidth = child.size.width;
    final double naturalHeight = child.size.height;
    _naturalWidth = naturalWidth;

    if (naturalWidth <= available) {
      // A: формула помещается — исходный размер и baseline.
      _scale = 1;
      _scrollable = false;
      size = constraints.constrain(Size(naturalWidth, naturalHeight));
      return;
    }
    final double fitScale = available / naturalWidth;
    if (fitScale >= _minScale) {
      // B: небольшое превышение — локальное уменьшение не больше 10 %.
      _scale = fitScale;
      _scrollable = false;
      size = constraints.constrain(Size(available, naturalHeight * fitScale));
      return;
    }
    // C: значительно шире — не уменьшаем дальше, отдаём локальной прокрутке.
    child.layout(
      BoxConstraints(
        minWidth: available,
        maxWidth: available,
        minHeight: constraints.minHeight,
        maxHeight: constraints.maxHeight,
      ),
      parentUsesSize: true,
    );
    _scale = 1;
    _scrollable = true;
    size = constraints.constrain(Size(available, child.size.height));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final RenderBox? child = this.child;
    if (child == null) return constraints.smallest;
    if (!constraints.hasBoundedWidth) {
      return constraints.constrain(child.getDryLayout(constraints));
    }
    final double available = constraints.maxWidth;
    final Size natural = child.getDryLayout(_measureConstraints(constraints));
    if (natural.width <= available) {
      return constraints.constrain(natural);
    }
    final double fitScale = available / natural.width;
    if (fitScale >= _minScale) {
      return constraints.constrain(Size(available, natural.height * fitScale));
    }
    return constraints.constrain(Size(available, natural.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final RenderBox? child = this.child;
    if (child == null) return;
    if (_scale == 1) {
      context.paintChild(child, offset);
      return;
    }
    context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.diagonal3Values(_scale, _scale, 1),
      (PaintingContext context, Offset offset) =>
          context.paintChild(child, offset),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.scaleByDouble(_scale, _scale, _scale, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final RenderBox? child = this.child;
    if (child == null) return false;
    if (_scale == 1) return super.hitTestChildren(result, position: position);
    return result.addWithPaintTransform(
      transform: Matrix4.diagonal3Values(_scale, _scale, 1),
      position: position,
      hitTest: (BoxHitTestResult result, Offset position) =>
          super.hitTestChildren(result, position: position),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('minScale', _minScale))
      ..add(DoubleProperty('naturalWidth', _naturalWidth))
      ..add(DoubleProperty('scale', _scale))
      ..add(FlagProperty('scrollable', value: _scrollable, ifTrue: 'scroll'));
  }
}
