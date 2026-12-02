/// LLM-роутер пожеланий: какие смысловые единицы брать в материал.
///
/// Заменяет жёсткий regex-«турникет» (`WishesScope`) как **основной** путь
/// материалов: пожелание вроде «50 карточек по работе 5» без слова «только»
/// раньше не распознавалось и пропускало весь документ. Роутер получает
/// пожелание и компактное оглавление юнитов (id, заголовки, первые символы
/// текста) и возвращает строгий машинный ответ:
/// `resolved` (только эти id), `all` (ограничения нет) или `ambiguous`
/// (нужно уточнение пользователя).
///
/// Домен не знает провайдера и сети: HTTP-адаптер живёт в
/// `lib/api/generation/http_intent_resolver.dart`, в тестах — детерминированный
/// фейк. Regex-парсер остаётся **fallback** на случай недоступности сети:
/// приложение не должно падать без интернета.
library;

import 'package:cardflow/domain/generation/plan/unit.dart';

/// Исход выбора материала по пожеланию.
enum IntentResolutionStatus {
  /// Пожелание указывает конкретные юниты.
  resolved,

  /// Ограничения нет: материал идёт целиком.
  all,

  /// Пожелание не удалось понять однозначно; нужен вопрос пользователю.
  ambiguous,
}

/// Разобранное пожелание.
class IntentResolution {
  IntentResolution._({
    required this.status,
    required List<String> selectedUnitIds,
    required this.explanation,
  }) : selectedUnitIds = List<String>.unmodifiable(selectedUnitIds);

  /// Ограничения нет: берём все юниты материала.
  factory IntentResolution.all({String explanation = ''}) => IntentResolution._(
    status: IntentResolutionStatus.all,
    selectedUnitIds: const <String>[],
    explanation: explanation,
  );

  /// Пожелание указывает конкретные юниты.
  ///
  /// Пустой список запрещён: «resolved без единого id» — нарушение контракта
  /// адаптера, а не «весь документ». Вызывающий слой превращает такой ответ
  /// в [AmbiguousWishesException], чтобы не генерировать весь материал молча.
  factory IntentResolution.resolved({
    required List<String> selectedUnitIds,
    String explanation = '',
  }) {
    if (selectedUnitIds.isEmpty) {
      throw ArgumentError.value(
        selectedUnitIds,
        'selectedUnitIds',
        'resolved требует хотя бы один id юнита',
      );
    }
    return IntentResolution._(
      status: IntentResolutionStatus.resolved,
      selectedUnitIds: selectedUnitIds,
      explanation: explanation,
    );
  }

  /// Пожелание неоднозначно; нужен вопрос пользователю.
  factory IntentResolution.ambiguous({String explanation = ''}) =>
      IntentResolution._(
        status: IntentResolutionStatus.ambiguous,
        selectedUnitIds: const <String>[],
        explanation: explanation,
      );

  /// Исход.
  final IntentResolutionStatus status;

  /// Выбранные юниты (только для [IntentResolutionStatus.resolved]).
  final List<String> selectedUnitIds;

  /// Короткое пояснение модели (диагностика; в UI не показывается).
  final String explanation;

  @override
  String toString() =>
      'IntentResolution(${status.name}, ids: ${selectedUnitIds.length})';
}

/// Порт LLM-роутера.
///
/// Аккаунт провайдера привязывается к реализации при создании (фабрика в
/// `GenerationPPathRunner`), поэтому порт не зависит от `ProviderAccount`.
abstract interface class IntentResolver {
  /// Выбирает юниты по [wishes] из [units].
  ///
  /// [units] — **все** юниты материала (не ограниченные regex-ом), иначе
  /// роутер не увидит разделы, которые пользователь назвал словами без
  /// служебного «только».
  Future<IntentResolution> resolve({
    required String wishes,
    required List<Unit> units,
  });
}
