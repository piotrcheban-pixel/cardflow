import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_info_hint.dart';
import 'package:tezo/ui/review/classic/classic_progress_indicator.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Компактная шапка классического изучения (B+).
///
/// 56 px + 18 px прогресса. Крестик, название колоды, «1 / N», условные undo и
/// «Почему?». Прогресс — позиция, а не число оценённых; это устраняет
/// противоречие старой пары «1 / 9» + пустая полоса.
class ClassicStudyAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  /// Создаёт шапку.
  const ClassicStudyAppBar({
    required this.title,
    required this.current,
    required this.total,
    required this.onClose,
    required this.undoEnabled,
    required this.onUndo,
    this.whyExcerpt,
    this.onWhyPressed,
    this.showClose = true,
    this.showProgress = true,
    this.infoMessage,
    this.infoTooltip,
    this.onInfo,
    this.undoTooltip,
    super.key,
  });

  /// Название колоды.
  final String title;

  /// Текущая карточка, 1-based.
  final int current;

  /// Всего карточек.
  final int total;

  /// Закрыть/выйти.
  final VoidCallback onClose;

  /// Доступен ли откат.
  final bool undoEnabled;

  /// Откат.
  final VoidCallback onUndo;

  /// Подсказка Undo; `null` — общая подпись [AppLocalizations.reviewUndoTooltip].
  ///
  /// RM-05: Study-режимы передают фазу отменяемого ответа (основной проход или
  /// повторение), чтобы действие не отменяло ответ другого прохода незаметно.
  /// Classic/Practice не передают значение — их поведение не меняется.
  final String? undoTooltip;

  /// Цитата источника; `null` — иконки «Почему?» нет.
  final String? whyExcerpt;

  /// Свой обработчик «Почему?».
  final VoidCallback? onWhyPressed;

  /// Показывать крестик.
  final bool showClose;

  /// Показывать строку прогресса.
  final bool showProgress;

  /// Пояснение режима для кнопки «i»; `null` — кнопки нет.
  ///
  /// Аддитивный слот (REDESIGN-17, Q1): Classic не передаёт его, поэтому
  /// внешний вид и состав действий Classic не меняются. Practice передаёт
  /// пояснение «без FSRS»; нажатие открывает короткий лист.
  final String? infoMessage;

  /// Подсказка кнопки «i»; `null` — [infoMessage].
  final String? infoTooltip;

  /// Свой обработчик «i»; если не задан — открывается лист с [infoMessage].
  final VoidCallback? onInfo;

  @override
  Size get preferredSize =>
      Size.fromHeight(AppSizes.headerHeight + (showProgress ? 18 : 0));

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Color canvas = ClassicStudyTheme.canvas(context);
    final Color muted = ClassicStudyTheme.muted(context);
    final String? excerpt = whyExcerpt;
    final bool hasWhy = onWhyPressed != null || excerpt != null;
    final String? info = infoMessage;
    final bool hasInfo = info != null || onInfo != null;
    return AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: AppSizes.headerHeight,
      // CF-02 (REDESIGN-15): `titleSpacing` — гарантированный зазор между
      // заголовком и экшенами. Ноль прижимал центрированное имя колоды вплотную
      // к счётчику уже на 130–150 % («Биология клетки1 / 9»).
      titleSpacing: AppSpacing.xs,
      centerTitle: true,
      leadingWidth: showClose ? AppSizes.headerHeight : 0,
      leading: showClose
          ? IconButton(
              key: const ValueKey<String>('review-close'),
              tooltip: l10n.reviewCloseTooltip,
              icon: const Icon(Icons.close, size: AppSizes.navIcon),
              color: muted,
              onPressed: onClose,
            )
          : null,
      // CF-02 (REDESIGN-15): имя колоды живёт в своей зоне (между крестиком и
      // счётчиком), сокращается эллипсисом и остаётся доступным целиком в
      // Tooltip — важная информация не теряется.
      title: Tooltip(
        message: title,
        excludeFromSemantics: true,
        child: Text(
          title,
          key: const ValueKey<String>('review-title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTypography.studyDeckTitle(
            context,
            color: ClassicStudyTheme.ink(context),
          ),
        ),
      ),
      actions: <Widget>[
        if (total > 0)
          Padding(
            // CF-02 (REDESIGN-15): компактный зазор вокруг счётчика отдаёт
            // заголовку ещё 8 px — имя колоды целиком помещается на 360/150 %,
            // не соприкасаясь со счётчиком.
            padding: const EdgeInsets.only(right: AppSpacing.xxs),
            child: Center(
              child: Text(
                l10n.reviewCardCounterShort(current.clamp(1, total), total),
                key: const ValueKey<String>('review-counter'),
                maxLines: 1,
                style: AppTypography.studyCounter(context, color: muted),
              ),
            ),
          ),
        if (hasInfo)
          IconButton(
            key: const ValueKey<String>('review-info'),
            tooltip: infoTooltip ?? l10n.appInfoTooltip,
            color: muted,
            icon: const Icon(Icons.help_outline, size: AppSizes.navIcon),
            onPressed:
                onInfo ??
                (info == null
                    ? null
                    : () => showAppInfoSheet(
                        context,
                        title: title,
                        message: info,
                      )),
          ),
        if (undoEnabled)
          IconButton(
            key: const ValueKey<String>('review-undo'),
            tooltip: undoTooltip ?? l10n.reviewUndoTooltip,
            color: muted,
            icon: const Icon(Icons.undo, size: AppSizes.navIcon),
            onPressed: onUndo,
          ),
        if (hasWhy)
          IconButton(
            key: const ValueKey<String>('review-why'),
            tooltip: l10n.reviewWhyTooltip,
            color: muted,
            icon: const Icon(Icons.format_quote, size: AppSizes.navIcon),
            onPressed:
                onWhyPressed ??
                (excerpt == null
                    ? null
                    : () => showReviewSourceExcerpt(context, excerpt)),
          ),
      ],
      bottom: showProgress && total > 0
          ? PreferredSize(
              preferredSize: const Size.fromHeight(18),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: ClassicStudyTheme.cardWidth(context),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
                    child: ClassicProgressIndicator(
                      current: current,
                      total: total,
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}
