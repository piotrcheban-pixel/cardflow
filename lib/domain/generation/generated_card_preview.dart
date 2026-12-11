/// Преобразование сгенерированной карточки в доменную [Card].
///
/// Предпросмотр генерации — экран редактирования: он показывает «как будет в
/// карточке», но до импорта доменной карточки не существует. Чтобы предпросмотр
/// и реальные режимы (Классика, Лента, Тренировка, Study) рендерили **одно и
/// то же** одним и тем же кодом, здесь собирается transient-карточка для
/// `CardContentView`/`CardText`: без медиа (картинки предпросмотра живут в
/// `GeneratedCardImage`), без occlusion-холста и без расписания.
///
/// Импорт (`DriftGenerationCardStore`) строит `Card` сам — у него есть id
/// медиа и транзакция; здесь важна только **визуальная** сторона содержимого
/// (текст, LaTeX, cloze), поэтому преобразование остаётся чистым и без БД.
library;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/generated_card.dart';

/// Колода transient-карточки предпросмотра.
///
/// Не совпадает ни с одной реальной колодой: карточка не сохраняется и не
/// должна попасть ни в один запрос по `deckId`.
const String generatedCardPreviewDeckId = 'generation-preview';

/// Собирает доменную карточку для рендера в предпросмотре.
///
/// [front]/[back] — **текущий** текст из редакторов: пользователь правит
/// карточку до импорта, и рендер обязан следовать за правкой. `null` —
/// берётся текст исходной карточки.
///
/// [occlusionJson] намеренно не переносится: предпросмотр показывает текстовые
/// стороны, холст масок рисуется только у сохранённой occlusion-карточки.
Card generatedCardForPreview(
  GeneratedCard card, {
  required String cardId,
  String? front,
  String? back,
  DateTime? now,
}) {
  final DateTime timestamp = now ?? DateTime.fromMillisecondsSinceEpoch(0);
  return Card(
    id: cardId,
    deckId: generatedCardPreviewDeckId,
    front: front ?? card.front,
    back: back ?? card.back,
    cardType: card.cardType,
    state: CardState.newCard,
    createdAt: timestamp,
    updatedAt: timestamp,
    hint: card.hint,
    tags: card.tags,
    sourceExcerpt: card.sourceExcerpt,
  );
}
