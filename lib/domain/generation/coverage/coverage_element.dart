/// Образовательный элемент раздела и его покрытие карточками (P3).
///
/// В отличие от видов юнитов (`definition` покрыт одним юнитом), здесь учёт
/// идёт по конкретным элементам: три определения — три элемента, и карточка
/// про одно из них не закрывает остальные.
library;

/// Максимальная длина якорной фразы элемента (дословно из текста юнита).
const int kCoverageAnchorLimit = 120;

/// Вид образовательного элемента (wire-значения попадают в `<coverage>`).
enum TargetKind {
  /// Определение понятия.
  definition('definition'),

  /// Формула или закон в математической записи.
  formula('formula'),

  /// Число с единицей измерения.
  numeric('numeric'),

  /// Классификация, перечисление видов.
  classification('classification'),

  /// Связь: влияние, зависимость, следствие.
  relation('relation'),

  /// Порядок действий, императивы, нумерованные шаги.
  procedure('procedure');

  /// Создаёт значение с wire-именем.
  const TargetKind(this.wireName);

  /// Wire-имя в блоке `<coverage>`.
  final String wireName;

  /// Значение по wire-имени; `null` — неизвестный вид.
  static TargetKind? fromWire(String value) {
    for (final TargetKind kind in values) {
      if (kind.wireName == value) return kind;
    }
    return null;
  }
}

/// Статус покрытия элемента карточками.
enum CoverageStatus {
  /// Ни одна карточка не раскрывает элемент (направляет генерацию).
  uncovered,

  /// Карточки раскрыли часть якорных термов (0.3–0.6).
  partial,

  /// Якорные термы раскрыты не менее чем на 0.6.
  covered,
}

/// Legacy-вход P3: раздел материала, из которого берутся элементы.
///
/// Новый код (P3.1/P4) извлекает элементы из смысловых юнитов `Unit`
/// (`plan/unit.dart`); `CoverageUnit` оставлен для прежних тестов и
/// P3-проводки.
final class CoverageUnit {
  /// Создаёт раздел; [title] — заголовок для отсева служебных разделов.
  const CoverageUnit({required this.id, this.title = '', required this.text});

  /// Стабильный id раздела (`sN`/`doc:…#N`).
  final String id;

  /// Заголовок раздела, если известен.
  final String title;

  /// Текст раздела (якоря — дословные подстроки этого текста).
  final String text;
}

/// Конкретный образовательный элемент раздела и его покрытие.
final class CoverageElement {
  /// Создаёт элемент; [anchor] — дословная фраза материала (≤120 символов).
  const CoverageElement({
    required this.id,
    required this.unitId,
    required this.kind,
    required this.anchor,
    this.status = CoverageStatus.uncovered,
    this.cardIds = const <String>[],
  }) : assert(id != '', 'У элемента обязан быть id'),
       assert(unitId != '', 'У элемента обязан быть раздел'),
       assert(anchor != '', 'У элемента обязан быть якорь'),
       assert(
         anchor.length <= kCoverageAnchorLimit,
         'Якорь длиннее $kCoverageAnchorLimit символов',
       );

  /// Стабильный id элемента (`cov:<unitId>#<индекс>`).
  final String id;

  /// id раздела-источника.
  final String unitId;

  /// Вид элемента.
  final TargetKind kind;

  /// Дословная якорная фраза из текста раздела.
  final String anchor;

  /// Текущий статус покрытия.
  final CoverageStatus status;

  /// Карточки, раскрывшие элемент (в порядке принятия).
  final List<String> cardIds;

  /// Копия с новым статусом/списком карточек.
  CoverageElement copyWith({CoverageStatus? status, List<String>? cardIds}) =>
      CoverageElement(
        id: id,
        unitId: unitId,
        kind: kind,
        anchor: anchor,
        status: status ?? this.status,
        cardIds: cardIds ?? this.cardIds,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CoverageElement &&
          other.id == id &&
          other.unitId == unitId &&
          other.kind == kind &&
          other.anchor == anchor &&
          other.status == status &&
          _sameCards(other.cardIds, cardIds);

  @override
  int get hashCode =>
      Object.hash(id, unitId, kind, anchor, status, Object.hashAll(cardIds));

  @override
  String toString() =>
      'CoverageElement($id, ${kind.wireName}, ${status.name}, '
      '${cardIds.length} карт.)';

  static bool _sameCards(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}
