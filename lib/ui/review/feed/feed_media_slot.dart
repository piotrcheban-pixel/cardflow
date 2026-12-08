import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Медиа-слот C+: большая картинка (52–74 % сцены), contain, сетка 2 × 2.
///
/// Тап по картинке раскрывает/скрывает ответ (Q1). Отдельная кнопка
/// [FeedTheme.minTouchTarget] × [FeedTheme.minTouchTarget] открывает
/// полноэкранный просмотр и не вызывает переворот.
class FeedMediaSlot extends StatelessWidget {
  /// Создаёт слот.
  const FeedMediaSlot({
    required this.card,
    required this.questionSide,
    required this.mediaBytes,
    required this.mediaMetadata,
    required this.onToggle,
    this.onRetryMedia,
    this.expandKey,
    super.key,
  });

  /// Карточка.
  final Card card;

  /// Сторона: вопрос (`true`) или ответ.
  final bool questionSide;

  /// Байты по `media.id`.
  final Map<String, Uint8List> mediaBytes;

  /// Метаданные по `media.id`.
  final Map<String, MediaMetadata> mediaMetadata;

  /// Тап по изображению — раскрыть/скрыть ответ.
  final VoidCallback onToggle;

  /// Повтор чтения медиа после ошибки.
  final VoidCallback? onRetryMedia;

  /// Ключ кнопки зума (сторона-специфичный: обе стороны живут в дереве).
  final Key? expandKey;

  List<String> get _ids =>
      questionSide ? card.questionMediaIds : card.answerMediaIds;

  @override
  Widget build(BuildContext context) {
    final List<String> ids = _ids;
    if (ids.isEmpty) return const SizedBox.shrink();
    final AppLocalizations l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 320;
        final double height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 320;
        final Uint8List? firstBytes = mediaBytes[ids.first];
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: ids.length == 1
                  ? _single(context, ids.first, width, height)
                  : _grid(context, ids, width, height),
            ),
            if (firstBytes != null && firstBytes.isNotEmpty)
              Positioned(
                top: 8,
                right: 8,
                child: _ExpandButton(
                  bytes: firstBytes,
                  metadata: mediaMetadata[ids.first],
                  tooltip: l10n.feedExpandImage,
                  buttonKey: expandKey,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _single(BuildContext context, String id, double width, double height) {
    final Uint8List? bytes = mediaBytes[id];
    final MediaMetadata? metadata = mediaMetadata[id];
    return Center(
      child: CardImageView(
        key: ValueKey<String>('card-image-$id'),
        bytes: bytes ?? Uint8List(0),
        kind: metadata?.kind ?? GeneratedCardImageKind.photo,
        metadata: metadata,
        onRetry: onRetryMedia,
        onTap: onToggle,
        maxWidth: width,
        maxHeight: height,
      ),
    );
  }

  Widget _grid(
    BuildContext context,
    List<String> ids,
    double width,
    double height,
  ) {
    final double gap = AppSpacing.xs;
    final double cellW = math.max(1, (width - gap) / 2);
    final double cellH = math.max(1, (height - gap) / 2);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        for (int row = 0; row < 2; row++)
          Padding(
            padding: EdgeInsets.only(bottom: row == 0 ? gap : 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                for (int col = 0; col < 2; col++)
                  if (row * 2 + col < ids.length)
                    Padding(
                      padding: EdgeInsets.only(right: col == 0 ? gap : 0),
                      child: SizedBox(
                        width: cellW,
                        height: cellH,
                        child: Center(
                          child: CardImageView(
                            key: ValueKey<String>(
                              'card-image-${ids[row * 2 + col]}',
                            ),
                            bytes:
                                mediaBytes[ids[row * 2 + col]] ?? Uint8List(0),
                            kind:
                                mediaMetadata[ids[row * 2 + col]]?.kind ??
                                GeneratedCardImageKind.photo,
                            metadata: mediaMetadata[ids[row * 2 + col]],
                            onRetry: onRetryMedia,
                            onTap: onToggle,
                            maxWidth: cellW,
                            maxHeight: cellH,
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ExpandButton extends StatelessWidget {
  const _ExpandButton({
    required this.bytes,
    required this.metadata,
    required this.tooltip,
    this.buttonKey,
  });

  final Uint8List bytes;
  final MediaMetadata? metadata;
  final String tooltip;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final Color surface = FeedTheme.surface(context);
    return SizedBox(
      width: FeedTheme.minTouchTarget,
      height: FeedTheme.minTouchTarget,
      child: Material(
        color: surface.withValues(alpha: 0.92),
        shape: const CircleBorder(),
        elevation: 0,
        child: IconButton(
          key: buttonKey,
          tooltip: tooltip,
          constraints: BoxConstraints.tightFor(
            width: FeedTheme.minTouchTarget,
            height: FeedTheme.minTouchTarget,
          ),
          padding: EdgeInsets.zero,
          onPressed: () => showCardImageFullscreen(
            context,
            bytes: bytes,
            kind: metadata?.kind ?? GeneratedCardImageKind.photo,
            metadata: metadata,
          ),
          icon: const Icon(Icons.zoom_out_map, size: AppSizes.iconSmall),
        ),
      ),
    );
  }
}
