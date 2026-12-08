import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/components/app_buttons.dart';
import 'package:tezo/ui/review/completion/session_completion_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Адаптивная компоновка экрана завершения сессии (REDESIGN-23).
///
/// Здесь живёт всё, что отвечает за размещение частей листа завершения:
///
/// * закреплённый CTA и прокручиваемое тело листа (AUD-18-03);
/// * измеряемые 1–3 колонки метрик (AUD-18-05);
/// * высота hero compact-ветки и порог, ниже которого закрепление заменяется
///   прокруткой всей страницы.
///
/// Компонент не является универсальным layout-фреймворком: это внутренняя
/// часть `SessionCompletionView`, у которой один CTA и один набор метрик на
/// все сценарии завершения.

/// Данные одной метрики завершения: подпись, значение и необязательное
/// пояснение.
@immutable
class CompletionMetric {
  /// Создаёт метрику.
  const CompletionMetric({required this.label, required this.value, this.hint});

  /// Короткая подпись («Уверенно»).
  final String label;

  /// Значение («58 %»).
  final String value;

  /// Пояснение под значением («Знаю и легко»).
  final String? hint;
}

/// Зазор между колонками метрик.
const double _metricGap = AppSpacing.sm;

/// Страховочный запас ячейки метрики: подпись не должна упираться в край.
const double _metricCellSafety = 4;

/// Минимальная высота листа под CTA в compact-ветке (кнопка + отступы).
///
/// Если hero и этот минимум не помещаются в окно, закреплённая компоновка
/// невозможна: экран возвращается к прокрутке всей страницы (см.
/// `SessionCompletionView`).
const double kCompletionSheetMinHeight = 96;

/// Высота дополнительного действия листа (вторичная кнопка + зазор).
///
/// SM-013: у завершения Classic/Practice может быть второе действие —
/// «Отменить последнюю оценку». Порог закреплённой компоновки учитывает его,
/// иначе CTA и отмена не помещаются в отведённую нижнюю область.
const double kCompletionSheetExtraActionHeight =
    AppSizes.buttonHeight + AppSpacing.xs;

/// Высота hero в compact-ветке завершения.
///
/// Формула прежняя: `380…410` px или 48 % высоты экрана. Hero остаётся
/// фиксированным, чтобы мятная сцена сохраняла пропорции на всех телефонах;
/// содержимое hero (печать, заголовок, число) в этот размер укладывается.
double completionHeroHeight(double maxHeight) {
  if (!maxHeight.isFinite) return 410;
  return math.max(380, math.min(410, maxHeight * 0.48));
}

/// Высота, ниже которой hero завершения переходит на compact-типографику.
///
/// Полному варианту hero (печать 104 px, заголовок 28 px, число 64 px, подпись,
/// подзаголовок «Осталось N из M карточек») нужно до 434 px — измерено на
/// реальных Inter/Manrope при 115 % для самого длинного заголовка «Время
/// сессии истекло». Поэтому уже при 445 px hero берёт compact-метрики
/// (печать 64 px, заголовок 22 px, число 52 px): им хватает 320 px при 115 %
/// и 371 px при 150 %.
///
/// RM-03: раньше compact-типографика включалась только по экрану
/// (`textScale > 1.15 || height < 720`), а в полной ветке hero получал
/// «остаток» окна и переполнялся, когда лист с метриками и Undo был выше
/// обычного (`RenderFlex overflow` до 196 px).
const double kCompletionHeroFullHeight = 445;

/// Нижняя граница высоты hero в полной (не compact) ветке завершения.
///
/// RM-03: пока hero получал «остаток» окна после листа натуральной высоты без
/// нижней границы, длинный лист (четвёртая метрика Learning/Relearning, Undo,
/// сообщение об ошибке) выдавливал hero ниже его содержимого — `RenderFlex
/// overflow` до 196 px при 320×720 @115 %.
///
/// Граница — потребность compact-содержимого hero (≤ 320 px при 115 %) плюс
/// запас 20 px. Она ниже compact-формулы [completionHeroHeight] (380), поэтому
/// на 320–360 px композиция не меняется, пока лист с содержимым помещается;
/// ограничение включается, только когда лист действительно не влезает.
const double kCompletionHeroMinFloor = 340;

/// Минимальная высота hero для текущей ветки: compact-формула или полная
/// граница [kCompletionHeroMinFloor].
double completionHeroFloor(double maxHeight, {required bool compact}) =>
    compact ? completionHeroHeight(maxHeight) : kCompletionHeroMinFloor;

/// Число колонок метрик завершения по фактическим ширинам подписей.
///
/// Колонок столько (1…[minCellWidths].length), сколько помещается так, чтобы
/// самая широкая подпись целиком влезала в ячейку: `cell >= width + safety`.
/// Перенос по словам допустим, перенос внутри слова — нет.
///
/// [availableWidth] — ширина листа за вычетом внутренних отступов;
/// [minCellWidths] — по самой широкой подписи (см. [completionMetricMinWidths]).
int completionMetricColumns({
  required double availableWidth,
  required List<double> minCellWidths,
  double gap = _metricGap,
  double cellSafety = _metricCellSafety,
}) {
  final int maxColumns = minCellWidths.length;
  if (maxColumns <= 1) return 1;
  if (!availableWidth.isFinite || availableWidth <= 0) return maxColumns;
  final double widest = minCellWidths.reduce(math.max);
  int columns = 1;
  for (int candidate = 2; candidate <= maxColumns; candidate++) {
    final double cell = (availableWidth - gap * (candidate - 1)) / candidate;
    if (cell >= widest + cellSafety) columns = candidate;
  }
  return columns;
}

/// Минимальная ширина ячейки для подписи: самое длинное слово в её стиле.
///
/// Измеряется тот же [TextStyle] и тот же [textScaler], что применяются при
/// рендере, поэтому решение о колонках учитывает масштаб текста и шрифт.
double completionLabelMinWidth(
  String label,
  TextStyle style,
  TextScaler textScaler,
) {
  double widest = 0;
  for (final String word in label.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    final TextPainter painter = TextPainter(
      text: TextSpan(text: word, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    widest = math.max(widest, painter.width);
    painter.dispose();
  }
  return widest;
}

/// Минимальные ширины ячеек для набора подписей.
List<double> completionMetricMinWidths({
  required Iterable<String> labels,
  required TextStyle style,
  required TextScaler textScaler,
}) => <double>[
  for (final String label in labels)
    completionLabelMinWidth(label, style, textScaler),
];

/// Число колонок легенды оценок по фактическим ширинам подписей (P3-01).
///
/// Отличие от [completionMetricColumns]: колонок не больше [maxColumns]
/// (компоновка экрана задаёт «до 2» на узком/крупном кегле и «до 4» на
/// широком), а решение принимается по самому широкому слову выбранного набора:
/// подпись «Затрудняюсь» состоит из одного слова и не переносится, поэтому при
/// нехватке ширины нужна ячейка шире, а не перенос — вплоть до одной колонки.
///
/// Возвращает 1, если даже в одной колонке слово шире листа: тогда подпись
/// остаётся целиком и переносится только в том случае, когда слово одно.
int completionLegendColumns({
  required double availableWidth,
  required List<double> minCellWidths,
  int maxColumns = 4,
  double gap = AppSpacing.xs,
  double cellSafety = _metricCellSafety,
}) {
  if (minCellWidths.isEmpty) return 1;
  final int limit = math.max(1, maxColumns);
  if (!availableWidth.isFinite || availableWidth <= 0) return limit;
  final double widest = minCellWidths.reduce(math.max);
  int columns = 1;
  for (int candidate = 2; candidate <= limit; candidate++) {
    final double cell = (availableWidth - gap * (candidate - 1)) / candidate;
    if (cell >= widest + cellSafety) columns = candidate;
  }
  return columns;
}

/// Адаптивная сетка метрик завершения (AUD-18-05).
///
/// На 320×720 при 150 % «Уверенно»/«Сложные» получают две колонки вместо
/// трёх; на 360 и шире, а также на 100–130 % — три. Значения, пояснения и
/// порядок метрик не меняются.
class CompletionMetricsGrid extends StatelessWidget {
  /// Создаёт сетку метрик.
  const CompletionMetricsGrid({required this.metrics, super.key});

  /// Метрики сценария в порядке отображения.
  final List<CompletionMetric> metrics;

  @override
  Widget build(BuildContext context) {
    final TextStyle labelStyle = SessionCompletionTheme.metricLabel(context);
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final List<double> minCellWidths = completionMetricMinWidths(
      labels: metrics.map((CompletionMetric metric) => metric.label),
      style: labelStyle,
      textScaler: textScaler,
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double availableWidth = constraints.maxWidth;
        final int columns = completionMetricColumns(
          availableWidth: availableWidth,
          minCellWidths: minCellWidths,
        );
        final double cellWidth = availableWidth.isFinite
            ? math.max(
                0,
                (availableWidth - _metricGap * (columns - 1)) / columns,
              )
            : double.infinity;
        return Wrap(
          key: const ValueKey<String>('completion-metrics-grid'),
          spacing: _metricGap,
          runSpacing: AppSpacing.md,
          children: <Widget>[
            for (int index = 0; index < metrics.length; index++)
              SizedBox(
                key: ValueKey<String>('completion-metric-$index'),
                width: cellWidth.isFinite ? cellWidth : null,
                child: _CompletionMetricCell(metric: metrics[index]),
              ),
          ],
        );
      },
    );
  }
}

class _CompletionMetricCell extends StatelessWidget {
  const _CompletionMetricCell({required this.metric});

  final CompletionMetric metric;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(metric.label, style: SessionCompletionTheme.metricLabel(context)),
        const SizedBox(height: 2),
        Text(metric.value, style: SessionCompletionTheme.metricValue(context)),
        if (metric.hint != null) ...<Widget>[
          const SizedBox(height: 1),
          Text(metric.hint!, style: SessionCompletionTheme.metricHint(context)),
        ],
      ],
    );
  }
}

/// Белый лист завершения: метрики, разбивка оценок, пояснение и CTA.
///
/// Один и тот же лист обслуживает все ветки completion, поэтому CTA и метрики
/// не дублируются:
///
/// * [pinnedCta] — compact-ветка с метриками (Classic complete/time up):
///   тело прокручивается, CTA закреплён над SafeArea (AUD-18-03);
/// * [fill] — Practice/Feed Time Up без метрик: CTA прижат к низу листа;
/// * обычный режим — прежний лист с натуральной высотой (desktop, Feed End
///   с `allowSheetScroll: false`).
class SessionCompletionSheet extends StatelessWidget {
  /// Создаёт лист завершения.
  const SessionCompletionSheet({
    required this.metrics,
    required this.compact,
    this.ctaLabel,
    this.onPrimary,
    this.actions,
    this.extraBody,
    this.notice,
    this.ratingStrip,
    this.note,
    this.fill = false,
    this.pinnedCta = false,
    super.key,
  }) : assert(
         actions != null || (ctaLabel != null && onPrimary != null),
         'нужен либо один CTA (ctaLabel + onPrimary), либо список actions',
       );

  /// Метрики сценария; пусто — блока метрик нет (Practice, Feed End).
  final List<CompletionMetric> metrics;

  /// Сообщение сессии в начале тела листа; `null` — сообщения нет.
  ///
  /// Нужно, когда действие листа (Undo, SM-013) завершилось ошибкой БД:
  /// сообщение должно быть видно на экране завершения, а не теряться.
  final Widget? notice;

  /// Полоса разбивки оценок; `null` — сценарий без оценок.
  final Widget? ratingStrip;

  /// Пояснение под метриками; `null` — пояснения нет.
  final String? note;

  /// Подпись CTA.
  final String? ctaLabel;

  /// Действие CTA (существующий `context.pop()`).
  final VoidCallback? onPrimary;

  /// Свой список действий вместо одного CTA (P3-06, итоги Study-режимов).
  ///
  /// Порядок — сверху вниз; кнопки рисуются в закреплённой нижней области и
  /// сами отвечают за свои стили/ключи. Когда список задан, [ctaLabel] и
  /// [onPrimary] не используются.
  final List<Widget>? actions;

  /// Дополнительное содержимое тела листа после пояснения (P3-06).
  ///
  /// Нужно сценариям со своим блоком (список ошибок итогов Study), которые
  /// должны жить в том же белом листе, а не в отдельном экране.
  final Widget? extraBody;

  /// Compact-типографика и отступы.
  final bool compact;

  /// CTA прижат к низу листа без прокрутки тела (Practice, Feed Time Up).
  final bool fill;

  /// CTA закреплён внизу, тело листа прокручивается (AUD-18-03).
  final bool pinnedCta;

  @override
  Widget build(BuildContext context) {
    final double padding = compact ? AppSpacing.md : AppSpacing.lg;
    final double gapBeforeCta = compact ? AppSpacing.md : AppSpacing.lg;
    final Widget body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (notice != null) ...<Widget>[
          notice!,
          SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
        ],
        if (metrics.isNotEmpty) CompletionMetricsGrid(metrics: metrics),
        if (ratingStrip != null) ...<Widget>[
          if (metrics.isNotEmpty)
            SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
          ratingStrip!,
        ],
        if (note != null) ...<Widget>[
          SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
          _CompletionNote(text: note!),
        ],
        if (extraBody != null) ...<Widget>[
          SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
          extraBody!,
        ],
      ],
    );
    final Widget button = actions != null
        ? _ActionsColumn(actions: actions!)
        : FilledButton(
            key: const ValueKey<String>('completion-cta'),
            onPressed: onPrimary,
            style: AppButtons.large(context).copyWith(
              backgroundColor: WidgetStatePropertyAll<Color>(
                SessionCompletionTheme.primary(context),
              ),
              foregroundColor: WidgetStatePropertyAll<Color>(
                SessionCompletionTheme.onPrimary(context),
              ),
            ),
            child: Text(ctaLabel!),
          );
    final Widget content;
    if (pinnedCta) {
      // RM-03: тело прокручивается только тогда, когда не помещается, а CTA
      // закреплён внизу листа.
      //
      // * `mainAxisSize.min` — в не-compact ветке лист остаётся натуральной
      //   высоты (CTA сразу под содержимым), если ограничение родителя больше
      //   содержимого; лишнее место забирает hero выше;
      // * `spaceBetween` — когда родитель даёт листу ровно отведённую высоту
      //   (compact-ветка и ограниченный лист), свободное место уходит между
      //   телом и CTA, поэтому кнопка прижата к низу листа и не уезжает;
      // * `Flexible` вместо `Expanded` — тело не тянется пустотой, но и не
      //   выталкивает кнопку за экран: при нехватке высоты оно прокручивается.
      content = Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Flexible(
            child: SingleChildScrollView(
              key: const ValueKey<String>('completion-sheet-scroll'),
              padding: EdgeInsets.fromLTRB(padding, padding, padding, 0),
              child: body,
            ),
          ),
          // Нижняя область закреплена и учитывает SafeArea: CTA не уезжает
          // под системный индикатор и не скроллится вместе с содержимым.
          SafeArea(
            top: false,
            left: false,
            right: false,
            minimum: EdgeInsets.only(bottom: padding),
            child: Padding(
              padding: EdgeInsets.fromLTRB(padding, gapBeforeCta, padding, 0),
              child: button,
            ),
          ),
        ],
      );
    } else if (fill) {
      // Practice/Feed Time Up: метрик нет, действия внизу листа. Обычная
      // раскладка остаётся без внутренней прокрутки; прокручиваемое тело нужно
      // только при сообщении сессии (SM-013), иначе оно выталкивает кнопки за
      // пределы листа на низком окне.
      content = Padding(
        padding: EdgeInsets.all(padding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (notice == null) ...<Widget>[
              body,
              const Spacer(),
            ] else ...<Widget>[
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey<String>('completion-sheet-scroll'),
                  child: body,
                ),
              ),
              SizedBox(height: gapBeforeCta),
            ],
            button,
          ],
        ),
      );
    } else {
      content = Padding(
        padding: EdgeInsets.all(padding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            body,
            SizedBox(height: gapBeforeCta),
            button,
          ],
        ),
      );
    }
    return DecoratedBox(
      key: const ValueKey<String>('completion-sheet'),
      decoration: BoxDecoration(
        color: SessionCompletionTheme.surface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: SessionCompletionTheme.sheetShadow(context),
      ),
      child: content,
    );
  }
}

/// Список действий листа завершения (P3-06): друг под другом, на всю ширину.
class _ActionsColumn extends StatelessWidget {
  const _ActionsColumn({required this.actions});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var index = 0; index < actions.length; index++) ...<Widget>[
          if (index > 0) const SizedBox(height: AppSpacing.xs),
          actions[index],
        ],
      ],
    );
  }
}

class _CompletionNote extends StatelessWidget {
  const _CompletionNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            Icons.check_rounded,
            size: 17,
            color: SessionCompletionTheme.mintText(context),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: SessionCompletionTheme.note(context)),
        ),
      ],
    );
  }
}
