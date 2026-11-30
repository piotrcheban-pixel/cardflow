/// P1: смысловая единица плана генерации.
///
/// [Unit] — не транспортный чанк и не раздел парсера: это законченный кусок
/// материала с заголовком, страницами и видом. Планировщик квот (P2) считает
/// карточки по юнитам, а сборщик промпта получает **только выбранные юниты** и
/// не имеет доступа к документу целиком.
///
/// Виды и вес:
/// * `theory`, `task`, `formula`, `table` — содержательный материал; масса
///   зависит от объёма и плотности маркеров;
/// * `questions` — контрольные вопросы, вопросы для самопроверки и задачи:
///   ценный материал, масса всегда > 0;
/// * `procedure` — порядок выполнения работы и техника безопасности: масса 0,3;
/// * `service` — навигация и организация (титул, оглавление): масса 0, квоту
///   не получает.
library;

import 'dart:math' as math;

/// Вид смысловой единицы.
enum UnitKind {
  /// Теория: определения, описания, пояснения.
  theory,

  /// Задача/задание с условием.
  task,

  /// Формула или закон.
  formula,

  /// Таблица с данными.
  table,

  /// Контрольные вопросы, вопросы для самопроверки, вопросы к работе.
  questions,

  /// Порядок выполнения работы, техника безопасности.
  procedure,

  /// Навигация и организация: титул, оглавление.
  service,
}

/// Нижняя граница плотности маркеров.
const double kUnitDensityMin = 0.6;

/// Верхняя граница плотности маркеров.
const double kUnitDensityMax = 2.0;

/// Шаг плотности на один маркер сверх двух на 1000 символов.
const double kUnitDensityStep = 0.2;

/// Опорное число маркеров на 1000 символов: при нём плотность равна 1.
const double kUnitDensityBaseline = 2.0;

/// Масса процедурного юнита (порядок выполнения, техника безопасности).
const double kProcedureMass = 0.3;

/// Смысловая единица плана.
class Unit {
  /// Создаёт юнит; списки копируются и становятся неизменяемыми.
  Unit({
    required this.id,
    required this.fileId,
    required this.fileName,
    required List<String> headingPath,
    required this.pageFrom,
    required this.pageTo,
    required this.charStart,
    required this.charEnd,
    required this.tokenEstimate,
    required this.mass,
    required this.kind,
    required this.text,
  }) : headingPath = List<String>.unmodifiable(headingPath),
       assert(id != '', 'У юнита обязан быть id'),
       assert(fileId != '', 'У юнита обязан быть файл'),
       assert(charStart >= 0, 'Начало диапазона не может быть отрицательным'),
       assert(charEnd >= charStart, 'Конец диапазона не раньше начала'),
       assert(tokenEstimate >= 0, 'Оценка токенов не может быть отрицательной'),
       assert(mass >= 0, 'Масса не может быть отрицательной'),
       assert(text.trim().isNotEmpty, 'Юнит не может быть пустым');

  /// Стабильный id: хэш `(fileId, headingPath, ordinal)`.
  final String id;

  /// Идентификатор файла (имя исходного файла).
  final String fileId;

  /// Имя файла для промпта и `source_file`.
  final String fileName;

  /// Путь заголовков: работа → глава → смысловой подраздел.
  final List<String> headingPath;

  /// Первая страница юнита (`null` — формат без страниц).
  final int? pageFrom;

  /// Последняя страница юнита (`null` — формат без страниц).
  final int? pageTo;

  /// Смещение начала юнита в тексте документа.
  final int charStart;

  /// Смещение конца юнита в тексте документа (исключительно).
  final int charEnd;

  /// Оценка объёма юнита в токенах.
  final int tokenEstimate;

  /// Вес юнита в распределении квот (P2).
  final double mass;

  /// Вид юнита.
  final UnitKind kind;

  /// Текст юнита — единственный источник материала для промпта.
  final String text;

  /// Заголовок юнита: последний элемент пути или имя файла.
  String get title => headingPath.isEmpty ? fileName : headingPath.last;

  /// Полезные символы (без ведущих/хвостовых пробелов).
  int get usableChars => text.trim().length;

  /// true — юнит не получает квоту (служебный).
  bool get isService => kind == UnitKind.service || mass <= 0;

  /// true — юнит содержит ценные вопросы/задачи.
  bool get isQuestions => kind == UnitKind.questions;

  @override
  String toString() =>
      'Unit(${kind.name}, $id, ${headingPath.join(' · ')}, '
      'mass: $mass, $usableChars симв.)';
}

/// Стабильный id юнита, не зависящий от порядка вызовов и изолятов.
///
/// FNV-1a 64-bit, но с 63-битной маской, чтобы значение всегда было
/// неотрицательным. `Object.hashCode` не подходит: он не обязан быть
/// одинаковым между запусками и изолятами.
String stableUnitId({
  required String fileId,
  required List<String> headingPath,
  required int ordinal,
}) {
  final String input =
      '$fileId\u0000${headingPath.join('\u0000')}\u0000$ordinal';
  var hash = 0xcbf29ce484222325;
  for (final int code in input.runes) {
    hash ^= code;
    hash = (hash * 0x100000001b3) & 0x7FFFFFFFFFFFFFFF;
  }
  return 'unit:${hash.toRadixString(16).padLeft(15, '0')}';
}

/// Метрики юнита: маркеры, плотность и масса.
///
/// Одна формула на P1 (масса) и P2 (оценка ёмкости): иначе планировщик и
/// классификатор считали бы один и тот же текст по-разному.
class UnitMetrics {
  const UnitMetrics._();

  /// Формулы `$…$` и `$$…$$`.
  static final RegExp _formula = RegExp(r'\$\$?[^$]+\$\$?');

  /// Определения: «— это», «называется», «представляет собой», «понимают».
  static final RegExp _definition = RegExp(
    r'(?:—\s*это|–\s*это|называется|называют|представляет собой|понимают|'
    r'определяется как)',
    caseSensitive: false,
    unicode: true,
  );

  /// Числа с единицами измерения.
  static final RegExp _numberWithUnit = RegExp(
    r'\d+(?:[.,]\d+)?\s*'
    r'(?:В|А|Ом|Вт|Гц|кг|см|мм|км|м|с|мин|ч|%|°|Н|Дж|Па|Ф|Гн|Вб|Тл|'
    r'кВ|мА|кОм|МОм|вольт\w*|ампер\w*|ом\w*|ватт\w*)\b',
    caseSensitive: false,
    unicode: true,
  );

  /// Перечисления: «1.», «1)», «а)», «— …», «• …».
  static final RegExp _enumeration = RegExp(
    r'^\s*(?:\d{1,2}[.)]|[а-я][)]|[-–—•])\s+\S',
    caseSensitive: false,
    multiLine: true,
    unicode: true,
  );

  /// Императивные шаги: «Соберите», «Включите», «Измерьте», …
  static final RegExp _imperative = RegExp(
    r'^\s*(?:соберите|включите|установите|измерьте|запишите|рассчитайте|'
    r'постройте|определите|проведите|снимите|составьте|выполните|проверьте|'
    r'нажмите|выберите|заполните|сделайте|подготовьте|ознакомьтесь|изучите|'
    r'исследуйте|перечислите|назовите|объясните|докажите|начертите)\b',
    caseSensitive: false,
    multiLine: true,
    unicode: true,
  );

  /// Число маркеров в тексте.
  static int markerCount(String text) {
    if (text.isEmpty) return 0;
    return _formula.allMatches(text).length +
        _definition.allMatches(text).length +
        _numberWithUnit.allMatches(text).length +
        _enumeration.allMatches(text).length +
        _imperative.allMatches(text).length;
  }

  /// Маркеров на 1000 полезных символов.
  static double markersPer1000(String text) {
    final int chars = text.trim().length;
    if (chars == 0) return 0;
    return markerCount(text) * 1000 / chars;
  }

  /// Плотность `d = clamp(1 + 0.2·(маркеры/1000 − 2), 0.6, 2.0)`.
  static double density(String text) {
    final double per1000 = markersPer1000(text);
    final double value =
        1 + kUnitDensityStep * (per1000 - kUnitDensityBaseline);
    return value.clamp(kUnitDensityMin, kUnitDensityMax).toDouble();
  }

  /// Масса юнита по виду и тексту.
  static double massFor(UnitKind kind, String text) {
    final int chars = text.trim().length;
    if (chars == 0) return 0;
    return switch (kind) {
      UnitKind.service => 0,
      UnitKind.procedure => kProcedureMass,
      // Вопросы — ценный материал: даже короткий блок получает массу > 0.
      UnitKind.questions => math.max(1, chars / 1000),
      UnitKind.theory ||
      UnitKind.task ||
      UnitKind.formula ||
      UnitKind.table => math.max(0.1, chars / 1000 * density(text)),
    };
  }
}
