import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Длительность переворота классической карточки (B+): 320 мс.
const Duration kClassicStudyFlipDuration = Duration(milliseconds: 320);

/// Карточка классического изучения (REDESIGN-08, B+).
///
/// Это отдельный компонент, а не общий [SessionCard]: «Лента» и «Тренировка»
/// сохраняют прежнюю анимацию и геометрию. Здесь карточка — фиксированная
/// сцена без footer: действия живут в нижнем доке. Тень рисуется на внешней
/// обёртке и не исчезает во время поворота; содержимое обеих сторон не
/// пересобирается каждый кадр.
class ClassicStudyCard extends StatefulWidget {
  /// Создаёт карточку.
  const ClassicStudyCard({
    required this.card,
    required this.width,
    required this.height,
    required this.revealed,
    required this.onTap,
    required this.scrollController,
    this.mediaBytes = const <String, Uint8List>{},
    this.mediaMetadata = const <String, MediaMetadata>{},
    this.onRetryMedia,
    this.faceKey = const ValueKey<String>('classic-card-face'),
    this.anchorShortContent = false,
    super.key,
  });

  /// Полная карточка.
  final Card card;

  /// Ширина сцены.
  final double width;

  /// Высота сцены.
  final double height;

  /// Показан ли ответ.
  final bool revealed;

  /// Тап по лицевой стороне.
  final VoidCallback onTap;

  /// Контроллер прокрутки текущей карточки (клавиатура/скролл).
  final ScrollController scrollController;

  /// Байты изображений.
  final Map<String, Uint8List> mediaBytes;

  /// Метаданные изображений.
  final Map<String, MediaMetadata> mediaMetadata;

  /// Повтор чтения изображения.
  final VoidCallback? onRetryMedia;

  /// Ключ лицевой стороны.
  final ValueKey<String> faceKey;

  /// Верхняя привязка короткого содержимого стороны (CF-22).
  ///
  /// Включает только «Классика»: «Тренировка» переиспользует этот же
  /// компонент и сохраняет прежнее оптическое центрирование. Карточки с
  /// изображением (сцена 640) привязка не затрагивает: их композиция
  /// остаётся центрированной. Сцена, нижний док и переворот не меняются.
  final bool anchorShortContent;

  /// Есть ли у карточки изображение хотя бы с одной стороны.
  static bool hasImage(Card card) =>
      card.occlusionJson != null ||
      card.questionMediaIds.isNotEmpty ||
      card.answerMediaIds.isNotEmpty;

  @override
  State<ClassicStudyCard> createState() => _ClassicStudyCardState();
}

class _ClassicStudyCardState extends State<ClassicStudyCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flip;
  late bool _showBack;

  /// Нужно ли прижать короткое содержимое стороны к верху.
  ///
  /// Карточки с изображением любого рода исключены: их высота и раскладка
  /// картинки — часть утверждённой 640-композиции.
  bool get _anchorShortContent =>
      widget.anchorShortContent && !ClassicStudyCard.hasImage(widget.card);

  @override
  void initState() {
    super.initState();
    _showBack = widget.revealed;
    _flip = AnimationController(
      vsync: this,
      duration: kClassicStudyFlipDuration,
      value: widget.revealed ? 1 : 0,
    )..addListener(_onFlipTick);
  }

  @override
  void didUpdateWidget(ClassicStudyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revealed != widget.revealed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.scrollController.hasClients) return;
        widget.scrollController.jumpTo(0);
      });
    }
    if (oldWidget.revealed == widget.revealed) return;
    if (AppMotion.reduce(context)) {
      _flip.value = widget.revealed ? 1 : 0;
      _showBack = widget.revealed;
      return;
    }
    if (!widget.revealed) {
      _flip.reverse();
      return;
    }
    _flip.forward(from: 0);
  }

  void _onFlipTick() {
    final bool shouldShowBack = _flip.value >= 0.5;
    if (shouldShowBack != _showBack) {
      setState(() => _showBack = shouldShowBack);
    }
  }

  @override
  void dispose() {
    _flip
      ..removeListener(_onFlipTick)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius = BorderRadius.circular(
      ClassicStudyTheme.cardRadius,
    );
    final Widget face = _showBack
        ? _buildAnswer(context)
        : _buildQuestion(context);
    return SizedBox(
      key: const ValueKey<String>('review-card'),
      width: widget.width,
      height: widget.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: ClassicStudyTheme.shadow(context),
        ),
        child: Material(
          color: ClassicStudyTheme.surface(context),
          elevation: 0,
          clipBehavior: Clip.antiAlias,
          borderRadius: radius,
          child: MouseRegion(
            cursor: widget.revealed
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.revealed ? null : widget.onTap,
              child: AnimatedBuilder(
                animation: _flip,
                child: RepaintBoundary(child: face),
                builder: (BuildContext context, Widget? child) {
                  final double angle =
                      math.pi * _flip.value + (_showBack ? math.pi : 0);
                  final Matrix4 transform = Matrix4.identity()
                    ..setEntry(3, 2, 0.0015)
                    ..rotateY(angle);
                  final double opacity = _showBack
                      ? ((_flip.value - 0.5) / 0.15).clamp(0.0, 1.0)
                      : (1 - ((_flip.value - 0.35) / 0.15)).clamp(0.0, 1.0);
                  return Transform(
                    alignment: Alignment.center,
                    transform: transform,
                    child: Opacity(opacity: opacity, child: child),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuestion(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double imageMax = ClassicStudyTheme.imageMaxHeight(widget.height);
    final String? firstImageId = widget.card.questionMediaIds.isEmpty
        ? null
        : widget.card.questionMediaIds.first;
    final Uint8List? firstImage = firstImageId == null
        ? null
        : widget.mediaBytes[firstImageId];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SideLabel(
          label: l10n.reviewQuestionLabel.toUpperCase(),
          color: ClassicStudyTheme.muted(context),
          trailing: firstImage != null
              ? IconButton(
                  key: const ValueKey<String>('classic-question-image-open'),
                  tooltip: l10n.reviewOpenImage,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.fullscreen, size: AppSizes.navIcon),
                  color: ClassicStudyTheme.muted(context),
                  onPressed: () => showCardImageFullscreen(
                    context,
                    bytes: firstImage,
                    kind:
                        widget.mediaMetadata[firstImageId]?.kind ??
                        GeneratedCardImageKind.photo,
                    metadata: widget.mediaMetadata[firstImageId],
                  ),
                )
              : null,
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xxs,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: ClassicScrollBody(
              controller: widget.scrollController,
              fadeColor: ClassicStudyTheme.surface(context),
              centerContent: !_anchorShortContent,
              shortContentTopInset: _anchorShortContent
                  ? ClassicStudyTheme.shortContentTopInset
                  : 0,
              child: CardContentView(
                card: widget.card,
                side: widget.card.front,
                revealed: false,
                faceKey: widget.faceKey,
                mediaBytes: widget.mediaBytes,
                mediaMetadata: widget.mediaMetadata,
                onRetryMedia: widget.onRetryMedia,
                // Тап по изображению раскрывает ответ, а не открывает зум:
                // иначе на карточке с картинкой нельзя было бы перевернуть.
                // Кнопка в надзаголовке открывает полноэкранный просмотр.
                onImageTap: widget.onTap,
                questionStyle: AppTypography.studyQuestion(
                  context,
                  color: ClassicStudyTheme.ink(context),
                ),
                imageMaxHeight: imageMax,
                imageMaxWidth: math.max(0, widget.width - AppSpacing.xxl),
                mediaAfterText: false,
                textAlign: TextAlign.start,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAnswer(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double imageMax = ClassicStudyTheme.imageMaxHeight(widget.height);
    final bool occlusion = widget.card.occlusionJson != null;
    final bool showQuestionThumb =
        !occlusion &&
        widget.card.questionMediaIds.isNotEmpty &&
        !widget.card.questionMediaIds.any(widget.card.answerMediaIds.contains);
    final String? thumbId = showQuestionThumb
        ? widget.card.questionMediaIds.first
        : null;
    final Uint8List? thumbBytes = thumbId == null
        ? null
        : widget.mediaBytes[thumbId];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SideLabel(
          label: l10n.reviewAnswerLabel.toUpperCase(),
          color: ClassicStudyTheme.mint(context),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: ClassicScrollBody(
              controller: widget.scrollController,
              fadeColor: ClassicStudyTheme.surface(context),
              centerContent: !_anchorShortContent,
              shortContentTopInset: _anchorShortContent
                  ? ClassicStudyTheme.shortContentTopInset
                  : 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (widget.card.front.isNotEmpty)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: CardContentView(
                            card: widget.card,
                            side: widget.card.front,
                            revealed: true,
                            faceKey: const ValueKey<String>(
                              'classic-recap-face',
                            ),
                            mediaBytes: widget.mediaBytes,
                            mediaMetadata: widget.mediaMetadata,
                            onRetryMedia: widget.onRetryMedia,
                            showMedia: false,
                            showAllFormulas: true,
                            questionStyle: AppTypography.studyEcho(
                              context,
                              color: ClassicStudyTheme.muted(context),
                            ),
                            textAlign: TextAlign.start,
                          ),
                        ),
                        if (thumbId != null && thumbBytes != null) ...<Widget>[
                          const SizedBox(width: AppSpacing.sm),
                          _QuestionThumb(
                            key: ValueKey<String>(
                              'classic-question-thumb-$thumbId',
                            ),
                            id: thumbId,
                            bytes: thumbBytes,
                            metadata: widget.mediaMetadata[thumbId],
                          ),
                        ],
                      ],
                    ),
                  if (widget.card.front.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Container(
                        height: 1,
                        color: ClassicStudyTheme.divider(context),
                      ),
                    ),
                  CardContentView(
                    card: widget.card,
                    side: widget.card.back,
                    revealed: true,
                    faceKey: const ValueKey<String>('classic-answer-face'),
                    mediaBytes: widget.mediaBytes,
                    mediaMetadata: widget.mediaMetadata,
                    onRetryMedia: widget.onRetryMedia,
                    showAllFormulas: true,
                    includeClozeFront: false,
                    answerStyle: AppTypography.studyAnswer(
                      context,
                      color: ClassicStudyTheme.ink(context),
                    ),
                    imageMaxHeight: imageMax,
                    imageMaxWidth: math.max(0, widget.width - AppSpacing.xxl),
                    mediaAfterText: true,
                    textAlign: TextAlign.start,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SideLabel extends StatelessWidget {
  const _SideLabel({required this.label, required this.color, this.trailing});

  final String label;
  final Color color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg - 6,
        AppSpacing.sm,
        0,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: AppTypography.studyLabel(context, color: color),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _QuestionThumb extends StatelessWidget {
  const _QuestionThumb({
    required this.id,
    required this.bytes,
    required this.metadata,
    super.key,
  });

  final String id;
  final Uint8List bytes;
  final MediaMetadata? metadata;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    return Semantics(
      image: true,
      button: true,
      label: l10n.cardImageSemantics,
      child: Material(
        color: ClassicStudyTheme.canvas(context),
        borderRadius: BorderRadius.circular(AppRadii.input),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showCardImageFullscreen(
            context,
            bytes: bytes,
            kind: metadata?.kind ?? GeneratedCardImageKind.photo,
            metadata: metadata,
          ),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              border: Border.all(color: ClassicStudyTheme.divider(context)),
              borderRadius: BorderRadius.circular(AppRadii.input),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.memory(
              bytes,
              fit: BoxFit.cover,
              cacheWidth: (48 * dpr).ceil(),
              gaplessPlayback: true,
              frameBuilder:
                  (
                    BuildContext context,
                    Widget child,
                    int? frame,
                    bool wasSynchronouslyLoaded,
                  ) {
                    if (wasSynchronouslyLoaded || frame != null) return child;
                    return Icon(
                      Icons.photo_outlined,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    );
                  },
              errorBuilder:
                  (BuildContext context, Object error, StackTrace? stack) =>
                      Icon(
                        Icons.broken_image_outlined,
                        size: 20,
                        color: theme.colorScheme.error,
                      ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Прокручиваемое тело стороны: прокрутка только при реальном переполнении.
///
/// Скроллбар и градиент появляются лишь тогда, когда `maxScrollExtent > 0`;
/// обычная карточка не показывает ложную подсказку. `centerContent` сохраняет
/// оптическое центрирование короткого вопроса/ответа, а
/// [shortContentTopInset] включает верхнюю привязку короткого содержимого
/// (CF-22) — используется только «Классикой».
class ClassicScrollBody extends StatefulWidget {
  /// Создаёт тело.
  const ClassicScrollBody({
    required this.controller,
    required this.child,
    required this.fadeColor,
    this.centerContent = false,
    this.shortContentTopInset = 0,
    super.key,
  });

  /// Контроллер прокрутки.
  final ScrollController controller;

  /// Содержимое.
  final Widget child;

  /// Цвет фона для нижнего fade.
  final Color fadeColor;

  /// Центрировать короткий контент.
  final bool centerContent;

  /// Максимальный верхний отступ короткого содержимого (CF-22).
  ///
  /// `0` — прежнее поведение. Больше нуля — содержимое, которое оставляет в
  /// области прокрутки не меньше двух таких отступов свободного места,
  /// начинается от верхнего края. Переполнение и почти полная область
  /// сохраняют прежнюю геометрию: верхний сдвиг плавно возвращается к нулю,
  /// поэтому между вопросами разной длины нет скачка.
  final double shortContentTopInset;

  @override
  State<ClassicScrollBody> createState() => _ClassicScrollBodyState();
}

class _ClassicScrollBodyState extends State<ClassicScrollBody> {
  bool _scrollable = false;
  bool _atEnd = true;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(ClassicScrollBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
    _scheduleMeasure();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _scheduleMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measure();
    });
  }

  void _onScroll() {
    if (!mounted || !widget.controller.hasClients) return;
    _measure();
  }

  void _measure() {
    if (!widget.controller.hasClients) return;
    final ScrollPosition position = widget.controller.position;
    final bool scrollable = position.maxScrollExtent > 0.5;
    final bool atEnd =
        !position.hasContentDimensions ||
        position.pixels >= position.maxScrollExtent - 1;
    if (scrollable == _scrollable && atEnd == _atEnd) return;
    setState(() {
      _scrollable = scrollable;
      _atEnd = atEnd;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return NotificationListener<ScrollMetricsNotification>(
          onNotification: (ScrollMetricsNotification notification) {
            _scheduleMeasure();
            return false;
          },
          child: Stack(
            children: <Widget>[
              Scrollbar(
                controller: widget.controller,
                thumbVisibility: _scrollable,
                thickness: 3,
                radius: const Radius.circular(99),
                child: SingleChildScrollView(
                  controller: widget.controller,
                  physics: const ClampingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight.isFinite
                          ? constraints.maxHeight
                          : 0,
                    ),
                    child: widget.shortContentTopInset > 0
                        ? _ShortContentAnchor(
                            maxTopInset: widget.shortContentTopInset,
                            child: widget.child,
                          )
                        : widget.centerContent
                        ? Center(child: widget.child)
                        : widget.child,
                  ),
                ),
              ),
              if (_scrollable && !_atEnd)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(
                      height: 48,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: <Color>[
                            widget.fadeColor,
                            widget.fadeColor.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Верхняя привязка короткого содержимого стороны (CF-22).
///
/// Раскладка решается в один проход: сначала измеряется фактическая высота
/// потомка, затем он ставится сверху с отступом. Нет post-frame замера и
/// перепрыгивания из центра в верх, поэтому первый кадр уже показывает
/// итоговое положение.
class _ShortContentAnchor extends SingleChildRenderObjectWidget {
  const _ShortContentAnchor({
    required this.maxTopInset,
    required Widget super.child,
  });

  /// Максимальный верхний отступ короткого содержимого.
  final double maxTopInset;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderShortContentAnchor(maxTopInset);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderShortContentAnchor renderObject,
  ) {
    renderObject.maxTopInset = maxTopInset;
  }
}

/// Ставит содержимое у верхнего края, если оно короткое.
///
/// Верхний сдвиг: [maxTopInset] при запасе ≥ `2 × maxTopInset`, `запас / 2`
/// при меньшем запасе (это ровно прежнее оптическое центрирование) и `0` при
/// переполнении. Зависимость непрерывна по высоте содержимого: соседние
/// вопросы разной длины не «прыгают», а почти полная область остаётся
/// пиксельно прежней. Ширина центрируется как раньше.
class _RenderShortContentAnchor extends RenderShiftedBox {
  _RenderShortContentAnchor(this._maxTopInset) : super(null);

  /// Максимальный верхний отступ.
  double get maxTopInset => _maxTopInset;
  double _maxTopInset;

  set maxTopInset(double value) {
    if (value == _maxTopInset) return;
    _maxTopInset = value;
    markNeedsLayout();
  }

  /// Верхний сдвиг содержимого для свободного места [slack].
  double topInsetFor(double slack) {
    if (slack <= 0) return 0;
    if (slack >= _maxTopInset * 2) return _maxTopInset;
    return slack / 2;
  }

  @override
  void performLayout() {
    final RenderBox child = this.child!;
    child.layout(constraints.loosen(), parentUsesSize: true);
    final double width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : child.size.width;
    size = constraints.constrain(
      Size(width, math.max(child.size.height, constraints.minHeight)),
    );
    final BoxParentData childParentData = child.parentData! as BoxParentData;
    childParentData.offset = Offset(
      (size.width - child.size.width) / 2,
      topInsetFor(math.max(0, size.height - child.size.height)),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final RenderBox? child = this.child;
    if (child == null) return constraints.smallest;
    final Size childSize = child.getDryLayout(constraints.loosen());
    final double width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : childSize.width;
    return constraints.constrain(
      Size(width, math.max(childSize.height, constraints.minHeight)),
    );
  }
}
