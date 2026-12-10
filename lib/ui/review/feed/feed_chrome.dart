import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_aura.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Шапка C+: назад, капс-название колоды, номер цикла и двузначный счётчик.
class FeedHeader extends StatelessWidget {
  /// Создаёт шапку.
  const FeedHeader({
    required this.title,
    required this.position,
    required this.total,
    required this.onClose,
    this.cycleNumber = 1,
    this.showClose = true,
    super.key,
  });

  /// Название колоды.
  final String title;

  /// Текущая позиция внутри цикла (1-based; 0 — неизвестна).
  final int position;

  /// Размер пула (0 — неизвестен).
  final int total;

  /// Номер текущего цикла ленты, 1-based.
  final int cycleNumber;

  /// Выход.
  final VoidCallback onClose;

  /// Показывать ли кнопку выхода.
  final bool showClose;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String counter = total <= 0
        ? l10n.feedUnknownPosition
        : '${position.clamp(1, total).toString().padLeft(2, '0')} / '
              '${total.toString().padLeft(2, '0')}';
    // Справа номер цикла и позиция. Требование владельца: «Цикл X» и «Y / Z»
    // видны полностью — обрезки многоточием здесь быть не может. Поэтому блок
    // целиком уходит в `FittedBox(scaleDown)`: при нехватке ширины или при
    // увеличенном масштабе текста он уменьшается, но не теряет символы.
    final Widget right = total <= 0
        ? Text(
            counter,
            key: const ValueKey<String>('feed-progress-counter'),
            maxLines: 1,
            softWrap: false,
            style: FeedTheme.counter(context),
          )
        : Semantics(
            label: l10n.feedCycleProgress(
              cycleNumber,
              position.clamp(1, total),
              total,
            ),
            child: ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    l10n.feedCycleLabel(cycleNumber),
                    key: const ValueKey<String>('feed-cycle-counter'),
                    maxLines: 1,
                    softWrap: false,
                    style: FeedTheme.label(
                      context,
                      color: FeedTheme.muted(context),
                    ),
                  ),
                  Text(
                    counter,
                    key: const ValueKey<String>('feed-progress-counter'),
                    maxLines: 1,
                    softWrap: false,
                    style: FeedTheme.counter(context),
                  ),
                ],
              ),
            ),
          );
    final Widget cycleBlock = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: right,
    );
    // SafeArea внутри шапки: на экране ленты она уже лежит в SafeArea (тогда
    // отступ равен нулю и ничего не меняется), но шапка используется и в
    // состояниях загрузки/ошибки, где обёртки может не быть.
    return SafeArea(
      bottom: false,
      left: false,
      right: false,
      child: SizedBox(
        height: FeedTheme.headerHeight,
        child: Stack(
          children: <Widget>[
            // B3 (ORCH3): мягкая аура в шапке ленты — статичный фон, никаких
            // анимаций и таймеров (disableAnimations не на что влиять).
            const Positioned.fill(child: AppHeaderAura(strength: 0.7)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  // Блок счётчиков занимает не больше 42 % ширины шапки: название
                  // колоды остаётся читаемым, а блок прижат к правому краю (он
                  // последний и не растягивается). `FittedBox` внутри уменьшает
                  // текст, если он не влезает, — многоточия нет.
                  final double maxCounterWidth = constraints.maxWidth * 0.42;
                  return Row(
                    children: <Widget>[
                      if (showClose)
                        IconButton(
                          key: const ValueKey<String>('review-close'),
                          tooltip: l10n.reviewCloseTooltip,
                          constraints: const BoxConstraints.tightFor(
                            width: FeedTheme.minTouchTarget,
                            height: FeedTheme.minTouchTarget,
                          ),
                          padding: EdgeInsets.zero,
                          onPressed: onClose,
                          icon: Icon(
                            Icons.arrow_back,
                            size: AppSizes.navIcon,
                            color: FeedTheme.muted(context),
                          ),
                        )
                      else
                        const SizedBox(width: FeedTheme.minTouchTarget),
                      const SizedBox(width: 4),
                      // Название колоды — единственный текст, которому разрешено
                      // многоточие: оно не несёт счётного смысла.
                      Expanded(
                        child: Text(
                          title.toUpperCase(),
                          key: const ValueKey<String>('feed-deck-title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: FeedTheme.label(
                            context,
                            color: FeedTheme.muted(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxCounterWidth),
                        child: cycleBlock,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Внешняя оболочка карточки C+: постоянная тень, радиус, без рамки.
class FeedCardShell extends StatelessWidget {
  /// Создаёт оболочку.
  const FeedCardShell({required this.child, this.color, super.key});

  /// Содержимое.
  final Widget child;

  /// Цвет поверхности; `null` — белая.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(FeedTheme.cardRadius),
        boxShadow: FeedTheme.shadow(context),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(FeedTheme.cardRadius),
        child: Material(
          color: color ?? FeedTheme.surface(context),
          child: child,
        ),
      ),
    );
  }
}

/// Скелетон загрузки ленты C+.
class FeedSkeleton extends StatelessWidget {
  /// Создаёт скелетон.
  const FeedSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = FeedTheme.cardWidthFor(
          constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width,
        );
        final double height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 640;
        final double cardHeight = _cardHeightFor(
          height - FeedTheme.headerHeight,
        );
        return Column(
          children: <Widget>[
            FeedHeader(
              title: l10n.reviewModeFeed,
              position: 0,
              total: 0,
              showClose: false,
              onClose: () {},
            ),
            Expanded(
              child: Center(
                child: SizedBox(
                  width: width,
                  height: cardHeight,
                  child: const FeedCardShell(
                    key: ValueKey<String>('feed-skeleton'),
                    child: _SkeletonBody(),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

double _cardHeightFor(double availableHeight) =>
    (availableHeight - FeedTheme.stageInset * 2)
        .clamp(240.0, 1600.0)
        .toDouble();

class _SkeletonBody extends StatelessWidget {
  const _SkeletonBody();

  @override
  Widget build(BuildContext context) {
    final Color block = FeedTheme.track(context);
    // Круг «открыть ответ» скелетона — тинт акцента из токенов, а не
    // светлый литерал `#F1F4FE`: в тёмной теме литерал оставался светлой
    // заплатой на тёмной карточке.
    final Color accentCircle = AppColors.deckPrimaryTint(
      Theme.of(context).colorScheme,
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double height = constraints.maxHeight;
        final double media = height * 0.46;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            FeedTheme.cardPadding,
            FeedTheme.cardPadding,
            FeedTheme.cardPadding,
            FeedTheme.cardPadding,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 86,
                    height: 14,
                    decoration: BoxDecoration(
                      color: block,
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: block,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                height: media,
                decoration: BoxDecoration(
                  color: block,
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              const SizedBox(height: 20),
              for (final double width in <double>[0.8, 0.68, 0.44])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FractionallySizedBox(
                    widthFactor: width,
                    child: Container(
                      height: 16,
                      decoration: BoxDecoration(
                        color: block,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              Row(
                children: <Widget>[
                  Container(
                    width: 150,
                    height: 12,
                    decoration: BoxDecoration(
                      color: block,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: accentCircle,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Ошибка загрузки ленты C+.
class FeedErrorView extends StatelessWidget {
  /// Создаёт состояние ошибки.
  const FeedErrorView({required this.onRetry, super.key});

  /// Повторить загрузку.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return FeedStateLayout(
      key: const ValueKey<String>('feed-error'),
      title: l10n.reviewModeFeed,
      icon: Icons.error_outline,
      message: l10n.reviewLoadError,
      actionLabel: l10n.retry,
      actionKey: const ValueKey<String>('feed-error-retry'),
      onAction: onRetry,
    );
  }
}

/// План сессии не найден (сохранённый контракт конструктора).
class FeedPlanMissingView extends StatelessWidget {
  /// Создаёт состояние.
  const FeedPlanMissingView({required this.onBack, super.key});

  /// Возврат назад.
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return FeedStateLayout(
      key: const ValueKey<String>('feed-plan-missing'),
      title: l10n.reviewModeFeed,
      icon: Icons.search_off,
      message: l10n.reviewPlanMissingTitle,
      detail: l10n.reviewPlanMissingMessage,
      actionLabel: l10n.reviewBack,
      onAction: onBack,
    );
  }
}

/// Общая сцена состояний: шапка + белая карточка C+.
class FeedStateLayout extends StatelessWidget {
  /// Создаёт сцену.
  const FeedStateLayout({
    required this.title,
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.detail,
    this.actionKey,
    super.key,
  });

  /// Название колоды/режима в шапке.
  final String title;

  /// Иконка.
  final IconData icon;

  /// Заголовок.
  final String message;

  /// Пояснение.
  final String? detail;

  /// Подпись действия.
  final String actionLabel;

  /// Действие.
  final VoidCallback onAction;

  /// Ключ действия.
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = FeedTheme.cardWidthFor(
          constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width,
        );
        final double height = _cardHeightFor(
          (constraints.maxHeight.isFinite ? constraints.maxHeight : 640) -
              FeedTheme.headerHeight,
        );
        return Column(
          children: <Widget>[
            FeedHeader(title: title, position: 0, total: 0, onClose: onAction),
            Expanded(
              child: Center(
                child: SizedBox(
                  width: width,
                  height: height,
                  child: FeedCardShell(
                    child: Padding(
                      padding: const EdgeInsets.all(FeedTheme.cardPadding),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: FeedTheme.answerSurface(context),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              icon,
                              size: 30,
                              color: FeedTheme.mintText(context),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            message,
                            textAlign: TextAlign.center,
                            style: FeedTheme.answer(context),
                          ),
                          if (detail != null) ...<Widget>[
                            const SizedBox(height: 8),
                            Text(
                              detail!,
                              textAlign: TextAlign.center,
                              style: FeedTheme.hint(context),
                            ),
                          ],
                          const SizedBox(height: 24),
                          SizedBox(
                            width: 220,
                            height: 48,
                            child: FilledButton(
                              key: actionKey,
                              onPressed: onAction,
                              style: FilledButton.styleFrom(
                                backgroundColor: FeedTheme.primary(context),
                                foregroundColor: FeedTheme.onPrimary(context),
                                shape: const RoundedRectangleBorder(
                                  borderRadius: BorderRadius.all(
                                    Radius.circular(12),
                                  ),
                                ),
                              ),
                              child: Text(actionLabel),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
