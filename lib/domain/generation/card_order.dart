/// Перемешивание принятых карточек перед предпросмотром и сохранением в колоду.
///
/// Порядок «все карточки юнита 1, затем юнита 2» — след последовательной
/// генерации, а не педагогическое решение: пользователь должен видеть колоду
/// вперемешку. Перемешивание — Фишер–Йетс на инжектированном `Random`:
/// в production seed случайный на прогон, в тестах — фиксированный.
library;

import 'dart:math';

import 'package:cardflow/domain/generation/generated_card.dart';

/// Возвращает перемешанную копию [cards]; исходный список не меняется.
///
/// Карточки не теряются и не дублируются: это перестановка тех же ссылок.
List<GeneratedCard> shuffleCards(List<GeneratedCard> cards, Random random) {
  final List<GeneratedCard> shuffled = List<GeneratedCard>.of(cards);
  for (var index = shuffled.length - 1; index > 0; index--) {
    final int swapWith = random.nextInt(index + 1);
    final GeneratedCard current = shuffled[index];
    shuffled[index] = shuffled[swapWith];
    shuffled[swapWith] = current;
  }
  return List<GeneratedCard>.unmodifiable(shuffled);
}
