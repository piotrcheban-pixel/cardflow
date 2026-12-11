import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/feed/feed_index_badge.dart';
import 'package:tezo/ui/review/feed/feed_media_slot.dart';
import 'package:tezo/ui/review/feed/feed_reader_sheet.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Карточка ленты C+ / Visual Feed (ADR-078).
///
/// Лицевая сторона — белый постер с крупным Manrope-вопросом, индексом и
/// круговой кнопкой; оборот — мятный постер с ответом. Обе стороны строятся
/// заранее и переворачиваются вместе: тень остаётся снаружи, изображение
/// ответа не «доезжает» после середины анимации (Q5).
///
/// Тап по любой части карточки (включая изображение) раскрывает/скрывает
/// ответ (Q1). Отдельная кнопка 44 × 44 открывает зум. Длинный текст читается
/// **на месте**: `FeedTextBlock` прокручивается, ползунок показывает, что текст
/// продолжается, а докрученный до края жест листает ленту (ADR-097). Лист
/// «Читать целиком» остаётся дополнительным способом.
class FeedCardView extends StatefulWidget {
  /// Создаёт карточку ленты.
  const FeedCardView({
    required this.front,
    required this.back,
    required this.revealed,
    required this.onTap,
    this.card,
    this.mediaBytes = const <String, Uint8List>{},
    this.mediaMetadata = const <String, MediaMetadata>{},
    this.onRetryMedia,
    this.compact = false,
    this.position = 1,
    this.total = 1,
    this.showSwipeHint = false,
    this.onNavigate,
    super.key,
  });

  /// Текст вопроса.
  final String front;

  /// Текст ответа.
  final String back;

  /// Показан ли ответ.
  final bool revealed;

  /// Тап по карточке: раскрыть/скрыть ответ.
  final VoidCallback onTap;

  /// Полная карточка для разметки (cloze, LaTeX, occlusion, медиа).
  final Card? card;

  /// Байты изображений по `media.id`.
  final Map<String, Uint8List> mediaBytes;

  /// Атрибуция/вид изображений по `media.id`.
  final Map<String, MediaMetadata> mediaMetadata;

  /// Повтор чтения медиа после ошибки.
  final VoidCallback? onRetryMedia;

  /// Низкое окно: компактные поля (совместимость API).
  final bool compact;

  /// Позиция карточки (1-based) для декоративного индекса.
  final int position;

  /// Всего карточек.
  final int total;

  /// Показывать ли подсказку о свайпе (первая карточка сессии, Q4).
  final bool showSwipeHint;

  /// Переход к соседней карточке ленты: `1` — следующая, `-1` — предыдущая.
  ///
  /// Длинный вопрос прокручивается внутри карточки. Когда текст уже докручен
  /// до края, продолжение жеста листает ленту, а не «залипает» в тексте.
  /// `null` — карточка вне ленты: прокрутка остаётся локальной.
  final ValueChanged<int>? onNavigate;

  @override
  State<FeedCardView> createState() => _FeedCardViewState();
}

class _FeedCardViewState extends State<FeedCardView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flip;
  late final Animation<double> _frontOpacity;
  late final Animation<double> _backOpacity;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    _flip = AnimationController.unbounded(
      vsync: this,
      duration: FeedTheme.flipDuration,
      value: widget.revealed ? 1 : 0,
    );
    _frontOpacity = Tween<double>(begin: 1, end: 0).animate(
      CurvedAnimation(
        parent: _flip,
        // Мягкий crossfade у середины: ни одна сторона не остаётся одна,
        // поэтому промежуточный кадр не пустой.
        curve: const Interval(0.44, 0.56, curve: Curves.easeInOut),
      ),
    );
    _backOpacity = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _flip,
        curve: const Interval(0.44, 0.56, curve: Curves.easeInOut),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    // Обе стороны строятся сразу; дополнительно прогреваем кэш изображений,
    // чтобы ответ с фото не появлялся после переворота (Q5), а полноэкранный
    // просмотр открывался без повторного декодирования.
    //
    // Прогреваются только изображения **этой** карточки (RM-15/F-13). Карта
    // `mediaBytes` в ленте — на весь пул сессии, и прежний прогрев всех её
    // значений декодировал каждое изображение пула в полном размере на каждой
    // новой странице `PageView`. Для фото это переполняло `imageCache`
    // (100 МБ) и вытесняло нужные изображения; при этом показ карточки всё
    // равно идёт через `ResizeImage` (`Image.memory(cacheWidth:)`) с другим
    // ключом кэша, поэтому чужой прогрев ничего не ускорял. Полноэкранный
    // просмотр доступен только у видимой карточки — её собственных id хватает.
    final Card? card = widget.card;
    final Iterable<String> warmIds = card == null
        ? widget.mediaBytes.keys
        : card.mediaIds;
    for (final String id in warmIds) {
      final Uint8List? bytes = widget.mediaBytes[id];
      if (bytes == null || bytes.isEmpty) continue;
      unawaited(precacheImage(MemoryImage(bytes), context));
    }
  }

  @override
  void didUpdateWidget(FeedCardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revealed == widget.revealed) return;
    final Duration duration = AppMotion.duration(
      context,
      FeedTheme.flipDuration,
    );
    if (duration == Duration.zero) {
      _flip.value = widget.revealed ? 1 : 0;
    } else {
      _flip.animateTo(
        widget.revealed ? 1 : 0,
        duration: duration,
        curve: AppMotion.standard,
      );
    }
  }

  @override
  void dispose() {
    _flip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget questionFace = _FeedFaceContent(
      key: const ValueKey<String>('feed-face-question'),
      front: widget.front,
      back: widget.back,
      isAnswer: false,
      card: widget.card,
      mediaBytes: widget.mediaBytes,
      mediaMetadata: widget.mediaMetadata,
      onRetryMedia: widget.onRetryMedia,
      onTap: widget.onTap,
      onOpenFullText: () => _openFullText(context, isAnswer: false),
      onNavigate: widget.onNavigate,
      position: widget.position,
      total: widget.total,
      showSwipeHint: widget.showSwipeHint,
      compact: widget.compact,
    );
    final Widget answerFace = _FeedFaceContent(
      key: const ValueKey<String>('feed-face-answer'),
      front: widget.front,
      back: widget.back,
      isAnswer: true,
      card: widget.card,
      mediaBytes: widget.mediaBytes,
      mediaMetadata: widget.mediaMetadata,
      onRetryMedia: widget.onRetryMedia,
      onTap: widget.onTap,
      onOpenFullText: () => _openFullText(context, isAnswer: true),
      onNavigate: widget.onNavigate,
      position: widget.position,
      total: widget.total,
      showSwipeHint: false,
      compact: widget.compact,
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const ValueKey<String>('feed-card'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FeedTheme.cardRadius),
            // Тень — на внешней оболочке, вне вращаемого содержимого (Q5).
            boxShadow: FeedTheme.shadow(context),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(FeedTheme.cardRadius),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ColoredBox(color: FeedTheme.surface(context)),
                _FlipFace(
                  key: const ValueKey<String>('feed-flip-front'),
                  flip: _flip,
                  isAnswer: false,
                  opacity: _frontOpacity,
                  interactive: !widget.revealed,
                  child: questionFace,
                ),
                _FlipFace(
                  key: const ValueKey<String>('feed-flip-back'),
                  flip: _flip,
                  isAnswer: true,
                  opacity: _backOpacity,
                  interactive: widget.revealed,
                  child: answerFace,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openFullText(BuildContext context, {required bool isAnswer}) {
    return showFeedReader(
      context,
      front: widget.front,
      back: widget.back,
      card: widget.card,
      side: isAnswer ? FeedReaderSide.answer : FeedReaderSide.question,
      mediaBytes: widget.mediaBytes,
      mediaMetadata: widget.mediaMetadata,
      onRetryMedia: widget.onRetryMedia,
    );
  }
}

/// Одна вращающаяся сторона. Содержимое построено заранее; кадры двигают
/// только `Transform`, без пересборки текста/картинок.
class _FlipFace extends StatelessWidget {
  const _FlipFace({
    required this.flip,
    required this.isAnswer,
    required this.opacity,
    required this.interactive,
    required this.child,
    super.key,
  });

  final Animation<double> flip;
  final bool isAnswer;
  final Animation<double> opacity;
  final bool interactive;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !interactive,
      child: ExcludeSemantics(
        excluding: !interactive,
        child: FadeTransition(
          opacity: opacity,
          child: AnimatedBuilder(
            animation: flip,
            child: RepaintBoundary(child: child),
            builder: (BuildContext context, Widget? child) {
              // Не уходим в 90°: карточка видна всю анимацию.
              const double maxAngle = math.pi * 0.28;
              final double angle = isAnswer
                  ? maxAngle * (1 - flip.value)
                  : -maxAngle * flip.value;
              final Matrix4 transform = Matrix4.identity()
                ..setEntry(3, 2, 0.0015)
                ..rotateY(angle);
              return Transform(
                alignment: Alignment.center,
                transform: transform,
                child: child,
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Содержимое одной стороны C+.
class _FeedFaceContent extends StatefulWidget {
  const _FeedFaceContent({
    required this.front,
    required this.back,
    required this.isAnswer,
    required this.card,
    required this.mediaBytes,
    required this.mediaMetadata,
    required this.onRetryMedia,
    required this.onTap,
    required this.onOpenFullText,
    this.onNavigate,
    required this.position,
    required this.total,
    required this.showSwipeHint,
    required this.compact,
    super.key,
  });

  final String front;
  final String back;
  final bool isAnswer;
  final Card? card;
  final Map<String, Uint8List> mediaBytes;
  final Map<String, MediaMetadata> mediaMetadata;
  final VoidCallback? onRetryMedia;
  final VoidCallback onTap;
  final Future<void> Function() onOpenFullText;

  /// Жест дошёл до края текста — листаем ленту.
  final ValueChanged<int>? onNavigate;

  final int position;
  final int total;
  final bool showSwipeHint;
  final bool compact;

  @override
  State<_FeedFaceContent> createState() => _FeedFaceContentState();
}

class _FeedFaceContentState extends State<_FeedFaceContent> {
  bool _overflow = false;

  @override
  void didUpdateWidget(_FeedFaceContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    // GH-01: «Читать целиком» не должно переезжать на следующую карточку.
    // Новый FeedTextBlock (ключ включает текст) сам сообщит актуальный
    // overflow; до этого считаем, что переполнения нет.
    if (oldWidget.front != widget.front ||
        oldWidget.back != widget.back ||
        oldWidget.isAnswer != widget.isAnswer ||
        oldWidget.card?.id != widget.card?.id) {
      _overflow = false;
    }
  }

  bool get _hasMedia {
    final Card? card = widget.card;
    if (card == null || card.occlusionJson != null) return false;
    final List<String> ids = widget.isAnswer
        ? card.answerMediaIds
        : card.questionMediaIds;
    return ids.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final Color background = widget.isAnswer
        ? FeedTheme.answerSurface(context)
        : FeedTheme.surface(context);
    return ColoredBox(
      color: background,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double height = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : 640;
          if (_hasMedia) {
            if (constraints.maxWidth >= 760) {
              return _wideMediaFace(context, background);
            }
            return _mediaFace(
              context,
              height,
              constraints.maxWidth,
              background,
            );
          }
          return _textFace(context, background);
        },
      ),
    );
  }

  Widget _textFace(BuildContext context, Color background) {
    // B1: место под индекс резервируется по экранному условию Q3, а не по
    // факту видимости номера. Иначе появление «Читать целиком» (номер
    // уступает ему место) меняло бы высоту строки и сдвигало текст (GH-01).
    final bool reserveIndex = FeedTheme.showsIndex(context);
    final bool showIndex =
        !widget.isAnswer && reserveIndex && widget.position > 0;
    final bool showWatermark =
        !widget.isAnswer && FeedTheme.showsWatermark(context);
    final Widget body = Padding(
      padding: EdgeInsets.fromLTRB(
        widget.compact ? AppSpacing.lg : FeedTheme.cardPadding,
        widget.compact ? AppSpacing.md : FeedTheme.cardPadding,
        widget.compact ? AppSpacing.lg : FeedTheme.cardPadding,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // GH-01: действие «Читать целиком» живёт в строке заголовка
          // постоянной высоты. Его появление не отнимает у текста 44 px и не
          // вызывает скачка раскладки.
          _faceHeader(
            context,
            showIndex: showIndex,
            reserveIndex: reserveIndex,
          ),
          const SizedBox(height: 20),
          Expanded(
            child: FeedTextBlock(
              key: ValueKey<String>(
                'feed-text-block-${widget.isAnswer}-'
                '${widget.front.hashCode}-${widget.back.hashCode}',
              ),
              fadeColor: background,
              onScrollBeyond: widget.onNavigate,
              decorationKeyPrefix: widget.isAnswer
                  ? 'feed-answer'
                  : 'feed-question',
              onOverflowChanged: (bool value) {
                if (value != _overflow && mounted) {
                  setState(() => _overflow = value);
                }
              },
              child: _cardText(context),
            ),
          ),
          _Footer(
            isAnswer: widget.isAnswer,
            onTap: widget.onTap,
            showSwipeHint: widget.showSwipeHint,
          ),
        ],
      ),
    );
    if (!showWatermark) return body;
    return Stack(
      children: <Widget>[
        Positioned(
          right: 18,
          bottom: 64,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Text(
                AppLocalizations.of(context).feedWatermarkMark,
                key: const ValueKey<String>('feed-watermark'),
                style: FeedTheme.watermark(context),
              ),
            ),
          ),
        ),
        body,
      ],
    );
  }

  /// Строка заголовка стороны: метка, декоративный индекс и — при
  /// переполнении — «Читать целиком». Высота постоянна, поэтому появление
  /// кнопки не сдвигает текст (GH-01, F5).
  Widget _faceHeader(
    BuildContext context, {
    required bool showIndex,
    bool reserveIndex = false,
  }) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double buttonMaxWidth = math.max(96, constraints.maxWidth * 0.62);
        return SizedBox(
          // B1: высота по фактическому глифу индекса, а не жёсткие 44/48 px.
          height: FeedTheme.faceHeaderHeight(
            context,
            reserveIndex: reserveIndex,
          ),
          child: Row(
            children: <Widget>[
              Expanded(child: _SideLabel(isAnswer: widget.isAnswer)),
              // Декоративный индекс уступает место действию «Читать целиком»:
              // текст и доступ к нему важнее украшения (GH-01).
              if (showIndex && !_overflow)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: FeedIndexBadge(position: widget.position),
                ),
              if (_overflow)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: buttonMaxWidth),
                  child: _ReadFullButton(
                    isAnswer: widget.isAnswer,
                    onPressed: () => unawaited(widget.onOpenFullText()),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// Широкая раскладка: изображение слева, текст справа. Картинка получает
  /// ~55 % ширины и всю высоту, а не тонет в центре 920-пиксельной карточки.
  Widget _wideMediaFace(BuildContext context, Color background) {
    final Card card = widget.card!;
    return Padding(
      padding: const EdgeInsets.all(FeedTheme.cardPadding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            flex: 6,
            child: FeedMediaSlot(
              card: card,
              questionSide: !widget.isAnswer,
              mediaBytes: widget.mediaBytes,
              mediaMetadata: widget.mediaMetadata,
              onToggle: widget.onTap,
              onRetryMedia: widget.onRetryMedia,
              expandKey: ValueKey<String>(
                widget.isAnswer
                    ? 'feed-image-expand-answer'
                    : 'feed-image-expand-question',
              ),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _faceHeader(context, showIndex: false),
                const SizedBox(height: 16),
                Expanded(
                  child: FeedTextBlock(
                    key: ValueKey<String>(
                      'feed-wide-media-text-${widget.isAnswer}-'
                      '${widget.front.hashCode}-${widget.back.hashCode}',
                    ),
                    fadeColor: background,
                    onScrollBeyond: widget.onNavigate,
                    decorationKeyPrefix: widget.isAnswer
                        ? 'feed-answer'
                        : 'feed-question',
                    onOverflowChanged: (bool value) {
                      if (value != _overflow && mounted) {
                        setState(() => _overflow = value);
                      }
                    },
                    child: _cardText(context),
                  ),
                ),
                _Footer(
                  isAnswer: widget.isAnswer,
                  onTap: widget.onTap,
                  showSwipeHint: widget.showSwipeHint,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mediaFace(
    BuildContext context,
    double height,
    double width,
    Color background,
  ) {
    final Card card = widget.card!;
    final String text = widget.isAnswer ? widget.back : widget.front;
    final FeedMediaGeometry geometry = FeedTheme.mediaGeometry(
      context,
      height: height,
      width: width,
      text: text,
      isAnswer: widget.isAnswer,
    );
    // GH-01: фото и панель текста — соседи в Column, а не два независимых
    // Positioned. Наложение изображения на вопрос невозможно по построению.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (geometry.imageHeight > 0)
          SizedBox(
            height: geometry.imageHeight,
            child: FeedMediaSlot(
              card: card,
              questionSide: !widget.isAnswer,
              mediaBytes: widget.mediaBytes,
              mediaMetadata: widget.mediaMetadata,
              onToggle: widget.onTap,
              onRetryMedia: widget.onRetryMedia,
              expandKey: ValueKey<String>(
                widget.isAnswer
                    ? 'feed-image-expand-answer'
                    : 'feed-image-expand-question',
              ),
            ),
          ),
        Expanded(
          child: DecoratedBox(
            key: const ValueKey<String>('feed-media-panel'),
            decoration: BoxDecoration(
              color: background,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                FeedTheme.cardPadding,
                geometry.dense ? 8 : 18,
                FeedTheme.cardPadding,
                geometry.dense ? 8 : 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _faceHeader(context, showIndex: false),
                  SizedBox(height: geometry.dense ? 4 : 10),
                  Expanded(
                    child: FeedTextBlock(
                      key: ValueKey<String>(
                        'feed-media-text-block-${widget.isAnswer}-'
                        '${widget.front.hashCode}-${widget.back.hashCode}',
                      ),
                      fadeColor: background,
                      onScrollBeyond: widget.onNavigate,
                      decorationKeyPrefix: widget.isAnswer
                          ? 'feed-answer'
                          : 'feed-question',
                      onOverflowChanged: (bool value) {
                        if (value != _overflow && mounted) {
                          setState(() => _overflow = value);
                        }
                      },
                      child: _cardText(context),
                    ),
                  ),
                  // Низкая карточка: футер и подсказки скрываются, приоритет —
                  // читаемость вопроса. Тап по карточке всё равно раскрывает
                  // ответ, кнопка «Читать целиком» остаётся в заголовке.
                  if (!geometry.dense)
                    _Footer(
                      isAnswer: widget.isAnswer,
                      onTap: widget.onTap,
                      showSwipeHint: false,
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _cardText(BuildContext context) {
    final Card? card = widget.card;
    if (card == null) {
      return Text(
        widget.isAnswer ? widget.back : widget.front,
        textAlign: TextAlign.start,
        style: widget.isAnswer
            ? FeedTheme.answer(context)
            : FeedTheme.question(context),
      );
    }
    final bool longAnswer = widget.isAnswer && widget.back.length > 160;
    final TextStyle answerStyle = _hasMedia
        ? FeedTheme.imageAnswer(context)
        : (longAnswer
              ? FeedTheme.longText(context)
              : FeedTheme.answer(context));
    final TextStyle questionStyle = _hasMedia
        ? FeedTheme.imageQuestion(context)
        : FeedTheme.question(context);
    final bool occlusion = card.occlusionJson != null;
    return CardContentView(
      card: card,
      side: widget.isAnswer ? widget.back : widget.front,
      revealed: widget.isAnswer,
      faceKey: ValueKey<String>(
        widget.isAnswer ? 'feed-answer-text' : 'feed-question-text',
      ),
      questionStyle: questionStyle,
      answerStyle: answerStyle,
      mediaBytes: widget.mediaBytes,
      mediaMetadata: widget.mediaMetadata,
      onRetryMedia: widget.onRetryMedia,
      includeClozeFront: false,
      showMedia: occlusion,
      imageMaxHeight: math.min(320, MediaQuery.sizeOf(context).height * 0.5),
      imageMaxWidth: MediaQuery.sizeOf(context).width,
    );
  }
}

/// Текст с программной прокруткой и градиентом; жесты остаются у ленты.
///
/// Итерация «Длинные вопросы в ленте»: раньше блок был **непрокручиваемым**
/// (`NeverScrollableScrollPhysics`) — длинный вопрос обрывался градиентом, и
/// прочитать его можно было только в отдельном листе «Читать целиком». Это
/// расходилось с «Классикой», где текст стороны прокручивается на месте
/// (`_CardBody` в `session_card.dart`). Здесь та же архитектура, адаптированная
/// к вертикальной ленте:
///
/// * короткий текст статичен (без полосы прокрутки и пустых областей) — свайп
///   по нему листает ленту как раньше;
/// * длинный текст прокручивается внутри карточки: у края постоянный ползунок
///   и мягкий градиент — видно, что текст продолжается;
/// * жест, начатый на тексте, принадлежит тексту (вложенная прокрутка выигрывает
///   арену); когда текст докручен до края, продолжение жеста листает ленту через
///   [onScrollBeyond] — пользователь не «застревает» в длинном вопросе;
/// * ширина колонки текста постоянна ([FeedTheme.textScrollGutter] резервируется
///   всегда), поэтому появление ползунка не сдвигает строки.
class FeedTextBlock extends StatefulWidget {
  const FeedTextBlock({
    required this.child,
    required this.fadeColor,
    this.onOverflowChanged,
    this.onScrollBeyond,
    this.decorationKeyPrefix,
    super.key,
  });

  final Widget child;
  final Color fadeColor;
  final ValueChanged<bool>? onOverflowChanged;

  /// Жест/колесо продолжены за край текста: `1` — вперёд, `-1` — назад.
  final ValueChanged<int>? onScrollBeyond;

  /// Префикс ключей прокрутки и градиентов (`<prefix>-scroll`).
  final String? decorationKeyPrefix;

  @override
  State<FeedTextBlock> createState() => _FeedTextBlockState();
}

/// Порог жеста за краем текста, после которого листается лента.
const double _kScrollBeyondExtent = 28;

class _FeedTextBlockState extends State<FeedTextBlock> {
  final ScrollController _controller = ScrollController();
  bool _overflow = false;
  bool _scheduled = false;
  bool _atTop = true;
  bool _atEnd = true;
  double _overscroll = 0;
  bool _beyondFired = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
  }

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    _controller.dispose();
    super.dispose();
  }

  ValueKey<String>? _keyOf(String suffix) {
    final String? prefix = widget.decorationKeyPrefix;
    return prefix == null ? null : ValueKey<String>('$prefix-$suffix');
  }

  void _onScroll() {
    if (!mounted || !_controller.hasClients) return;
    final ScrollPosition position = _controller.position;
    final bool atTop = position.pixels <= 4;
    final bool atEnd =
        position.pixels >= position.maxScrollExtent - 4 ||
        position.maxScrollExtent <= 0;
    if (atTop != _atTop || atEnd != _atEnd) {
      setState(() {
        _atTop = atTop;
        _atEnd = atEnd;
      });
    }
  }

  void _check() {
    if (!mounted || !_controller.hasClients) return;
    final ScrollPosition position = _controller.position;
    final bool overflow = position.maxScrollExtent > 1;
    final bool atTop = position.pixels <= 4;
    final bool atEnd =
        position.pixels >= position.maxScrollExtent - 4 ||
        position.maxScrollExtent <= 0;
    if (overflow != _overflow || atTop != _atTop || atEnd != _atEnd) {
      setState(() {
        _overflow = overflow;
        _atTop = atTop;
        _atEnd = atEnd;
      });
    }
    widget.onOverflowChanged?.call(overflow);
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      _check();
    });
  }

  /// Жест/колесо за краем текста: копим перебег и один раз листаем ленту.
  ///
  /// `ClampingScrollPhysics` превращает попытку прокрутить дальше в
  /// `OverscrollNotification`, поэтому сам перехват прокрутке не мешает.
  bool _onScrollNotification(ScrollNotification notification) {
    final ValueChanged<int>? beyond = widget.onScrollBeyond;
    if (beyond == null) return false;
    if (notification is ScrollStartNotification) {
      _overscroll = 0;
      _beyondFired = false;
    } else if (notification is OverscrollNotification) {
      // Инерционный доезд до края (fling без drag) ленту не листает: иначе
      // одно размашистое движение по тексту уводило бы на следующую карточку.
      if (notification.dragDetails == null && notification.velocity != 0) {
        return false;
      }
      if (_beyondFired) return false;
      if (_overscroll != 0 &&
          _overscroll.sign != notification.overscroll.sign) {
        _overscroll = 0;
      }
      _overscroll += notification.overscroll;
      if (_overscroll.abs() < _kScrollBeyondExtent) return false;
      _beyondFired = true;
      beyond(_overscroll > 0 ? 1 : -1);
      _overscroll = 0;
    } else if (notification is ScrollEndNotification) {
      _overscroll = 0;
      _beyondFired = false;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    _schedule();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double fadeHeight = math.min(
          FeedTheme.textFadeMaxHeight,
          constraints.maxHeight * 0.25,
        );
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: Padding(
                // Резерв под ползунок постоянен: ширина текста не меняется,
                // когда он появляется (никакого layout shift).
                padding: const EdgeInsetsDirectional.only(
                  end: FeedTheme.textScrollGutter,
                ),
                child: Scrollbar(
                  controller: _controller,
                  thumbVisibility: _overflow,
                  thickness: 3,
                  radius: const Radius.circular(2),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScrollNotification,
                    child: SingleChildScrollView(
                      key: _keyOf('scroll'),
                      controller: _controller,
                      // Короткий текст не перехватывает жест: свайп по карточке
                      // остаётся свайпом ленты. Длинный прокручивается сам.
                      physics: _overflow
                          ? const ClampingScrollPhysics()
                          : const NeverScrollableScrollPhysics(),
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
            if (_overflow && !_atEnd)
              Positioned(
                left: 0,
                right: FeedTheme.textScrollGutter,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    key: _keyOf('fade-bottom'),
                    // Градиент обрезки не больше четверти области текста:
                    // прежние 64 px забеливали почти весь остаток вопроса.
                    height: fadeHeight,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          widget.fadeColor.withValues(alpha: 0),
                          widget.fadeColor,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (_overflow && !_atTop)
              Positioned(
                left: 0,
                right: FeedTheme.textScrollGutter,
                top: 0,
                child: IgnorePointer(
                  child: Container(
                    key: _keyOf('fade-top'),
                    height: math.min(FeedTheme.textFadeMaxHeight * 0.6, 28),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: <Color>[
                          widget.fadeColor.withValues(alpha: 0),
                          widget.fadeColor,
                        ],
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

class _SideLabel extends StatelessWidget {
  const _SideLabel({required this.isAnswer});

  final bool isAnswer;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Color color = FeedTheme.mintText(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 24,
          height: 2,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 10),
        // GH-01: длинная метка усекается, а не выталкивает «Читать целиком»
        // за пределы строки на 130–150 % системного кегля.
        Flexible(
          child: Text(
            (isAnswer ? l10n.reviewAnswerLabel : l10n.reviewQuestionLabel)
                .toUpperCase(),
            key: ValueKey<String>(
              isAnswer ? 'feed-side-label-answer' : 'feed-side-label-question',
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FeedTheme.label(context, color: color),
          ),
        ),
      ],
    );
  }
}

/// Действие «Читать целиком» (GH-01).
///
/// Живёт в строке заголовка стороны постоянной высоты: появление кнопки не
/// отнимает у текста 44 px и не вызывает скачка раскладки. Подпись усекается
/// на узкой карточке, цель нажатия — 44 px.
class _ReadFullButton extends StatelessWidget {
  const _ReadFullButton({required this.isAnswer, required this.onPressed});

  final bool isAnswer;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return SizedBox(
      key: ValueKey<String>(
        isAnswer ? 'feed-read-full-answer' : 'feed-read-full-question',
      ),
      height: FeedTheme.minTouchTarget,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, FeedTheme.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: onPressed,
        icon: const Icon(Icons.menu_book_outlined, size: 18),
        label: Text(
          l10n.feedReadFullText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: FeedTheme.hint(context, color: FeedTheme.primary(context)),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.isAnswer,
    required this.onTap,
    required this.showSwipeHint,
  });

  final bool isAnswer;
  final VoidCallback onTap;
  final bool showSwipeHint;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String hint;
    if (isAnswer) {
      hint = l10n.feedAnswerNavHint;
    } else if (showSwipeHint) {
      hint = '${l10n.feedFirstSwipeHint} · ${l10n.feedQuestionHint}';
    } else {
      hint = l10n.feedQuestionHint;
    }
    final Color circleColor = isAnswer
        ? FeedTheme.mintFill(context)
        : FeedTheme.primary(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: Text(
            hint,
            key: ValueKey<String>(
              isAnswer ? 'feed-nav-hint' : 'feed-question-hint',
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: FeedTheme.hint(context),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 54,
          height: 54,
          child: Material(
            color: circleColor,
            shape: const CircleBorder(),
            elevation: 0,
            child: IconButton(
              key: ValueKey<String>(
                isAnswer ? 'feed-card-back' : 'feed-card-reveal',
              ),
              tooltip: isAnswer
                  ? l10n.feedBackToQuestion
                  : l10n.reviewRevealAction,
              onPressed: onTap,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 54, height: 54),
              icon: Icon(
                isAnswer ? Icons.arrow_back : Icons.visibility_outlined,
                size: 22,
                color: isAnswer
                    ? FeedTheme.onPrimary(context)
                    : FeedTheme.onPrimary(context),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
