/// Общие элементы экранов новых режимов: прогресс и итоги (7.15/7.16).
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_text.dart';
import 'package:tezo/ui/components/app_buttons.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/completion/session_completion_layout.dart';
import 'package:tezo/ui/review/completion/session_completion_theme.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/review/study_frame/study_frame_metrics.dart';
import 'package:tezo/ui/study/study_session_controller.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Рабочая область режима проверки (аудит v7, G8/G11).
///
/// Находки аудита: «Ввод ответа» занимал 11 % высоты экрана с 1155 px пустоты
/// снизу, «Верно/Неверно» — 19,9 %. Причина — колонка без центрирования в
/// `SingleChildScrollView`. Теперь контент центрируется по доступной высоте
/// (короткое содержимое — по центру, длинное — прокручивается), а ширина
/// колонки берётся из той же формулы, что и карточка сессии (G3).
class StudyWorkspace extends StatelessWidget {
  /// Создаёт рабочую область.
  const StudyWorkspace({required this.child, super.key});

  /// Содержимое (обычно `Column`).
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double windowWidth = MediaQuery.sizeOf(context).width;
    // Как карточка сессии, но не уже 720 лог. px: формы и варианты ответа.
    final double maxWidth = math.max(720, AppSizes.studyCardWidth(windowWidth));
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double minHeight = math.max(
          0,
          constraints.maxHeight - AppSpacing.xl,
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxWidth,
                minHeight: minHeight,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[child],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Вопрос режима проверки в единой трактовке (аудит v7, G11).
///
/// В «Классике»/«Тренировке»/«Ленте» вопрос — белая карточка, а в «Тесте»,
/// «Вводе ответа» и «Верно/Неверно» он был строкой на фоне: один и тот же
/// контент выглядел как два разных продукта. Теперь вопрос всех режимов —
/// та же поверхность ([AppPanel]), тот же надзаголовок и те же отступы.
class StudyQuestionCard extends StatelessWidget {
  /// Создаёт карточку вопроса.
  const StudyQuestionCard({
    required this.child,
    this.studyFrame = false,
    super.key,
  });

  /// Содержимое вопроса (обычно `CardContentView`).
  final Widget child;

  /// Оформление общего каркаса Study (REDESIGN-17, Wave 3): тёплая поверхность
  /// Classic, радиус 20, метка 13/18 и Manrope-вопрос.
  ///
  /// По умолчанию `false` — «Ввод ответа» и «Верно/Неверно» ещё не переведены
  /// на общий каркас и остаются пиксельно прежними; «Тест» передаёт `true`.
  /// Это аддитивная опция, а не универсализация экранов.
  final bool studyFrame;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double factor = AppAdaptive.factorForContext(context);
    final double pad;
    if (studyFrame) {
      pad = AppSpacing.xl;
    } else {
      pad = (AppSpacing.xl * factor).clamp(AppSpacing.xl, AppSpacing.xxl);
    }
    final TextStyle labelStyle = studyFrame
        ? AppTypography.studyLabel(
            context,
            color: ClassicStudyTheme.muted(context),
          )
        : AppTypography.overline(context);
    return AppPanel(
      padding: EdgeInsets.symmetric(horizontal: pad, vertical: pad),
      radius: studyFrame ? AppRadii.panel : AppRadii.card,
      color: studyFrame ? ClassicStudyTheme.surface(context) : null,
      borderColor: studyFrame ? ClassicStudyTheme.divider(context) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(l10n.reviewQuestionLabel.toUpperCase(), style: labelStyle),
          const SizedBox(height: AppSpacing.sm),
          Center(child: child),
        ],
      ),
    );
  }
}

/// Индикатор фазы, к которой относится следующая отмена (RM-05, F-03).
///
/// Undo в Study — глобальный LIFO через проходы (SM-004/RM-05): последняя
/// запись может принадлежать как основному проходу, так и повторению. В пустом
/// повторе отменяется ответ основного прохода, поэтому кнопка обязана называть
/// свою фазу, а не выглядеть обычной отменой.
///
/// Индикатор живёт отдельной полосой над сценой: он не скроллится вместе с
/// вопросом и не помещается в шапку, где на узких экранах нет места под текст.
class StudyUndoTargetHint extends StatelessWidget {
  /// Создаёт индикатор для [phase] — фазы следующей отменяемой записи.
  const StudyUndoTargetHint({required this.phase, super.key});

  /// Фаза записи, которую отменит следующее действие.
  final StudySessionPhase phase;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String label = phase == StudySessionPhase.retry
        ? l10n.studyUndoIndicatorRetry
        : l10n.studyUndoIndicatorInitial;
    final Color muted = ClassicStudyTheme.muted(context);
    return Container(
      key: const ValueKey<String>('study-undo-target'),
      width: double.infinity,
      color: ClassicStudyTheme.canvas(context),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xxs,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: StudyFrameMetrics.contentWidth(context),
          ),
          child: Semantics(
            container: true,
            liveRegion: true,
            child: Row(
              children: <Widget>[
                Icon(Icons.undo, size: AppSizes.iconSmall, color: muted),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    label,
                    style: AppTypography.caption(context, color: muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Прогресс сессии нового режима: подпись и полоса дизайн-системы.
class StudyProgressBar extends StatelessWidget {
  /// Создаёт прогресс.
  const StudyProgressBar({
    required this.answered,
    required this.total,
    this.currentIndex,
    super.key,
  });

  /// Сколько пройдено.
  final int answered;

  /// Сколько всего.
  final int total;

  /// Явный номер показанного вопроса (1-based).
  ///
  /// Аудит 2.0 (P2-02): после ответа на экране остаётся тот же вопрос с
  /// фидбеком, а прогресс уже уходил на следующий. Экран передаёт номер
  /// отвеченного вопроса, пока он виден.
  final int? currentIndex;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // Находка D20: счётчик «Вопрос 0 из 4» → «Вопрос 1 из 4». На итогах этот
    // виджет уже не рисуется, поэтому последняя карточка показывает total.
    final int current = total == 0
        ? 0
        : (currentIndex ?? (answered + 1)).clamp(1, total);
    // F21: прогресс выровнен по контентной колонке карточки (72 % окна), а не
    // растянут на всё окно.
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(
            AppSizes.studyCardWidth(MediaQuery.sizeOf(context).width),
            MediaQuery.sizeOf(context).width - AppSpacing.xxl,
          ),
        ),
        child: SessionProgressStrip(
          label: l10n.testProgressSemantics(current, total),
          value: total == 0 ? 0 : (current - 1) / total,
        ),
      ),
    );
  }
}

/// Футер действия режима проверки: одна кнопка в контентной колонке.
///
/// F21: «Проверить»/«Дальше» больше не растягиваются на всю ширину окна —
/// действие стоит по центру под колонкой вопроса и по ширине как главное
/// действие карточки сессии.
class StudyFooterAction extends StatelessWidget {
  /// Создаёт футер.
  const StudyFooterAction({required this.child, super.key});

  /// Кнопка действия.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: AppSizes.studyCardWidth(
                MediaQuery.sizeOf(context).width,
              ),
            ),
            child: Align(
              alignment: AlignmentDirectional.center,
              child: SizedBox(
                width: AppSizes.revealButtonMaxWidth,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Итог сессии: точность, ошибки и повтор ошибок.
///
/// P3-06 / AUD-18-09 (REDESIGN-30): презентационно это часть той же системы,
/// что и [SessionCompletionView]: тёплый фон страницы, мятная сцена с
/// заголовком системы завершения, тот же белый лист ([SessionCompletionSheet])
/// с закреплёнными действиями. Уникальное содержимое режима сохранено: точность,
/// счёт «Верно: N из M», число ошибок и список ошибочных карточек.
///
/// Расчёт результата, порядок вопросов, навигация и правила повтора ошибок не
/// меняются — задача только презентационная.
class StudyResultsView extends StatelessWidget {
  /// Создаёт итоговый экран.
  const StudyResultsView({
    required this.accuracy,
    required this.correct,
    required this.total,
    required this.mistakes,
    required this.onRepeatMistakes,
    required this.onDone,
    this.retryResult,
    this.title = '',
    this.showMistakes = true,
    super.key,
  });

  /// Точность, %.
  final int accuracy;

  /// Верных ответов.
  final int correct;

  /// Всего ответов.
  final int total;

  /// Ошибочные карточки (для списка и повтора).
  final List<Card> mistakes;

  /// Итог фазы повторения; `null` — повтор ошибок не выполнялся.
  ///
  /// RM-05: основной проход и повторение показываются раздельно; лицевой блок
  /// итогов остаётся результатом основного прохода (или единственного прохода).
  final StudySessionResult? retryResult;

  /// Повторить только ошибки.
  final VoidCallback? onRepeatMistakes;

  /// Закрыть.
  final VoidCallback onDone;

  /// Заголовок; пустой — стандартный из ARB.
  final String title;

  /// Показывать список ошибок.
  final bool showMistakes;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Size size = MediaQuery.sizeOf(context);
    final double textScale = MediaQuery.textScalerOf(context).scale(1);
    final bool compact = textScale > 1.15 || size.height < 720;
    final StudySessionResult? retry = retryResult;
    final Widget hero = _StudyResultsHero(
      title: title.isEmpty ? l10n.testResultsTitle : title,
      accuracy: l10n.testAccuracy(accuracy),
      score: l10n.studyResultsScore(correct, total),
      // RM-05: при наличии повтора лицевой блок — результат основного прохода;
      // ошибки активной (уже повторной) фазы к нему не приписываются.
      errors: retry == null && errorsCount > 0
          ? l10n.testErrorsCount(mistakes.length)
          : null,
      compact: compact,
    );
    final List<Widget> actions = <Widget>[
      if (onRepeatMistakes != null) ...<Widget>[
        FilledButton(
          key: const ValueKey<String>('study-repeat-mistakes'),
          onPressed: onRepeatMistakes,
          style: _primaryAction(context),
          child: Text(l10n.testRepeatMistakes),
        ),
        OutlinedButton(
          key: const ValueKey<String>('study-results-done'),
          onPressed: onDone,
          child: Text(l10n.reviewDone),
        ),
      ] else
        FilledButton(
          key: const ValueKey<String>('study-results-done'),
          onPressed: onDone,
          style: _primaryAction(context),
          child: Text(l10n.reviewDone),
        ),
    ];
    final Widget? mistakesBlock = showMistakes && mistakes.isNotEmpty
        ? _StudyMistakesBlock(
            l10n: l10n,
            mistakes: mistakes,
            // Список показывает ошибки активного прохода: в Retry это уже его
            // собственные ошибки, поэтому заголовок называет проход явно.
            title: retry == null
                ? l10n.studyWrongListTitle
                : l10n.studyWrongListTitleRetry,
          )
        : null;
    final Widget body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _StudyPhasesBlock(
          initialAccuracy: accuracy,
          initialCorrect: correct,
          initialAnswered: total,
          retry: retry,
        ),
        if (mistakesBlock != null) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          mistakesBlock,
        ],
      ],
    );
    return ColoredBox(
      key: const ValueKey<String>('study-results'),
      color: SessionCompletionTheme.canvas(context),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          Widget sheet({required bool pinned}) => SessionCompletionSheet(
            metrics: const <CompletionMetric>[],
            compact: compact,
            actions: actions,
            extraBody: body,
            pinnedCta: pinned,
          );
          // Высокое окно: мятная сцена сверху, лист занимает остаток, тело
          // прокручивается, действия закреплены (CF-18 не регрессирует).
          // Низкое (альбом/клавиатура): прежняя прокрутка всей страницы.
          if (constraints.maxHeight >= _pinnedMinHeight) {
            return Column(
              children: <Widget>[
                hero,
                Expanded(child: sheet(pinned: true)),
              ],
            );
          }
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[hero, sheet(pinned: false)],
            ),
          );
        },
      ),
    );
  }

  /// Ниже этой высоты закреплять действия нельзя: сцене и листу не хватит места.
  static const double _pinnedMinHeight = 420;

  /// Стиль основного действия системы завершения (тот же, что у CTA листа).
  static ButtonStyle _primaryAction(BuildContext context) =>
      AppButtons.large(context).copyWith(
        backgroundColor: WidgetStatePropertyAll<Color>(
          SessionCompletionTheme.primary(context),
        ),
        foregroundColor: WidgetStatePropertyAll<Color>(
          SessionCompletionTheme.onPrimary(context),
        ),
      );

  /// Число ошибок = всего − верно.
  int get errorsCount => total - correct;
}

/// Мятная сцена итогов Study: значок режима, заголовок, точность и счёт.
class _StudyResultsHero extends StatelessWidget {
  const _StudyResultsHero({
    required this.title,
    required this.accuracy,
    required this.score,
    required this.errors,
    required this.compact,
  });

  final String title;
  final String accuracy;
  final String score;
  final String? errors;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey<String>('study-results-hero'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: SessionCompletionTheme.mintSurface(context),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(34)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        compact ? AppSpacing.sm : AppSpacing.md,
        AppSpacing.lg,
        compact ? AppSpacing.md : AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AppIconBadge(
            icon: Icons.emoji_events_outlined,
            color: scheme.primary,
            size: 48,
          ),
          SizedBox(height: compact ? AppSpacing.xxs : AppSpacing.sm),
          Text(
            title,
            textAlign: TextAlign.center,
            style: compact
                ? SessionCompletionTheme.heroTitle(context)
                      .copyWith(fontSize: 22, height: 28 / 22)
                : SessionCompletionTheme.heroTitle(context),
          ),
          SizedBox(height: compact ? AppSpacing.xxs : AppSpacing.sm),
          Text(
            accuracy,
            textAlign: TextAlign.center,
            style: SessionCompletionTheme.heroResultText(context)
                .copyWith(fontSize: compact ? 21 : 24, height: 1.3),
          ),
          const SizedBox(height: 2),
          Text(
            score,
            textAlign: TextAlign.center,
            style: SessionCompletionTheme.heroLabel(context),
          ),
          if (errors != null) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              errors!,
              textAlign: TextAlign.center,
              style: SessionCompletionTheme.heroLabel(context).copyWith(
                color: SessionCompletionTheme.againInk(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Два блока итогов: основной проход и повторение (RM-05, F-03).
///
/// Оба блока живут в прокручиваемом теле листа: лицевой результат остаётся
/// результатом основного прохода, а повторение показывается отдельно и не
/// теряется после нового раунда. Если повтора не было, второй блок прямо
/// говорит об этом, а не показывает пустой/вводящий в заблуждение результат.
class _StudyPhasesBlock extends StatelessWidget {
  const _StudyPhasesBlock({
    required this.initialAccuracy,
    required this.initialCorrect,
    required this.initialAnswered,
    required this.retry,
  });

  /// Точность основного прохода, %.
  final int initialAccuracy;

  /// Верных ответов основного прохода.
  final int initialCorrect;

  /// Отвечено в основном проходе.
  final int initialAnswered;

  /// Совокупный итог повторения; `null` — повтора не было.
  final StudySessionResult? retry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final StudySessionResult? retry = this.retry;
    return Column(
      key: const ValueKey<String>('study-results-phases'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _StudyPhaseRow(
          key: const ValueKey<String>('study-results-phase-initial'),
          title: l10n.studyPhaseInitialTitle,
          summary: l10n.studyPhaseSummary(
            initialAccuracy,
            initialCorrect,
            initialAnswered,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _StudyPhaseRow(
          key: const ValueKey<String>('study-results-phase-retry'),
          title: l10n.studyPhaseRetryTitle,
          summary: retry == null
              ? l10n.studyPhaseNotPerformed
              : l10n.studyPhaseSummary(
                  retry.accuracy,
                  retry.correctCount,
                  retry.answeredCount,
                ),
          muted: retry == null,
        ),
      ],
    );
  }
}

/// Строка одного прохода: название фазы и её показатели.
class _StudyPhaseRow extends StatelessWidget {
  const _StudyPhaseRow({
    required this.title,
    required this.summary,
    this.muted = false,
    super.key,
  });

  /// Название прохода (ARB).
  final String title;

  /// Показатели прохода (ARB, существующие метрики).
  final String summary;

  /// Показывать пояснение приглушённым текстом (повтор не выполнялся).
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(title, style: theme.textTheme.titleSmall),
        const SizedBox(height: 2),
        Text(
          summary,
          style: muted
              ? theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                )
              : theme.textTheme.bodyMedium,
        ),
      ],
    );
  }
}

/// Список ошибочных карточек в теле листа (уникальное содержимое итогов).
class _StudyMistakesBlock extends StatelessWidget {
  const _StudyMistakesBlock({
    required this.l10n,
    required this.mistakes,
    required this.title,
  });

  final AppLocalizations l10n;
  final List<Card> mistakes;
  final String title;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Divider(color: theme.colorScheme.outlineVariant),
        const SizedBox(height: AppSpacing.sm),
        Text(title, style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xxs + 2),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: ListView(
            key: const ValueKey<String>('study-mistakes-list'),
            shrinkWrap: true,
            children: <Widget>[
              for (final Card card in mistakes)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: CardText(
                    key: ValueKey<String>('study-mistake-${card.id}'),
                    source: card.front,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: CardText(
                    source: card.back,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
