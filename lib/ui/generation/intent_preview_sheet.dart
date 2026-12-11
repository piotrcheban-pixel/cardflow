/// Лист «Что я понял» (UI Ц5, S5-P4.1) — показ разбора запроса до запуска.
///
/// Путь A брифа: экран не вызывает preflight до денежной кнопки. Разбор
/// строится по тапу на строку-вход ([IntentPreviewRow]) и показывается в
/// высоком листе ([showIntentPreviewSheet]) — данные приходят из
/// [buildIntentPreview] (`intent_preview_service.dart`), без сети и LLM.
///
/// Правила проекта, которым подчиняется лист:
/// * текст — только `AppLocalizations`, ни одного литерала;
/// * цвета — семантические роли темы (контраст ≥ 4,5:1), не хардкод;
/// * собственных анимаций нет (`disableAnimations` не ломает открытие);
/// * содержимое прокручивается — 390×844 при `textScale 1.5` не переполняется.
library;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/core/document/pairing_pipeline.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_buttons.dart';
import 'package:tezo/ui/components/app_dialogs.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/generation/generation_error_message.dart';
import 'package:tezo/ui/generation/intent_preview_service.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Компактная строка-вход в лист «Что я понял».
///
/// Показывает короткую сводку ([summary]) и открывает лист по тапу ([onTap]).
/// Разбор запроса строится лениво — уже в обработчике тапа, а не в `build`:
/// форма перерисовывается на каждый символ пожеланий, и считать структуру
/// документа на каждую перерисовку нельзя.
class IntentPreviewRow extends StatelessWidget {
  /// Создаёт строку-вход.
  const IntentPreviewRow({
    required this.summary,
    required this.onTap,
    super.key,
  });

  /// Короткая сводка разбора (строка ARB).
  final String summary;

  /// Открывает лист «Что я понял»; `null` — строка не интерактивна.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return AppPanel(
      onTap: onTap,
      semanticLabel: summary,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.fact_check_outlined,
            size: AppSizes.navIcon,
            color: scheme.primary,
          ),
          const SizedBox(width: AppSpacing.xs + 2),
          Expanded(
            child: Text(
              summary,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Icon(
            Icons.chevron_right,
            size: AppSizes.navIcon,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// Тело листа «Что я понял»: ограничения, режим, валидация и пары.
///
/// Предпросмотр **read-only** (Review B, D-043): пользователь видит разбор
/// запроса, но не управляет упаковкой пар — мёртвого контрола исключения в
/// листе нет. Пары без отметки упаковываются в карточки автоматически, а пары
/// с отметкой «требует проверки» — **нет**: дословное извлечение их
/// отбрасывает, проверить такую пару нужно вручную (это и говорит note).
///
/// [IntentPreview.notApplicable] (текста документа нет) добавляет строку-
/// пояснение и не блокирует запуск: валидация к отсутствующему документу
/// неприменима (preflight-parity, D-043).
class IntentPreviewBody extends StatelessWidget {
  /// Создаёт тело листа.
  const IntentPreviewBody({
    required this.preview,
    this.onGenerate,
    this.scrollController,
    super.key,
  });

  /// Разбор запроса (строится в `buildIntentPreview`, не в виджете).
  final IntentPreview preview;

  /// Запуск генерации; `null` — кнопка недоступна (стенд/предпросмотр).
  final VoidCallback? onGenerate;

  /// Контроллер прокрутки листа (`showAppDetentSheet`): свайп вниз
  /// уменьшает лист, а не только прокручивает содержимое.
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final bool canGenerate =
        preview.validation is ValidationOk && onGenerate != null;
    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ..._validationWidgets(l10n, theme),
          ..._constraintWidgets(l10n, theme),
          ..._modeWidgets(l10n, theme),
          ..._extractionWidgets(l10n, theme),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.end,
            children: <Widget>[
              TextButton(
                key: const ValueKey<String>('intent-preview-close'),
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey<String>('intent-preview-generate'),
                onPressed: canGenerate ? onGenerate : null,
                style: AppButtons.large(context),
                child: Text(l10n.generationStart),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Блок валидации: подтверждение или баннер остановки с подсказками.
  List<Widget> _validationWidgets(AppLocalizations l10n, ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    final ValidationResult validation = preview.validation;
    if (validation is! ValidationAmbiguous) {
      return <Widget>[
        Container(
          key: const ValueKey<String>('intent-preview-ok'),
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(AppRadii.input),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Icons.check_circle_outline,
                size: AppSizes.navIcon,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  l10n.generationIntentValidationOk,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
        // Текста документа нет: проверка области к нему неприменима, запуск
        // возможен. Строка объясняет, почему лист ничего не заблокировал.
        if (preview.notApplicable) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          Container(
            key: const ValueKey<String>('intent-preview-not-applicable'),
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadii.input),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.text_snippet_outlined,
                  size: AppSizes.navIcon,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    l10n.generationIntentNotApplicable,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
      ];
    }
    // Причина — строка ARB (`validationReasonMessage`), подробность и
    // «как исправить» — доменный текст конкретной причины (решение D1):
    // он несёт номера разделов и числа, которые в ARB не собрать.
    final String reason = validationReasonMessage(l10n, validation.reasonCode);
    return <Widget>[
      Container(
        key: const ValueKey<String>('intent-preview-banner'),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.error_outline,
                    size: AppSizes.navIcon,
                    color: scheme.onErrorContainer,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      reason,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              validation.userMessage,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
            if (validation.suggestedFixes.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(
                l10n.generationIntentRejectFixesTitle,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              for (final String fix in validation.suggestedFixes)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    fix,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
    ];
  }

  /// Секция ограничений: чипы только для непустых категорий.
  ///
  /// Число карточек — заказ из поля «количество» ([IntentPreview.requestedCards]);
  /// если поле пустое — число из текста запроса. Это не `constraints`: те
  /// остаются разбором текста, и по ним считает валидатор (S5-P4.1c).
  List<Widget> _constraintWidgets(AppLocalizations l10n, ThemeData theme) {
    final UserHardConstraints constraints = preview.constraints;
    final int? cardCount = preview.requestedCards ?? constraints.exactCardCount;
    final String? style = intentStyleLabel(l10n, constraints.pedagogicalStyle);
    final String? content = intentContentLabel(l10n, constraints);
    final List<Widget> chips = <Widget>[
      if (cardCount != null)
        AppStatusChip(
          key: const ValueKey<String>('intent-preview-chip-count'),
          label: l10n.generationIntentChipCount(cardCount),
          wrapLabel: true,
        ),
      if (constraints.forcedCardFormat != null)
        AppStatusChip(
          key: const ValueKey<String>('intent-preview-chip-format'),
          label: intentCardFormatLabel(l10n, constraints.forcedCardFormat!),
          wrapLabel: true,
        ),
      AppStatusChip(
        key: const ValueKey<String>('intent-preview-chip-scope'),
        label: intentScopeSummary(l10n, constraints.scope),
        wrapLabel: true,
      ),
      if (style != null)
        AppStatusChip(
          key: const ValueKey<String>('intent-preview-chip-style'),
          label: style,
          wrapLabel: true,
        ),
      if (content != null)
        AppStatusChip(
          key: const ValueKey<String>('intent-preview-chip-content'),
          label: content,
          wrapLabel: true,
        ),
    ];
    if (chips.isEmpty) return const <Widget>[];
    return <Widget>[
      Text(
        l10n.generationIntentConstraintsTitle,
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: AppSpacing.xs),
      Wrap(spacing: AppSpacing.xs, runSpacing: AppSpacing.xxs, children: chips),
      const SizedBox(height: AppSpacing.md),
    ];
  }

  /// Секция режима: как будут строиться карточки.
  List<Widget> _modeWidgets(AppLocalizations l10n, ThemeData theme) {
    return <Widget>[
      Text(l10n.generationIntentModeTitle, style: theme.textTheme.titleMedium),
      const SizedBox(height: 2),
      Text(
        intentModeLabel(l10n, preview.mode),
        key: const ValueKey<String>('intent-preview-mode'),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: AppSpacing.md),
    ];
  }

  /// Секция дословного извлечения: пары и пояснение об автоматической упаковке.
  ///
  /// Показывается только когда `PairingPipeline` реально нашёл пары: пустой
  /// список пар не должен выглядеть как «извлечение будет, но пустое».
  List<Widget> _extractionWidgets(AppLocalizations l10n, ThemeData theme) {
    final List<QaBlockPair> pairs = preview.pairs;
    if (pairs.isEmpty) return const <Widget>[];
    return <Widget>[
      Text(
        l10n.generationIntentExtractionTitle,
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: AppSpacing.xs),
      // Read-only (Review B, D-043): счётчика «будет упаковано X из N» больше
      // нет — выбор пользователю не предлагается. Note объясняет правило
      // честно: пары без отметки уходят в карточки автоматически, а пары с
      // отметкой «требует проверки» дословное извлечение отбрасывает.
      Text(
        l10n.generationIntentPairsNote,
        key: const ValueKey<String>('intent-preview-pairs-note'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      for (var index = 0; index < pairs.length; index++)
        _pairTile(l10n, theme, pairs[index], index),
      const SizedBox(height: AppSpacing.md),
    ];
  }

  /// Строка пары «вопрос → ответ» — только показ, без контролов упаковки.
  Widget _pairTile(
    AppLocalizations l10n,
    ThemeData theme,
    QaBlockPair pair,
    int index,
  ) {
    final ColorScheme scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Container(
        key: ValueKey<String>('intent-preview-pair-$index'),
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadii.input),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              pair.questionRaw,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              pair.answerRaw,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            // Отметка информационная, но не безобидная: пары с
            // `needsHumanReview` дословное извлечение автоматически не
            // упаковывает — их нужно проверить вручную.
            if (pair.needsHumanReview) ...<Widget>[
              const SizedBox(height: AppSpacing.xxs),
              AppStatusChip(
                label: l10n.generationIntentReviewBadge,
                tone: AppStatusTone.warning,
                icon: Icons.rate_review_outlined,
                wrapLabel: true,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Открывает лист «Что я понял» поверх экрана генерации.
///
/// Высокий лист (`showAppDetentSheet`: 72 % → 92 %, свайп вниз закрывает) —
/// правило проекта для длинных списков: пары с длинными ответами
/// прокручиваются, а не растягивают лист за пределы экрана. Нажатие
/// «Сгенерировать» закрывает лист и запускает переданное действие.
Future<void> showIntentPreviewSheet(
  BuildContext context, {
  required IntentPreview preview,
  VoidCallback? onGenerate,
}) {
  return showAppDetentSheet<void>(
    context: context,
    initialChildSize: 0.72,
    builder: (BuildContext sheetContext, ScrollController controller) {
      final AppLocalizations l10n = AppLocalizations.of(sheetContext);
      void close() => Navigator.of(sheetContext).pop();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppSheetHeader(
            title: l10n.generationIntentSheetTitle,
            subtitle: constraintSummary(preview, l10n),
            icon: Icons.fact_check_outlined,
          ),
          Expanded(
            child: IntentPreviewBody(
              preview: preview,
              scrollController: controller,
              onGenerate: onGenerate == null
                  ? null
                  : () {
                      close();
                      onGenerate();
                    },
            ),
          ),
        ],
      );
    },
  );
}
