import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/components/app_dialogs.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Сторона, с которой открыт читаемый лист ленты (GH-01).
enum FeedReaderSide { question, answer }

/// Читаемый лист длинного текста C+ (ADR-078).
///
/// GH-01: лист показывает **ровно одну сторону**, с которой его открыли.
/// Прежний лист всегда рисовал вопрос подписью и ответ с `revealed: true`,
/// поэтому кнопка «Читать целиком» на вопросе раскрывала ответ. Другая
/// сторона доступна только явным переключением ([FeedReaderSide]).
Future<void> showFeedReader(
  BuildContext context, {
  required String front,
  required String back,
  required FeedReaderSide side,
  Card? card,
  Map<String, Uint8List> mediaBytes = const <String, Uint8List>{},
  Map<String, MediaMetadata> mediaMetadata = const <String, MediaMetadata>{},
  VoidCallback? onRetryMedia,
}) {
  return showAppSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) {
      return _FeedReaderSheet(
        front: front,
        back: back,
        initialSide: side,
        card: card,
        mediaBytes: mediaBytes,
        mediaMetadata: mediaMetadata,
        onRetryMedia: onRetryMedia,
      );
    },
  );
}

class _FeedReaderSheet extends StatefulWidget {
  const _FeedReaderSheet({
    required this.front,
    required this.back,
    required this.initialSide,
    required this.card,
    required this.mediaBytes,
    required this.mediaMetadata,
    required this.onRetryMedia,
  });

  final String front;
  final String back;
  final FeedReaderSide initialSide;
  final Card? card;
  final Map<String, Uint8List> mediaBytes;
  final Map<String, MediaMetadata> mediaMetadata;
  final VoidCallback? onRetryMedia;

  @override
  State<_FeedReaderSheet> createState() => _FeedReaderSheetState();
}

class _FeedReaderSheetState extends State<_FeedReaderSheet> {
  late FeedReaderSide _side = widget.initialSide;

  bool get _isAnswer => _side == FeedReaderSide.answer;

  void _toggle() {
    setState(() {
      _side = _isAnswer ? FeedReaderSide.question : FeedReaderSide.answer;
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Padding(
      key: const ValueKey<String>('feed-reader-content'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppSheetHeader(
            title: l10n.feedFullTextTitle,
            icon: Icons.menu_book_outlined,
            trailing: IconButton(
              key: const ValueKey<String>('feed-reader-toggle'),
              tooltip: _isAnswer
                  ? l10n.feedReaderShowQuestion
                  : l10n.feedReaderShowAnswer,
              onPressed: _toggle,
              icon: Icon(
                _isAnswer ? Icons.help_outline : Icons.check_circle_outline,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _sideContent(context),
        ],
      ),
    );
  }

  Widget _sideContent(BuildContext context) {
    final Card? card = widget.card;
    if (card == null) {
      final String text = _isAnswer ? widget.back : widget.front;
      return Text(text, style: FeedTheme.longText(context));
    }
    return CardContentView(
      card: card,
      side: _isAnswer ? card.back : card.front,
      revealed: _isAnswer,
      faceKey: ValueKey<String>(
        _isAnswer ? 'feed-full-answer' : 'feed-full-question',
      ),
      questionStyle: FeedTheme.longText(context),
      answerStyle: FeedTheme.longText(context),
      mediaBytes: widget.mediaBytes,
      mediaMetadata: widget.mediaMetadata,
      onRetryMedia: widget.onRetryMedia,
      // Ответ cloze не повторяет вопрос: лист показывает одну сторону.
      includeClozeFront: false,
      showAllFormulas: true,
      imageMaxHeight: CardImageBudget.sheet.maxHeight,
      imageMaxWidth: CardImageBudget.sheet.maxWidth,
    );
  }
}
