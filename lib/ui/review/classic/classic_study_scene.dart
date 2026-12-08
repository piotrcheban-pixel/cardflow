import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/classic/classic_control_dock.dart';
import 'package:tezo/ui/review/classic/classic_study_card.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Сцена классического изучения: карточка + нижний док оценок.
///
/// Извлечена из `ReviewSessionScreen` без изменения разметки (REDESIGN-17,
/// Q2): те же `ClassicStudyTheme`, `AnimatedSwitcher`, `ClassicStudyCard`,
/// `ClassicControlDock` и позиция сообщения сессии. Practice переиспользует
/// сцену, поэтому не дублирует карточку/док и не копирует механику Classic.
class ClassicStudyScene extends StatelessWidget {
  /// Создаёт сцену.
  const ClassicStudyScene({
    required this.card,
    required this.revealed,
    required this.showRatings,
    required this.enabled,
    required this.onTap,
    required this.onReveal,
    required this.onRating,
    required this.scrollController,
    this.mediaBytes = const <String, Uint8List>{},
    this.mediaMetadata = const <String, MediaMetadata>{},
    this.onRetryMedia,
    this.notice,
    this.cardWrapperKey,
    this.revealKey,
    this.anchorShortContent = false,
    super.key,
  });

  /// Текущая карточка.
  final Card card;

  /// Ответ раскрыт.
  final bool revealed;

  /// Показывать оценки (после завершения переворота).
  final bool showRatings;

  /// Доступны ли действия (нет записи в БД).
  final bool enabled;

  /// Тап по лицевой стороне.
  final VoidCallback onTap;

  /// Раскрыть ответ.
  final VoidCallback onReveal;

  /// Оценка.
  final ValueChanged<Rating> onRating;

  /// Контроллер прокрутки текущей карточки.
  final ScrollController scrollController;

  /// Байты изображений.
  final Map<String, Uint8List> mediaBytes;

  /// Метаданные изображений.
  final Map<String, MediaMetadata> mediaMetadata;

  /// Повтор чтения изображения.
  final VoidCallback? onRetryMedia;

  /// Сообщение сессии над доком; `null` — сообщения нет.
  final Widget? notice;

  /// Дополнительный ключ карточки (Practice — `practice-card`).
  ///
  /// Кладётся **внутрь** ключа `card-<id>`: `AnimatedSwitcher` продолжает
  /// видеть уникальный ключ карточки и анимировать смену, как в Classic.
  final Key? cardWrapperKey;

  /// Ключ кнопки «Показать ответ» (Practice — `practice-reveal`).
  final Key? revealKey;

  /// Верхняя привязка короткого текстового содержимого (CF-22).
  ///
  /// Передаётся «Классикой». «Тренировка» использует ту же сцену, но оставляет
  /// оптическое центрирование, поэтому не включает флаг.
  final bool anchorShortContent;

  @override
  Widget build(BuildContext context) {
    final bool hasImage = ClassicStudyCard.hasImage(card);
    return SafeArea(
      key: const ValueKey<String>('classic-study-scene'),
      top: false,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool compact = ClassicStudyTheme.compact(context);
          final double dockHeight = ClassicStudyTheme.dockHeightFor(context);
          final double gap = compact ? 6 : ClassicStudyTheme.stageGap;
          final double verticalPadding = compact ? 0 : AppSpacing.sm;
          final double cardWidth = ClassicStudyTheme.cardWidth(context);
          // AUD-18-01-R2: notice — отдельный элемент колонки между карточкой и
          // доком, а не Positioned-слой поверх карточки. Карточка получает
          // высоту, оставшуюся после notice и дока, поэтому сообщение не
          // закрывает вопрос/ответ. Потолок 40 % сцены: длинный текст
          // прокручивается внутри notice, а не вытесняет содержимое.
          final double noticeLimit = constraints.maxHeight.isFinite
              ? math.max(0, (constraints.maxHeight - verticalPadding * 2) * 0.4)
              : double.infinity;
          return Padding(
            padding: EdgeInsets.symmetric(vertical: verticalPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints cardSpace) {
                      final double availableHeight = math.max(
                        0,
                        cardSpace.maxHeight,
                      );
                      final double cardHeight = math.min(
                        ClassicStudyTheme.cardHeightFor(
                          context,
                          availableHeight: availableHeight,
                          hasImage: hasImage,
                        ),
                        availableHeight,
                      );
                      Widget cardWidget = ClassicStudyCard(
                        card: card,
                        width: cardWidth,
                        height: cardHeight,
                        revealed: revealed,
                        onTap: onTap,
                        scrollController: scrollController,
                        mediaBytes: mediaBytes,
                        mediaMetadata: mediaMetadata,
                        onRetryMedia: onRetryMedia,
                        anchorShortContent: anchorShortContent,
                      );
                      final Key? wrapperKey = cardWrapperKey;
                      if (wrapperKey != null) {
                        cardWidget = KeyedSubtree(
                          key: wrapperKey,
                          child: cardWidget,
                        );
                      }
                      // AnimatedSwitcher сравнивает ключ непосредственного
                      // ребёнка: уникальный ключ карточки должен быть
                      // снаружи обёртки Practice.
                      cardWidget = KeyedSubtree(
                        key: ValueKey<String>('card-${card.id}'),
                        child: cardWidget,
                      );
                      return Center(
                        child: AnimatedSwitcher(
                          duration: AppMotion.duration(
                            context,
                            AppDurations.medium,
                          ),
                          switchInCurve: AppMotion.enter,
                          switchOutCurve: AppMotion.enter,
                          transitionBuilder:
                              (Widget child, Animation<double> animation) {
                                return FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.015),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                );
                              },
                          child: cardWidget,
                        ),
                      );
                    },
                  ),
                ),
                if (notice != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.xs),
                  Center(
                    child: ConstrainedBox(
                      key: const ValueKey<String>('classic-scene-notice-slot'),
                      constraints: BoxConstraints(
                        maxWidth: cardWidth,
                        maxHeight: noticeLimit,
                      ),
                      child: notice!,
                    ),
                  ),
                ],
                SizedBox(height: gap),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(
                    width: cardWidth,
                    height: dockHeight,
                    child: ClassicControlDock(
                      revealed: revealed,
                      showRatings: showRatings,
                      enabled: enabled,
                      onReveal: onReveal,
                      onRating: onRating,
                      revealKey: revealKey,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
