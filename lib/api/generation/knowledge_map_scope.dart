/// Ограничение карты знаний пожеланиями пользователя (итерация «Строгая
/// фильтрация», ШАГ 1).
///
/// Вторая линия защиты после промпта `gen-map-v2` и предварительного сужения
/// материала: если модель всё равно вернула факты по другим темам, они не
/// попадают в этап Allocation. Сопоставление детерминированное — раздел
/// единицы сверяется с [WishesScope] по заголовку и тексту, без обращения к
/// модели.
///
/// Если ограничение не подтвердилось **ни одной** единицей, карта возвращается
/// пустой: молчаливая подмена темы — ровно тот дефект, из-за которого «только
/// работа №5» давала 44 карточки по всему журналу. Пустой результат отчёт
/// объясняет кодом [kWishesScopeNotFoundCode].
library;

import 'package:cardflow/api/generation/content_model.dart';
import 'package:cardflow/domain/generation/generation_report.dart';
import 'package:cardflow/domain/generation/knowledge_map.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';

/// Сужает карту знаний до единиц, разделы которых соответствуют [scope].
///
/// Без ограничения ([scope] не активен) карта возвращается как есть. Единицы
/// без раздела (`sectionId == null`) при активном ограничении отбрасываются:
/// их принадлежность теме доказать нечем.
KnowledgeMap filterKnowledgeMapByScope({
  required KnowledgeMap map,
  required Document document,
  required WishesScope scope,
}) {
  if (!scope.isActive || map.units.isEmpty) return map;
  final Map<String, bool> cache = <String, bool>{};
  bool matchesSection(String? sectionId) {
    if (sectionId == null) return false;
    return cache.putIfAbsent(sectionId, () {
      final Section? section = document.section(sectionId);
      if (section == null) return false;
      final String text = <String>[
        for (final Block block in document.blocksOfSection(sectionId))
          block.text,
      ].join('\n');
      return scope.matchesSection(title: section.title, text: text);
    });
  }

  final List<KnowledgeUnit> kept = <KnowledgeUnit>[
    for (final KnowledgeUnit unit in map.units)
      if (matchesSection(unit.sectionId)) unit,
  ];
  if (kept.length == map.units.length) return map;
  return KnowledgeMap(documentId: map.documentId, units: kept);
}

/// Причина нулевой карты по ограничению (`null` — карта не пуста или
/// ограничения нет).
///
/// Используется фасадом: код уходит в `understandingFailures`, чтобы
/// предпросмотр сказал «по пожеланиям раздел не найден», а не «материал
/// исчерпан».
String? wishesScopeFailureCode({
  required KnowledgeMap original,
  required KnowledgeMap filtered,
  required WishesScope scope,
}) {
  if (!scope.isActive) return null;
  if (original.units.isEmpty) return null;
  if (filtered.units.isNotEmpty) return null;
  return kWishesScopeNotFoundCode;
}
