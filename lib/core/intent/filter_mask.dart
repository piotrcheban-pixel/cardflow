/// Маска фильтрации концептов (UICE, сессия 4).
///
/// [FilterMask] — единственная точка, где пользовательские ограничения
/// (`allowedContentTypes` / `forbiddenContentTypes` / `suppressTrivialConcepts`)
/// превращаются в фильтр Gold-плана. Coverage-Repair обязан применять маску
/// **до** diff с принятыми карточками, иначе он будет «добирать» концепты,
/// которые пользователь явно запретил (например, числа при «только формулы,
/// без цифр»).
library;

/// Тип образовательного концепта для фильтрации покрытия.
///
/// Соответствует видам элементов `<coverage>` (`CoverageElementKind`):
/// definition, formula, numeric, classification, relation, procedure — плюс
/// служебные типы UICE (мета-вопросы, trivia, код, даты, имена, примеры).
enum ConceptType {
  definition,
  formula,
  numeric,
  classification,
  relation,
  procedure,
  metaQuestion,
  trivia,
  code,
  date,
  name,
  example;

  /// Широкий ли широкий концепт: именно их теряет дешёвая генерация и именно
  /// их точечно добирает Coverage-Repair с reasoning (A6 G1).
  bool get isBroad =>
      this == ConceptType.definition ||
      this == ConceptType.formula ||
      this == ConceptType.classification ||
      this == ConceptType.relation;

  /// Стабильное имя для аудита.
  ///
  /// Не `name`: в этом enum есть значение `name`, и оно перекрывает
  /// расширение `EnumName` внутри тела enum.
  String get wireName => toString().split('.').last;

  /// Разбор wire-имени; неизвестное — `null`.
  static ConceptType? fromWire(Object? value) {
    if (value is! String) return null;
    for (final ConceptType type in ConceptType.values) {
      if (type.name == value) return type;
    }
    return null;
  }
}

/// Ссылка на концепт Gold-плана.
///
/// `id` стабилен в пределах прогона; `text`/`anchor` — дословный фрагмент
/// материала, по которому строится микро-добор.
final class ConceptRef {
  /// Создаёт концепт.
  const ConceptRef({
    required this.id,
    required this.text,
    required this.type,
    this.anchor = '',
    this.segmentIndex,
    this.broad,
  });

  /// Стабильный id (`gold-1`, `S1-03`, `coverage:unit:element`).
  final String id;

  /// Формулировка концепта (что должно быть проверено).
  final String text;

  /// Вид концепта.
  final ConceptType type;

  /// Дословный якорь из материала; пустой — якорь не найден.
  final String anchor;

  /// Номер сегмента (с 1), если концепт привязан к сегменту.
  final int? segmentIndex;

  /// Переопределение «широты»; `null` — по [type].
  final bool? broad;

  /// Широкий ли концепт (по умолчанию — свойство типа).
  bool get isBroad => broad ?? type.isBroad;

  /// Копия с заменой полей.
  ConceptRef copyWith({
    String? id,
    String? text,
    ConceptType? type,
    String? anchor,
    int? segmentIndex,
    bool? broad,
  }) {
    return ConceptRef(
      id: id ?? this.id,
      text: text ?? this.text,
      type: type ?? this.type,
      anchor: anchor ?? this.anchor,
      segmentIndex: segmentIndex ?? this.segmentIndex,
      broad: broad ?? this.broad,
    );
  }

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'text': text,
    'type': type.name,
    'anchor': anchor,
    if (segmentIndex != null) 'segment': segmentIndex,
    'broad': isBroad,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConceptRef &&
          other.id == id &&
          other.text == text &&
          other.type == type &&
          other.anchor == anchor &&
          other.segmentIndex == segmentIndex &&
          other.broad == broad;

  @override
  int get hashCode => Object.hash(id, text, type, anchor, segmentIndex, broad);

  @override
  String toString() => 'ConceptRef($id, ${type.name}, "$text")';
}

/// Маска Gold-плана и Coverage-Repair.
final class FilterMask {
  /// Создаёт маску.
  const FilterMask({
    this.excludedFromGoldPlan = const <ConceptType>{},
    this.excludedFromRepair = const <ConceptType>{},
    this.invertCoverage = false,
  });

  /// Пустая маска: ничего не исключено, покрытие обычное.
  static const FilterMask empty = FilterMask();

  /// Типы, полностью исключённые из Gold-плана (не считаются покрытием и не
  /// добираются).
  final Set<ConceptType> excludedFromGoldPlan;

  /// Типы, остающиеся в Gold-плане для отчётности, но никогда не
  /// добираемые repair-проходом.
  final Set<ConceptType> excludedFromRepair;

  /// Инвертировать приоритет покрытия: ремонт нацелен только на широкие
  /// (сложные) концепты. Включается для «я уже всё знаю, нужны только сложные
  /// моменты»: тривиальные/узкие элементы не добираются.
  final bool invertCoverage;

  /// Пуста ли маска.
  bool get isEmpty =>
      excludedFromGoldPlan.isEmpty &&
      excludedFromRepair.isEmpty &&
      !invertCoverage;

  /// Применяет маску к Gold-плану.
  ///
  /// Обычный режим: возвращает все концепты, чей тип не в
  /// [excludedFromGoldPlan], сохраняя порядок.
  ///
  /// [invertCoverage] не меняет состав Gold-плана (иначе сломалась бы
  /// отчётность), а только приоритет ремонта — см.
  /// `CoverageRepairController.computeDeficit`.
  List<ConceptRef> apply(List<ConceptRef> concepts) {
    if (excludedFromGoldPlan.isEmpty) {
      return List<ConceptRef>.unmodifiable(concepts);
    }
    return List<ConceptRef>.unmodifiable(<ConceptRef>[
      for (final ConceptRef concept in concepts)
        if (!excludedFromGoldPlan.contains(concept.type)) concept,
    ]);
  }

  /// Разрешён ли ремонт концепта этой маской.
  bool allowsRepair(ConceptRef concept) {
    if (excludedFromGoldPlan.contains(concept.type)) return false;
    if (excludedFromRepair.contains(concept.type)) return false;
    if (invertCoverage && !concept.isBroad) return false;
    return true;
  }

  /// Объединение масок: все исключения складываются, инверсия — OR.
  FilterMask union(FilterMask other) {
    return FilterMask(
      excludedFromGoldPlan: <ConceptType>{
        ...excludedFromGoldPlan,
        ...other.excludedFromGoldPlan,
      },
      excludedFromRepair: <ConceptType>{
        ...excludedFromRepair,
        ...other.excludedFromRepair,
      },
      invertCoverage: invertCoverage || other.invertCoverage,
    );
  }

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'excluded_from_gold_plan': <String>[
      for (final ConceptType type in excludedFromGoldPlan) type.name,
    ],
    'excluded_from_repair': <String>[
      for (final ConceptType type in excludedFromRepair) type.name,
    ],
    'invert_coverage': invertCoverage,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FilterMask &&
          other.excludedFromGoldPlan.length == excludedFromGoldPlan.length &&
          other.excludedFromGoldPlan.containsAll(excludedFromGoldPlan) &&
          other.excludedFromRepair.length == excludedFromRepair.length &&
          other.excludedFromRepair.containsAll(excludedFromRepair) &&
          other.invertCoverage == invertCoverage;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(excludedFromGoldPlan),
    Object.hashAllUnordered(excludedFromRepair),
    invertCoverage,
  );

  @override
  String toString() =>
      'FilterMask(gold−: ${excludedFromGoldPlan.map((t) => t.name).join('|')}, '
      'repair−: ${excludedFromRepair.map((t) => t.name).join('|')}, '
      'invert: $invertCoverage)';
}
