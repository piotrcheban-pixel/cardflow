/// Детектор «ответ уже в вопросе» (P5).
///
/// Жалоба владельца: модель кладёт ответ (или его ключевые слова) в `front`;
/// карточка проверяет вопрос, в котором ответ уже виден. Это не то же самое,
/// что существующая проверка `answerInQuestion` (`CardValidator`): та ловит
/// только **полное** вхождение `back` во `front`, и длинный ответ с
/// переставленными словами её обходит.
///
/// Правило P5: считаются ключевые термы `back` — слова длиной не меньше
/// [kAnswerInFrontMinTermLength] вне стоп-листа; если их доля во `front`
/// достигает [kAnswerInFrontOverlapThreshold], карточка отклоняется.
library;

import 'package:cardflow/domain/generation/text/normalize.dart';

/// Минимальная длина слова `back`, которое считается ключевым термом.
///
/// 4 отсекает «ток», «оси», «фаз» и прочие короткие слова: они слишком часто
/// встречаются в вопросе случайно и давали бы ложные срабатывания.
const int kAnswerInFrontMinTermLength = 4;

/// Доля ключевых термов `back`, при которой ответ считается видимым во `front`.
///
/// 0,6 зафиксирован до замера на `dev`-части ручного корпуса (P5); на `test`
/// порог не настраивается. Комментарий важен: это предзарегистрированное
/// правило, а не число, подобранное под удобный результат.
const double kAnswerInFrontOverlapThreshold = 0.6;

/// Доля ключевых термов `back`, найденных во `front` (0..1).
///
/// Пустой набор ключевых термов — 0: у короткого/служебного ответа нет
/// признаков, по которым можно утверждать, что ответ раскрыт.
double answerInFrontOverlap({required String front, required String back}) {
  final List<String> backTerms = normalizeTerms(
    back,
    minWordLength: kAnswerInFrontMinTermLength,
  );
  if (backTerms.isEmpty) return 0;
  final Set<String> frontTerms = normalizeTerms(front).toSet();
  var hits = 0;
  for (final String term in backTerms) {
    if (frontTerms.contains(term)) hits++;
  }
  return hits / backTerms.length;
}

/// true — ключевые термы `back` видны во `front` не меньше чем на порог.
///
/// `cloze` не проверяется (A8.4: ответ — пропуск в самом вопросе, это норма).
bool detectAnswerInFront({
  required String front,
  required String back,
  String? cardType,
}) {
  if (cardType == 'cloze') return false;
  return answerInFrontOverlap(front: front, back: back) >=
      kAnswerInFrontOverlapThreshold;
}
