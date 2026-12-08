import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_buttons.dart';
import 'package:tezo/ui/review/completion/completion_rating_strip.dart';
import 'package:tezo/ui/review/completion/completion_seal.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_layout.dart';
import 'package:tezo/ui/review/completion/session_completion_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Экран завершения review-сессии C · Motivational Finish (REDESIGN-13).
///
/// Один компонент для Classic Complete/Time Up, Practice Complete, Feed End
/// и Feed Time Up. Наборы данных сценариев не смешиваются: конкретный тип
/// [SessionCompletionData] определяет, какие метрики допустимы.
class SessionCompletionView extends StatelessWidget {
  /// Создаёт экран завершения.
  const SessionCompletionView({
    required this.data,
    required this.onPrimary,
    this.onUndo,
    this.undoEnabled = true,
    this.notice,
    this.allowSheetScroll = true,
    super.key,
  });

  /// Данные сценария.
  final SessionCompletionData data;

  /// Возврат по существующему `context.pop()`.
  final VoidCallback onPrimary;

  /// Отменить последнюю оценку (SM-013); `null` — отменять нечего.
  ///
  /// Действие показывается только сценариям, где сессия завершилась **после
  /// последней оценки** (Classic complete, Practice complete). Для Time Up,
  /// досрочного завершения и ленты его нет: там итог не является следствием
  /// одной отменяемой оценки.
  final VoidCallback? onUndo;

  /// Действие отмены доступно; `false` — идёт транзакция БД.
  final bool undoEnabled;

  /// Сообщение сессии (например, ошибка отмены) в теле листа.
  final Widget? notice;

  /// Разрешить внутреннюю прокрутку листа завершения.
  ///
  /// `true` (по умолчанию) — в compact-ветке с метриками тело листа
  /// прокручивается, а CTA закреплён над SafeArea (AUD-18-03).
  ///
  /// `false` — Feed End: экран живёт внутри вертикального `PageView` и должен
  /// сохранять свайп назад к последней карточке, поэтому вложенной прокрутки
  /// нет, а лист остаётся натуральной высоты.
  final bool allowSheetScroll;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Size size = MediaQuery.sizeOf(context);
    final double textScale = MediaQuery.textScalerOf(context).scale(1);
    final bool twoColumns = textScale >= 1.25 || size.width < 380;
    final bool compact = textScale > 1.15 || size.height < 720;
    final String title = switch (data.kind) {
      SessionCompletionKind.classic => l10n.sessionCompletionTitle,
      SessionCompletionKind.timedOut => l10n.reviewTimeUpTitle,
      SessionCompletionKind.practice => l10n.practiceCompletedTitle,
      SessionCompletionKind.feedEnd => l10n.sessionCompletionFeedTitle,
      SessionCompletionKind.feedTimeUp => l10n.reviewTimeUpTitle,
    };
    final _CompletionCopy copy = _copyFor(l10n, data, compact);
    final Widget hero = _Hero(
      title: title,
      result: copy.result,
      subtitle: copy.subtitle,
      compact: compact,
    );
    final SessionRatingCounts? ratingCounts = copy.ratingCounts;
    // SM-013: одно вторичное действие — отмена последней оценки. Кнопка живёт
    // в том же закреплённом блоке CTA, поэтому оба действия доступны без
    // прокрутки тела листа.
    final Widget? undoAction = onUndo == null
        ? null
        : OutlinedButton(
            key: const ValueKey<String>('completion-undo'),
            onPressed: undoEnabled ? onUndo : null,
            child: Text(l10n.sessionCompletionUndo),
          );
    final List<Widget>? actions = undoAction == null
        ? null
        : <Widget>[
            FilledButton(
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
              child: Text(_ctaLabel(l10n, data.origin)),
            ),
            undoAction,
          ];
    // Дополнительное действие увеличивает минимальную высоту нижней области:
    // иначе на низком окне закреплённые кнопки переполнят лист.
    final double minSheetHeight =
        kCompletionSheetMinHeight +
        (undoAction == null ? 0 : kCompletionSheetExtraActionHeight);
    Widget sheet({bool fill = false, bool pinnedCta = false}) =>
        SessionCompletionSheet(
          metrics: copy.metrics,
          ratingStrip: ratingCounts == null
              ? null
              : CompletionRatingStrip(
                  counts: ratingCounts,
                  twoColumns: twoColumns,
                ),
          note: copy.note,
          notice: notice,
          ctaLabel: actions == null ? _ctaLabel(l10n, data.origin) : null,
          onPrimary: actions == null ? onPrimary : null,
          actions: actions,
          compact: compact,
          fill: fill,
          pinnedCta: pinnedCta,
        );
    return KeyedSubtree(
      key: const ValueKey<String>('session-completion'),
      child: ColoredBox(
        color: SessionCompletionTheme.canvas(context),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double maxHeight = constraints.maxHeight;
            // Feed End (`allowSheetScroll: false`, внутри PageView): прежний
            // лист натуральной высоты без вложенной прокрутки — иначе свайп
            // назад к последней карточке перехватывался бы списком.
            if (!allowSheetScroll) {
              return Column(
                children: <Widget>[
                  Expanded(child: hero),
                  sheet(),
                ],
              );
            }
            // Минимальная высота hero: ниже неё результат сессии перестаёт
            // помещаться целиком (печать, заголовок, число, подпись, пояснение).
            final double heroFloor = completionHeroFloor(
              maxHeight,
              compact: compact,
            );
            // Ниже порога hero и нижняя область листа вместе не помещаются:
            // закрепление потребовало бы сжать hero ниже его содержимого, и
            // остаётся прежняя прокрутка всей страницы (AUD-18-03).
            if (maxHeight < heroFloor + minSheetHeight) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    SizedBox(height: heroFloor, child: hero),
                    sheet(),
                  ],
                ),
              );
            }
            if (copy.metrics.isEmpty && compact) {
              // Practice/Feed Time Up: контент короткий, лист заполняет
              // остаток экрана, CTA — внизу.
              return SizedBox(
                height: maxHeight,
                child: Column(
                  children: <Widget>[
                    SizedBox(height: heroFloor, child: hero),
                    Expanded(child: sheet(fill: true)),
                  ],
                ),
              );
            }
            // RM-03: hero получает остаток экрана, но не меньше своей нижней
            // границы. Лист ограничен этим остатком: длинное содержимое
            // (четвёртая метрика Learning/Relearning, Undo, сообщение об
            // ошибке) прокручивается внутри тела, а не выдавливает hero за
            // экран. Когда содержимое помещается, лист остаётся натуральной
            // высоты и композиция не меняется (AUD-18-03).
            return SizedBox(
              height: maxHeight,
              child: Column(
                children: <Widget>[
                  Expanded(child: hero),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: maxHeight - heroFloor,
                    ),
                    child: sheet(pinnedCta: true),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  static String _ctaLabel(AppLocalizations l10n, SessionOrigin origin) =>
      switch (origin) {
        SessionOrigin.constructor => l10n.sessionCompletionToConstructor,
        SessionOrigin.globalReview => l10n.sessionCompletionToDecks,
        SessionOrigin.deck => l10n.sessionCompletionToDeck,
      };

  static _CompletionCopy _copyFor(
    AppLocalizations l10n,
    SessionCompletionData data,
    bool compact,
  ) {
    switch (data.kind) {
      case SessionCompletionKind.classic:
        final ClassicCompletion value = data as ClassicCompletion;
        return _CompletionCopy(
          result: _NumberResult(
            number: value.ratedCount,
            unit: l10n.sessionCompletionRatedUnit(value.ratedCount),
            semanticsLabel: l10n.sessionCompletionResult(value.ratedCount),
            compact: compact,
          ),
          metrics: <CompletionMetric>[
            if (value.confidencePercent != null)
              CompletionMetric(
                label: l10n.sessionCompletionConfident,
                value: l10n.sessionCompletionPercent(value.confidencePercent!),
                hint: l10n.sessionCompletionConfidentHint,
              ),
            if (value.repeatCount > 0)
              CompletionMetric(
                label: l10n.sessionCompletionRepeats,
                value: '${value.repeatCount}',
              ),
            CompletionMetric(
              label: l10n.sessionCompletionDifficult,
              value: '${value.ratingCounts.difficult}',
              hint: l10n.sessionCompletionDifficultHint,
            ),
            CompletionMetric(
              label: l10n.sessionCompletionTime,
              value: formatSessionDuration(value.elapsed),
            ),
          ],
          ratingCounts: value.ratingCounts,
          note: value.ratingCounts.difficult > 0
              ? l10n.sessionCompletionDifficultyNote
              : null,
        );
      case SessionCompletionKind.timedOut:
        final ClassicTimeUpCompletion value = data as ClassicTimeUpCompletion;
        final int? progress = value.planProgressPercent;
        return _CompletionCopy(
          result: _NumberResult(
            number: value.ratedCount,
            unit: l10n.sessionCompletionRatedUnit(value.ratedCount),
            semanticsLabel: l10n.sessionCompletionResult(value.ratedCount),
            compact: compact,
          ),
          subtitle: l10n.sessionCompletionRemaining(
            value.remainingCount,
            value.totalCount,
          ),
          metrics: <CompletionMetric>[
            if (progress != null)
              CompletionMetric(
                label: l10n.sessionCompletionProgress,
                value: l10n.sessionCompletionPercent(progress),
              ),
            if (value.confidencePercent != null)
              CompletionMetric(
                label: l10n.sessionCompletionConfident,
                value: l10n.sessionCompletionPercent(value.confidencePercent!),
                hint: l10n.sessionCompletionConfidentHint,
              ),
            if (value.repeatCount > 0)
              CompletionMetric(
                label: l10n.sessionCompletionRepeats,
                value: '${value.repeatCount}',
              ),
            CompletionMetric(
              label: l10n.sessionCompletionTime,
              value: formatSessionDuration(value.elapsed),
            ),
          ],
          ratingCounts: value.ratingCounts,
        );
      case SessionCompletionKind.practice:
        final PracticeCompletion value = data as PracticeCompletion;
        return _CompletionCopy(
          result: _NumberResult(
            number: value.ratedCount,
            unit: l10n.sessionCompletionPracticeUnit(value.ratedCount),
            semanticsLabel: l10n.sessionCompletionPracticeResult(
              value.ratedCount,
            ),
            compact: compact,
          ),
          note: l10n.sessionCompletionPracticeNote,
        );
      case SessionCompletionKind.feedEnd:
        final FeedEndCompletion value = data as FeedEndCompletion;
        return _CompletionCopy(
          result: _NumberResult(
            number: value.totalCount,
            unit: l10n.sessionCompletionFeedUnit(value.totalCount),
            semanticsLabel: l10n.sessionCompletionFeedResult(value.totalCount),
            compact: compact,
          ),
          note: l10n.sessionCompletionFeedNote,
        );
      case SessionCompletionKind.feedTimeUp:
        final FeedTimeUpCompletion value = data as FeedTimeUpCompletion;
        return _CompletionCopy(
          result: _TextResult(
            text: l10n.sessionCompletionFeedPosition(
              value.currentPosition,
              value.totalCount,
            ),
            compact: compact,
          ),
          note: l10n.sessionCompletionFeedNote,
        );
    }
  }
}

/// Текстовые данные конкретного сценария.
class _CompletionCopy {
  const _CompletionCopy({
    required this.result,
    this.subtitle,
    this.metrics = const <CompletionMetric>[],
    this.ratingCounts,
    this.note,
  });

  final Widget result;
  final String? subtitle;
  final List<CompletionMetric> metrics;
  final SessionRatingCounts? ratingCounts;
  final String? note;
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.title,
    required this.result,
    this.subtitle,
    required this.compact,
  });

  final String title;
  final Widget result;
  final String? subtitle;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // RM-03: hero переходит на compact-типографику не только по экрану
        // (130–150 %, низкое окно), но и когда лист с метриками забирает часть
        // высоты: полному варианту нужно до 434 px, compact-варианту — не
        // больше 320 px при 115 %. Иначе содержимое hero переполнялось.
        final double available = constraints.maxHeight;
        final bool dense =
            compact ||
            !available.isFinite ||
            available < kCompletionHeroFullHeight;
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: SessionCompletionTheme.mintSurface(context),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(34),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            dense ? AppSpacing.xs : AppSpacing.md,
            AppSpacing.lg,
            dense ? AppSpacing.md : AppSpacing.xxl,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              CompletionSeal(compact: dense),
              SizedBox(height: dense ? AppSpacing.xxs : AppSpacing.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: dense
                    ? SessionCompletionTheme.heroTitle(context)
                          .copyWith(fontSize: 22, height: 28 / 22)
                    : SessionCompletionTheme.heroTitle(context),
              ),
              SizedBox(height: dense ? AppSpacing.xxs : AppSpacing.sm),
              result,
              if (subtitle != null) ...<Widget>[
                SizedBox(height: AppSpacing.xs),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: SessionCompletionTheme.heroSubline(context),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _NumberResult extends StatelessWidget {
  const _NumberResult({
    required this.number,
    required this.unit,
    required this.semanticsLabel,
    required this.compact,
  });

  final int number;
  final String unit;
  final String semanticsLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              number.toString(),
              key: const ValueKey<String>('completion-result'),
              textAlign: TextAlign.center,
              style: compact
                  ? SessionCompletionTheme.heroNumber(context)
                        .copyWith(fontSize: 52, letterSpacing: -1.4)
                  : SessionCompletionTheme.heroNumber(context),
            ),
            const SizedBox(height: 2),
            Text(
              unit,
              textAlign: TextAlign.center,
              style: SessionCompletionTheme.heroLabel(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextResult extends StatelessWidget {
  const _TextResult({required this.text, required this.compact});

  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      key: const ValueKey<String>('completion-result'),
      textAlign: TextAlign.center,
      style: SessionCompletionTheme.heroResultText(context)
          .copyWith(fontSize: compact ? 21 : 24, height: 1.3),
    );
  }
}
