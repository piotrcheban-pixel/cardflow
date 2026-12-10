/// P4: упаковка мелких/средних юнитов одного документа в один cards-вызов.
///
/// Цель (S2-R2): число HTTP-вызовов генерации не растёт линейно по юнитам.
/// Один запрос несёт несколько юнитов, а ответ (канонический A8.4, схема **не
/// меняется**) раскладывается по юнитам приложением: маршрутизация идёт тем же
/// предикатом цитаты, что и приёмка ([excerptMatchesUnit]) — карточка физически
/// не может попасть в юнит, в тексте которого её цитаты нет
/// (`crossUnitLeak == 0` по построению).
///
/// Модуль чистый: без Flutter, сети и Flutter-зависимостей. Планировщик —
/// детерминированная функция от порядка юнитов плана; маршрутизатор — от
/// порядка карточек ответа.
library;

import 'package:tezo/domain/generation/acceptance/provenance_stage.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/plan/unit.dart';

/// Сколько карточек максимум в одном упакованном запросе.
///
/// Выводится из лимита вывода `CardsPartGenerator.maxOutputTokensFor`:
/// `(8192 − 512) / 250 = 30`; но модель отвечает блоками на каждый юнит и
/// несёт накладные расходы, поэтому 8 — консервативный предел, при котором
/// `max_tokens` (8 × 250 × 1,2 + 512 = 2 912) заведомо ниже потолка DeepSeek.
const int kPackMaxCards = 8;

/// Сколько юнитов максимум в одном упакованном запросе.
const int kPackMaxUnits = 8;

/// Бюджет материала пака в токенах (`Unit.tokenEstimate`).
///
/// 6 000 токенов ≈ 15 000 символов — как крупный юнит S0; выше начинается
/// рост цены входа и риск обрыва ответа.
const int kPackMaxMaterialTokens = 6000;

/// Минимальный размер пака: из одного юнита пак не нужен — это текущее
/// поведение (без блока `<units>`), байты запроса и число вызовов прежние.
const int kPackMinUnits = 2;

/// Лимиты упаковки (шов стенда/абляции; прод-дефолт — константы модуля).
final class UnitPackLimits {
  /// Создаёт лимиты.
  const UnitPackLimits({
    this.maxCards = kPackMaxCards,
    this.maxUnits = kPackMaxUnits,
    this.maxMaterialTokens = kPackMaxMaterialTokens,
    this.minUnits = kPackMinUnits,
  }) : assert(maxCards >= 1, 'Предел карточек не меньше одной'),
       assert(maxUnits >= 1, 'Предел юнитов не меньше одного'),
       assert(maxMaterialTokens >= 0, 'Бюджет материала не отрицателен'),
       assert(minUnits >= 2, 'Пак начинается с двух юнитов');

  /// Предел карточек (Σ `requested`).
  final int maxCards;

  /// Предел юнитов.
  final int maxUnits;

  /// Бюджет материала пака в токенах.
  final int maxMaterialTokens;

  /// Размер, с которого юнит считается упакованным (без `<units>` — меньше).
  final int minUnits;
}

/// Пак: подряд идущие юниты волны, ушедшие одним запросом.
final class UnitPack {
  /// Создаёт пак; список копируется.
  UnitPack({required List<UnitCardRequest> units, required this.materialTokens})
    : units = List<UnitCardRequest>.unmodifiable(units),
      assert(units.isNotEmpty, 'Пустой пак не нужен');

  /// Запросы юнитов пака в порядке плана.
  final List<UnitCardRequest> units;

  /// Суммарная оценка материала пака в токенах.
  final int materialTokens;

  /// Сколько карточек запрошено у модели за пак (Σ `requested`).
  int get requestedCards {
    var total = 0;
    for (final UnitCardRequest unit in units) {
      total += unit.requested;
    }
    return total;
  }

  /// true — пак из одного юнита (текущее поведение, блока `<units>` нет).
  bool get isSingle => units.length < kPackMinUnits;

  /// Id юнитов пака в порядке плана.
  List<String> get unitIds => <String>[
    for (final UnitCardRequest unit in units) unit.unitId,
  ];

  @override
  String toString() =>
      'UnitPack(${units.length} юнитов, $requestedCards карточек, '
      '$materialTokens токенов)';
}

/// Планирует паки волны.
///
/// Порядок детерминирован порядком [requests] (порядок плана): пак — подряд
/// идущие юниты одного документа с одинаковым `expanded`, без
/// изображений/вложений, пока не исчерпан бюджет карточек, материала или
/// юнитов. Юнит, который нельзя упаковать (свои изображения/вложения,
/// неизвестный план), становится паком из одного — поведение прежнее.
///
/// Вид юнита (`UnitKind`) пак **не** разделяет: блок `<units>` адресует
/// квоты по id, а текст юнита уходит в общий `<materials>` как есть. Жёсткое
/// разделение по виду оставляло S2 почти без паков (виды чередуются), не
/// меняя ни одного правила запроса; стратегии различает `expanded`.
List<UnitPack> planUnitPacks(
  List<UnitCardRequest> requests,
  Map<String, Unit> units, {
  UnitPackLimits limits = const UnitPackLimits(),
  Map<String, List<DocumentImage>> documentImagesByUnit =
      const <String, List<DocumentImage>>{},
  List<GenerationAttachment> attachments = const <GenerationAttachment>[],
}) {
  if (requests.isEmpty) return const <UnitPack>[];

  final List<UnitPack> packs = <UnitPack>[];
  final List<UnitCardRequest> current = <UnitCardRequest>[];
  var currentCards = 0;
  var currentTokens = 0;
  String? currentFileId;
  bool? currentExpanded;

  void flush() {
    if (current.isEmpty) return;
    packs.add(
      UnitPack(
        units: List<UnitCardRequest>.of(current),
        materialTokens: currentTokens,
      ),
    );
    current.clear();
    currentCards = 0;
    currentTokens = 0;
    currentFileId = null;
    currentExpanded = null;
  }

  for (final UnitCardRequest request in requests) {
    final Unit? unit = units[request.unitId];
    if (unit == null || _hasImages(unit, documentImagesByUnit, attachments)) {
      // Юнит нельзя упаковать: сохраняем порядок и изолируем его.
      flush();
      packs.add(UnitPack(units: <UnitCardRequest>[request], materialTokens: 0));
      continue;
    }
    final bool sameGroup =
        current.isNotEmpty &&
        unit.fileId == currentFileId &&
        request.expanded == currentExpanded;
    final bool fits =
        sameGroup &&
        current.length + 1 <= limits.maxUnits &&
        currentCards + request.requested <= limits.maxCards &&
        currentTokens + unit.tokenEstimate <= limits.maxMaterialTokens;
    if (current.isNotEmpty && !fits) flush();
    if (current.isEmpty) {
      currentFileId = unit.fileId;
      currentExpanded = request.expanded;
    }
    current.add(request);
    currentCards += request.requested;
    currentTokens += unit.tokenEstimate;
  }
  flush();
  return List<UnitPack>.unmodifiable(packs);
}

/// true — у юнита есть изображения документа или вложение своего файла.
bool _hasImages(
  Unit unit,
  Map<String, List<DocumentImage>> documentImagesByUnit,
  List<GenerationAttachment> attachments,
) {
  if ((documentImagesByUnit[unit.id] ?? const <DocumentImage>[]).isNotEmpty) {
    return true;
  }
  for (final GenerationAttachment attachment in attachments) {
    if (attachment.fileName == unit.fileName) return true;
  }
  return false;
}

/// Результат маршрутизации карточек пак-ответа по юнитам.
final class PackRoutingResult {
  /// Создаёт результат; словарь карточек копируется.
  PackRoutingResult({
    required Map<String, List<Map<String, Object?>>> cardsByUnit,
    this.unrouted = 0,
    this.orderViolations = 0,
    this.overQuotaDropped = 0,
  }) : cardsByUnit = Map<String, List<Map<String, Object?>>>.unmodifiable(
         <String, List<Map<String, Object?>>>{
           for (final MapEntry<String, List<Map<String, Object?>>> entry
               in cardsByUnit.entries)
             entry.key: List<Map<String, Object?>>.unmodifiable(entry.value),
         },
       );

  /// Карточки по id юнита пака (в порядке ответа модели).
  final Map<String, List<Map<String, Object?>>> cardsByUnit;

  /// Сколько карточек не подтверждается цитатой ни одного юнита пака.
  ///
  /// Такие карточки назначаются текущему юниту монотонного курсора: приёмка
  /// отклонит их (`excerptNotInUnit`), «утечки» не возникает.
  final int unrouted;

  /// Сколько раз модель «вернулась» к предыдущему блоку (курсор вперёд не
  /// нашёл совпадения): карточка назначена первому подходящему юниту.
  final int orderViolations;

  /// Сколько карточек сверх квоты юнита: цикл всё равно отсечёт их по
  /// `acceptedHere >= requested`, счётчик нужен для наблюдаемости потерь.
  final int overQuotaDropped;

  /// Сколько карточек разложено по юнитам.
  int get routedCards {
    var total = 0;
    for (final List<Map<String, Object?>> cards in cardsByUnit.values) {
      total += cards.length;
    }
    return total;
  }
}

/// Раскладывает карточки пак-ответа по юнитам пака.
///
/// Монотонный курсор: карточки идут блоками в порядке плана (так их просил
/// блок `<units>`). Карточка назначается юниту, в тексте которого есть её
/// `source_excerpt` ([excerptMatchesUnit]); при пустой цитате или отсутствии
/// совпадений — текущему юниту курсора (`unrouted`). Так `crossUnitLeak == 0`
/// независимо от того, перепутала ли модель порядок блоков.
PackRoutingResult routePackReply({
  required List<UnitCardRequest> packUnits,
  required Map<String, Unit> units,
  required List<Map<String, Object?>> cards,
}) {
  final Map<String, List<Map<String, Object?>>> cardsByUnit =
      <String, List<Map<String, Object?>>>{
        for (final UnitCardRequest unit in packUnits)
          unit.unitId: <Map<String, Object?>>[],
      };
  if (packUnits.isEmpty) {
    return PackRoutingResult(cardsByUnit: cardsByUnit);
  }
  final Map<String, String> texts = <String, String>{
    for (final UnitCardRequest request in packUnits)
      request.unitId: units[request.unitId]?.text ?? '',
  };
  final Map<String, int> quotas = <String, int>{
    for (final UnitCardRequest request in packUnits)
      request.unitId: request.requested,
  };

  var cursor = 0;
  var unrouted = 0;
  var orderViolations = 0;
  var overQuotaDropped = 0;

  for (final Map<String, Object?> card in cards) {
    final Object? rawExcerpt = card['source_excerpt'];
    final String excerpt = rawExcerpt is String ? rawExcerpt : '';
    final Set<String> candidates = <String>{
      for (final UnitCardRequest request in packUnits)
        if (excerptMatchesUnit(excerpt, texts[request.unitId] ?? ''))
          request.unitId,
    };

    String assigned;
    if (candidates.isEmpty) {
      // Цитата не подтверждается ни одним юнитом пака: отдаём текущему —
      // приёмка корректно отклонит карточку, утечки охвата нет.
      assigned = packUnits[cursor].unitId;
      unrouted++;
    } else if (candidates.contains(packUnits[cursor].unitId)) {
      assigned = packUnits[cursor].unitId;
    } else {
      var forward = -1;
      for (var index = cursor; index < packUnits.length; index++) {
        if (candidates.contains(packUnits[index].unitId)) {
          forward = index;
          break;
        }
      }
      if (forward >= 0) {
        cursor = forward;
        assigned = packUnits[forward].unitId;
      } else {
        // Модель вернулась к блоку, который уже прошли: назначаем первому
        // подходящему по порядку плана и считаем нарушение порядка.
        assigned = packUnits
            .firstWhere(
              (UnitCardRequest request) => candidates.contains(request.unitId),
            )
            .unitId;
        orderViolations++;
      }
    }

    final List<Map<String, Object?>> assignedCards = cardsByUnit[assigned]!;
    assignedCards.add(card);
    if (assignedCards.length > (quotas[assigned] ?? 0)) overQuotaDropped++;
  }

  return PackRoutingResult(
    cardsByUnit: cardsByUnit,
    unrouted: unrouted,
    orderViolations: orderViolations,
    overQuotaDropped: overQuotaDropped,
  );
}
