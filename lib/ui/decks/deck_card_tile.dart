import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/format/app_dates.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Сколько колонок в сетке карточек колод при ширине [width].
///
/// Одна функция для экрана «Колоды» и экрана «Архив»: F34 — на 4K сетка
/// использует площадь (5 колонок ≈ 490 px), на 2K/FullHD — 4/3, на телефоне —
/// одна.
int deckGridColumns(double width) {
  if (width >= 2200) return 5;
  if (width >= 1700) return 4;
  if (width >= 900) return 3;
  if (width >= 600) return 2;
  return 1;
}

/// Карточка колоды — общая для главного экрана и архива (итерация «Фикс
/// BottomSheet и Экран Архива»).
///
/// Раньше карточка была приватной `_DeckTile` экрана «Колоды», и архивной
/// колоде пришлось бы рисовать вторую, похожую. Теперь одна карточка:
/// * обычная колода — статус (к повторению/новые/пусто), прогресс, дата
///   обновления и действие «Учить» (или «Смотреть» для пустой);
/// * архивная колода (`archivedAt != null`) — пометка «В архиве», дата
///   архивации и кнопка «Восстановить»; кнопки «Учить» у неё нет.
class AppDeckCardTile extends StatelessWidget {
  /// Создаёт карточку колоды.
  const AppDeckCardTile({
    required this.summary,
    required this.onOpen,
    required this.onMenu,
    this.onStudy,
    this.onRestore,
    super.key,
  });

  /// Сводка колоды (счётчики, признак архива).
  final DeckSummary summary;

  /// Тап по карточке (открыть колоду или действия архива).
  final VoidCallback onOpen;

  /// Меню действий «⋮».
  final VoidCallback onMenu;

  /// Запуск сессии: открывает лист режимов (аудит v4, V5). Для архивной
  /// колоды не используется.
  final VoidCallback? onStudy;

  /// Восстановление из архива — обязательное действие архивной колоды.
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool archived = summary.deck.isArchived;
    assert(
      !archived || onRestore != null,
      'Для архивной колоды карточке нужно действие «Восстановить»',
    );
    final int studied = summary.totalCards - summary.newCards;
    final double progress = summary.totalCards == 0
        ? 0
        : studied / summary.totalCards;
    final bool hasWork = summary.dueCards > 0 || summary.newCards > 0;
    // Аудит 2.0 (P3-13): единый формат дат интерфейса.
    final DateTime datedAt = archived
        ? summary.deck.archivedAt ?? summary.deck.updatedAt
        : summary.deck.updatedAt;
    final String date = formatRelativeDate(datedAt);

    // Аудит 2.0 (P2-08): плитка выравнивается по содержимому, без резерва
    // «три строки под имя». Под имя оставлено ровно две строки — плитки одной
    // строки получают одинаковую высоту, но пустоты между именем и счётчиками
    // больше нет (высота ≈230 вместо 287).
    return AppPanel(
      key: ValueKey<String>('deck-tile-${summary.deck.id}'),
      onTap: onOpen,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AppDeckMonogram(name: summary.deck.name),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: SizedBox(
                  height:
                      (theme.textTheme.titleMedium?.fontSize ?? 18) *
                      (theme.textTheme.titleMedium?.height ?? 1.45) *
                      2,
                  child: Text(
                    summary.deck.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
              IconButton(
                key: ValueKey<String>('deck-menu-${summary.deck.id}'),
                tooltip: l10n.deckMoreActions,
                icon: const Icon(Icons.more_horiz, size: AppSizes.icon),
                onPressed: onMenu,
                style: IconButton.styleFrom(
                  foregroundColor: scheme.outline,
                  // Находка A4: цель не меньше 44×44, а не 32 px.
                  minimumSize: const Size(
                    AppSizes.minTouchTarget,
                    AppSizes.minTouchTarget,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (archived)
                AppStatusChip(
                  label: l10n.deckArchivedChip,
                  tone: AppStatusTone.neutral,
                  icon: Icons.archive_outlined,
                  dense: true,
                )
              else if (summary.totalCards == 0)
                // Находка D18: одно сообщение нейтрального тона вместо чипа
                // «В колоде пока нет карточек» + текста «Нет карточек».
                AppStatusChip(
                  label: l10n.deckCardsEmpty,
                  tone: AppStatusTone.neutral,
                  dense: true,
                )
              else if (summary.dueCards > 0)
                AppStatusChip(
                  label: l10n.deckDueCount(summary.dueCards),
                  // Аудит v4 (V16): «к повторению» — акцент, а не тревога.
                  tone: AppStatusTone.info,
                  icon: Icons.schedule,
                  dense: true,
                )
              else if (summary.newCards > 0)
                AppStatusChip(
                  label: l10n.deckNewCount(summary.newCards),
                  tone: AppStatusTone.neutral,
                  dense: true,
                )
              else if (summary.totalCards > 0)
                AppStatusChip(
                  label: l10n.deckAllReviewed,
                  tone: AppStatusTone.success,
                  icon: Icons.check_circle,
                  dense: true,
                ),
              if (summary.totalCards > 0)
                Text(
                  l10n.deckCardCount(summary.totalCards),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.decksProgressLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                l10n.statisticsRetentionValue((progress * 100).round()),
                style: AppTypography.numeric(
                  context,
                  color: progress >= 1 ? scheme.secondary : scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs + 2),
          AppProgressBar(
            value: progress,
            color: progress >= 1 ? scheme.secondary : scheme.primary,
            semanticsLabel: l10n.decksProgressLabel,
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(height: AppSizes.borderWidth, color: scheme.surfaceContainer),
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints inner) {
                final Widget dateRow = Row(
                  children: <Widget>[
                    Icon(
                      Icons.schedule,
                      size: AppSizes.iconSmall,
                      color: scheme.outline,
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    Expanded(
                      child: Text(
                        archived
                            ? l10n.deckArchivedOn(date)
                            : l10n.deckUpdated(date),
                        // CF-13 (REDESIGN-16): дата архивации не сокращается —
                        // при нехватке ширины переносится на вторую строку.
                        softWrap: true,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                );
                final Widget action = _buildAction(
                  context,
                  l10n,
                  scheme,
                  archived: archived,
                  hasWork: hasWork,
                );
                // CF-13 (REDESIGN-16): дата и кнопка не делят строку, пока
                // дате не хватает места. Порог 360 px с учётом системного
                // кегля: на телефоне «Архивирована 30.11.2026» и широкая
                // кнопка «Восстановить» в одну строку не помещаются.
                final double stackBelow = MediaQuery.textScalerOf(context)
                    .scale(360);
                if (inner.maxWidth < stackBelow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      dateRow,
                      const SizedBox(height: AppSpacing.xs),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: action,
                      ),
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    Expanded(child: dateRow),
                    const SizedBox(width: AppSpacing.xs),
                    action,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Действие в подвале карточки: восстановление для архива, иначе запуск
  /// сессии или просмотр пустой колоды.
  Widget _buildAction(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme, {
    required bool archived,
    required bool hasWork,
  }) {
    if (archived) {
      return OutlinedButton.icon(
        key: ValueKey<String>('deck-restore-${summary.deck.id}'),
        onPressed: onRestore,
        icon: const Icon(Icons.unarchive_outlined),
        label: Text(l10n.archiveRestoreAction),
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          side: BorderSide(color: scheme.primary.withValues(alpha: 0.55)),
          minimumSize: const Size(0, AppSizes.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        ),
      );
    }
    // Аудит v5 (V5-4): «Учить» — действие уровня карточки, поэтому outlined,
    // а не filled: единственное filled-primary на экране — «Новая колода».
    final VoidCallback? study = onStudy;
    if (study != null && hasWork) {
      return OutlinedButton.icon(
        key: ValueKey<String>('deck-study-${summary.deck.id}'),
        onPressed: study,
        icon: const Icon(Icons.play_arrow),
        label: Text(l10n.deckStudyAction),
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          side: BorderSide(color: scheme.primary.withValues(alpha: 0.55)),
          minimumSize: const Size(0, AppSizes.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        ),
      );
    }
    // Пустая колода (нет что учить) ведёт к просмотру, как и раньше.
    return OutlinedButton.icon(
      key: ValueKey<String>('deck-study-${summary.deck.id}'),
      onPressed: onOpen,
      icon: const Icon(Icons.visibility_outlined),
      label: Text(l10n.deckReviewAction),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, AppSizes.buttonHeight),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      ),
    );
  }
}

/// Монограмма колоды: нейтральный токен поверхности (аудит v4, V37/V47).
///
/// Раньше цвет выбирался хешем имени из четырёх ролей — в одной сетке
/// соседствовали красный, зелёный и индиго без смысла, а два оттенка были
/// визуально неразличимы. Теперь монограмма нейтральная, а цвет колоды несут
/// её статусные чипы.
class AppDeckMonogram extends StatelessWidget {
  /// Создаёт монограмму колоды.
  const AppDeckMonogram({
    required this.name,
    this.size = 44,
    this.mint = false,
    super.key,
  });

  /// Имя колоды (первая буква).
  final String name;

  /// Сторона квадрата: 44 в плитке сетки, 36–44 в компактной строке, 48 на
  /// витрине главной страницы.
  final double size;

  /// Мятный тон утверждённого макета главной (REDESIGN-04).
  ///
  /// По умолчанию `false` — архив и прежние экраны сохраняют нейтральную
  /// монограмму; главная передаёт `true` (фон `deckMintSurface`, буква
  /// `deckMintText`, Manrope 700).
  final bool mint;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String letter = name.trim().isEmpty
        ? '?'
        : name.trim().substring(0, 1).toUpperCase();
    final Color background = mint
        ? AppColors.deckMintSurface(scheme)
        : scheme.surfaceContainerHigh;
    final Color foreground = mint
        ? AppColors.deckMintText(scheme)
        : scheme.onSurface;
    final TextStyle? letterStyle = mint
        ? AppTypography.deckMetric(
            context,
            color: foreground,
          ).copyWith(fontSize: 20 * AppAdaptive.factorForContext(context))
        : theme.textTheme.titleMedium?.copyWith(
            color: foreground,
            fontWeight: FontWeight.w600,
          );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(
          mint ? AppRadii.monogram : AppRadii.input,
        ),
      ),
      alignment: Alignment.center,
      child: Text(letter, style: letterStyle),
    );
  }
}
