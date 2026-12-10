/// Стадия приёмки: почти-дубли отклоняются внутри прогона (P1).
///
/// Проблема. Модель отвечает на один и тот же факт разными формулировками
/// («Каким прибором измеряют силу тока?» / «Чем измеряют силу тока в цепи?»).
/// Точный дубль (`content_hash`) такие пары не ловит, критик — только если он
/// включён (заказ ≥ 15 карточек) и только если модель сама назвала причину.
///
/// Здесь дешёвое детерминированное правило: SimHash 64-bit по нормализованному
/// `front` ([NearDuplicateIndex], порог 3 бита из 64). Порог не подгоняется:
/// сценарий приёмки модуля — 10 почти-дублей найдены, 10 разных карточек одной
/// темы — ни одного ложного.
///
/// Отклонённая карточка не занимает слот: квота возвращается, недостачу
/// закрывает добор (`GenerationRoundLoop` видит `CardVerdict.rejected` и
/// продолжает волны). Поэтому индекс хранит **все** прошедшие стадию вопросы —
/// и принятые, и впоследствии отклонённые критиком: новый вопрос на тот же
/// факт тоже не должен попасть в колоду.
library;

import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';
import 'package:tezo/domain/generation/near_duplicate.dart';

/// Пакетная стадия «почти-дубль» поверх выданных в прогоне карточек.
final class NearDuplicateCardStage implements CardBatchAcceptanceStage {
  /// Создаёт стадию.
  ///
  /// [index] — общий на прогон индекс; если не задан, создаётся собственный.
  /// [existingFronts] — карточки целевой колоды: новый вопрос не должен
  /// повторять то, что у пользователя уже есть.
  NearDuplicateCardStage({
    NearDuplicateIndex? index,
    Iterable<String> existingFronts = const <String>[],
  }) : index = index ?? NearDuplicateIndex(existingFronts: existingFronts);

  /// Индекс вопросов прогона (и колоды).
  final NearDuplicateIndex index;

  /// Сколько карточек отклонено по этой причине за прогон.
  int rejected = 0;

  /// Запоминает принятый вопрос (нужно при продолжении прогона из снимка).
  void remember(String front) => index.remember(front);

  @override
  Future<List<CardVerdict>> evaluateBatch(
    List<AcceptanceCard> cards,
    CardBatchContext context,
  ) async {
    final List<CardVerdict> verdicts = <CardVerdict>[];
    for (final AcceptanceCard card in cards) {
      // Проверка и запоминание в одном проходе: вторая одинаковость внутри
      // одного ответа модели тоже дубль, хотя принятых карточек ещё нет.
      if (index.isDuplicate(card.front)) {
        rejected++;
        verdicts.add(const CardVerdict.rejected(CardReasonCode.nearDuplicate));
        continue;
      }
      index.remember(card.front);
      verdicts.add(const CardVerdict.accepted());
    }
    return verdicts;
  }
}
