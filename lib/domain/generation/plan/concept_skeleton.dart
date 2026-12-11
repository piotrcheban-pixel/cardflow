/// Скелет образовательных концептов юнита (W4, S5-P1a).
///
/// Скелет — промежуточный артефакт «план → наливка»: **до** генерации карточек
/// отдельный дешёвый вызов выписывает из материала юнита образовательные
/// концепты (определения, формулы, числа, классификации, связи, процедуры) с
/// дословными якорями. Скелет не заменяет `<coverage>`: скелет отвечает на
/// вопрос «что в материале вообще есть», покрытие — «что уже закрыто
/// карточками».
///
/// Домен не знает провайдера и сети: HTTP/промпт — отдельный адаптер
/// (`lib/api/generation/http_concept_skeleton_caller.dart`), порт —
/// [ConceptSkeletonCaller]. Скелет — подсказка, а не условие генерации,
/// поэтому пустой скелет — нормальный результат, а не ошибка.
library;

import 'package:tezo/domain/generation/coverage/coverage_element.dart';

/// Предел длины текста концепта (символы).
///
/// Якорь обязан быть дословной короткой подстрокой материала: длинная фраза
/// не проверяема и не помещается в строку блока `<skeleton>`.
const int kSkeletonConceptTextLimit = 120;

/// Настройки скелета концептов (W4, S5-P1b).
///
/// Наличие настроек включает W4 в проводке: генератор строит один скелет на
/// юнит и передаёт его подсказкой в наливочные части. `null` настроек —
/// продакшн-дефолт D-032: путь байт-в-байт прежний, скелет-вызовов нет.
final class ConceptSkeletonSettings {
  /// Создаёт настройки; [maxConcepts] — предел концептов в подсказке.
  const ConceptSkeletonSettings({this.maxConcepts = 24})
    : assert(maxConcepts >= 1, 'Предел концептов должен быть не меньше 1');

  /// Сколько концептов юнита попадает в блок `<skeleton>`: 24 — предел
  /// приложения. Промпт просит «от 5 до 30», излишек сверх 24 отбрасывается
  /// при сборке подсказки: больше не помещается в разумный бюджет.
  final int maxConcepts;
}

/// Один образовательный концепт скелета юнита.
final class SkeletonConcept {
  /// Создаёт концепт: [id] — стабильный (`c1`..`cN`), [text] — дословный
  /// якорь из материала (≤ [kSkeletonConceptTextLimit] символов),
  /// [kind] — вид образовательного элемента.
  const SkeletonConcept({
    required this.id,
    required this.text,
    required this.kind,
  });

  /// Стабильный id внутри юнита (`c1`..`cN`, без повторов).
  final String id;

  /// Дословный якорь из текста юнита.
  final String text;

  /// Вид образовательного элемента (wire-имя — [TargetKind.wireName]).
  final TargetKind kind;

  /// Строка блока `<skeleton>`: `- <id> | <kind> | <text>`.
  String get line => '- $id | ${kind.wireName} | $text';

  @override
  String toString() => 'SkeletonConcept($id, ${kind.wireName}, $text)';
}

/// Скелет концептов одного юнита.
///
/// Пустой список — юнит без образовательных элементов либо fail-open вызывателя
/// (битый/оборванный ответ): генерация продолжается без подсказки.
final class ConceptSkeleton {
  /// Создаёт скелет; [concepts] — концепты в порядке появления в материале.
  const ConceptSkeleton({required this.unitId, required this.concepts});

  /// id юнита, для которого построен скелет.
  final String unitId;

  /// Концепты в порядке появления в материале.
  final List<SkeletonConcept> concepts;

  /// Скелет пуст: вызывать генерацию с подсказкой нечего.
  bool get isEmpty => concepts.isEmpty;

  /// Готовые строки `- <id> | <kind> | <text>` через `\n`; `null` при пустом.
  ///
  /// Возвращаются только строки скелета, без тегов `<skeleton>` и без хвоста
  /// задания: обёртку добавляет сборка промпта.
  String? get promptBlock {
    if (concepts.isEmpty) return null;
    return concepts.map((SkeletonConcept concept) => concept.line).join('\n');
  }
}

/// Порт построения скелета концептов юнита.
///
/// Реализация — LLM-вызов (fail-open): при любом сбое возвращается пустой
/// скелет, исключение пробрасывается только при отмене.
abstract interface class ConceptSkeletonCaller {
  /// Строит скелет юнита по тексту [material].
  Future<ConceptSkeleton> buildSkeleton({
    required String unitId,
    required String material,
  });
}
