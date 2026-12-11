/// Сборка пользовательского сообщения для модели (`gen-ru-v8`, ADR-040 §7).
///
/// Порядок блоков выбран так, чтобы **неизменный префикс** был одинаковым во
/// всех запросах одного запуска (кэширование префикса у провайдеров):
///
/// ```
/// <materials>…</materials>
/// <images>…</images>
/// <outline>…</outline>          (только если есть)
/// <wishes>…</wishes>
/// <rules>…</rules>              (только если есть)
/// <skeleton>…</skeleton>        (только если есть; W4)
/// ────────── изменяемый хвост ──────────
/// <task>
///   <part>k из n</part>
///   <focus>s1, s2</focus>
///   <cards>N</cards>
///   <context_only>…</context_only>
///   <coverage>…</coverage>
///   <already_created>…</already_created>
/// </task>
/// ```
library;

import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/plan/selected_units.dart';
import 'package:tezo/domain/generation/plan/unit.dart';

/// Собирает сообщение пользователя.
///
/// [materialsText] — материалы части (у файлов уже есть строка `Файл: <имя>`;
/// разделы начинаются с `## [sN] Заголовок`). Пустой блок — одной строкой:
/// это режим «генерация по теме» (ADR-024).
/// [imagesCatalog] — строки `id | файл | подпись | контекст`.
/// [outline] — компактное оглавление (только при дроблении).
/// [partIndexHint]/[partCountHint] — «часть k из n»; `null` — одна часть.
/// [focusSectionIds] — короткие id разделов, по которым делать карточки.
/// [contextOnly] — перекрытие с предыдущей частью (без карточек).
/// [alreadyCreated] — компактный дайджест уже принятых карточек.
/// [coverage] — компактный блок покрытия образовательных элементов.
/// [rulesBlock] — правила прогона (`<rules>`); пусто — блок не выводится.
/// [skeletonBlock] — скелет концептов юнита (W4): готовый блок
/// `<skeleton>…</skeleton>` либо только его строки (`ConceptSkeleton.promptBlock`)
/// — строки без обёртки оборачиваются. `null`/пустая строка — байты промпта не
/// меняются.
/// [limit] — сколько карточек запрошено в этом ответе (`<cards>`).
/// [unitQuotas] — квоты по юнитам общего запроса (`<units>`); пустой список
/// или один юнит — блок не выводится (S1 байт-в-байт).
String buildGenerationUserContent({
  required String materialsText,
  String? wishes,
  required int limit,
  String? imagesCatalog,
  String? outline,
  int? partIndexHint,
  int? partCountHint,
  List<String> focusSectionIds = const <String>[],
  String? contextOnly,
  String? alreadyCreated,
  String? coverage,
  String? rulesBlock,
  String? skeletonBlock,
  List<GenerationUnitQuota> unitQuotas = const <GenerationUnitQuota>[],
}) {
  if (limit < 1) {
    throw ArgumentError.value(limit, 'limit', 'Лимит карточек должен быть ≥ 1');
  }
  final String materials = materialsText.trim();
  final String trimmedWishes = wishes?.trim() ?? '';
  final String catalog = imagesCatalog?.trim() ?? '';
  final String trimmedOutline = outline?.trim() ?? '';

  final StringBuffer buffer = StringBuffer();
  if (materials.isEmpty) {
    buffer.write('<materials></materials>');
  } else {
    buffer
      ..write('<materials>\n')
      ..write(materials)
      ..write('\n</materials>');
  }
  buffer.write('\n<images>');
  if (catalog.isNotEmpty) {
    buffer
      ..write('\n')
      ..write(catalog)
      ..write('\n');
  }
  buffer.write('</images>');
  if (trimmedOutline.isNotEmpty) {
    buffer
      ..write('\n<outline>\n')
      ..write(trimmedOutline)
      ..write('\n</outline>');
  }
  buffer.write('\n<wishes>');
  if (trimmedWishes.isNotEmpty) {
    buffer
      ..write('\n')
      ..write(trimmedWishes)
      ..write('\n');
  }
  buffer.write('</wishes>');
  final String rules = rulesBlock?.trim() ?? '';
  if (rules.isNotEmpty) {
    buffer
      ..write('\n<rules>\n')
      ..write(rules)
      ..write('\n</rules>');
  }
  // W4: скелет концептов — часть стабильного префикса, после `</rules>`
  // (или после `</wishes>`, если правил нет) и до изменяемого хвоста.
  final String skeleton = skeletonBlock?.trim() ?? '';
  if (skeleton.isNotEmpty) {
    buffer.write('\n');
    if (skeleton.startsWith('<skeleton>')) {
      buffer.write(skeleton);
    } else {
      buffer
        ..write('<skeleton>\n')
        ..write(skeleton)
        ..write('\n</skeleton>');
    }
  }
  // Изменяемый хвост: единственное, что различается между запросами.
  buffer.write('\n<task>');
  if (partIndexHint != null && partCountHint != null) {
    buffer
      ..write('\n<part>')
      ..write(partIndexHint)
      ..write(' из ')
      ..write(partCountHint)
      ..write('</part>');
  }
  final String focus = <String>[
    for (final String id in focusSectionIds)
      if (id.trim().isNotEmpty) id.trim(),
  ].join(', ');
  if (focus.isNotEmpty) {
    buffer
      ..write('\n<focus>')
      ..write(focus)
      ..write('</focus>');
  }
  buffer
    ..write('\n<cards>')
    ..write(limit)
    ..write('</cards>');
  final String unitsBlock = renderUnitQuotas(unitQuotas);
  if (unitsBlock.isNotEmpty) {
    buffer
      ..write('\n')
      ..write(unitsBlock);
  }
  final String overlap = contextOnly?.trim() ?? '';
  if (overlap.isNotEmpty) {
    buffer
      ..write('\n<context_only>\n')
      ..write(overlap)
      ..write('\n</context_only>');
  }
  final String coverageBlock = coverage?.trim() ?? '';
  if (coverageBlock.isNotEmpty) {
    buffer
      ..write('\n<coverage>\n')
      ..write(coverageBlock)
      ..write('\n</coverage>');
  }
  final String digest = alreadyCreated?.trim() ?? '';
  if (digest.isNotEmpty) {
    buffer
      ..write('\n<already_created>\n')
      ..write(digest)
      ..write('\n</already_created>');
  }
  buffer.write('\n</task>');
  return buffer.toString();
}

/// Неизменный префикс сообщения (до `<task>`): для проверки кэширования.
String generationUserContentPrefix(String content) {
  final int index = content.indexOf('\n<task>');
  return index < 0 ? content : content.substring(0, index);
}

/// Блок `<units>` с квотами юнитов общего запроса (только при ≥ 2 юнитах).
///
/// Живёт **только** в изменяемом хвосте `<task>` сразу после `<cards>`:
/// системный промпт не меняется, префиксное кэширование не ломается.
/// Один юнит (или пустой список) — пустая строка: байты промпта прежние.
String renderUnitQuotas(List<GenerationUnitQuota> unitQuotas) {
  if (unitQuotas.length < 2) return '';
  final StringBuffer buffer = StringBuffer();
  buffer.write('<units>\n');
  buffer.write(
    'Карточки делай блоком на каждый юнит ниже: сначала все карточки '
    'первого, затем второго и так далее. Блоки не смешивай, порядок '
    'блоков — как в материалах. Число карточек в блоке — не больше '
    'указанного. Цитата source_excerpt каждой карточки — дословно из '
    'текста своего блока.\n',
  );
  for (final GenerationUnitQuota quota in unitQuotas) {
    buffer
      ..write('- ')
      ..write(quota.unitId)
      ..write(' — ')
      ..write(quota.cards)
      ..write('\n');
  }
  buffer.write('</units>');
  return buffer.toString();
}

/// Собирает сообщение пользователя **только из выбранных юнитов** (P1).
///
/// В отличие от [buildGenerationUserContent], эта функция не принимает текст
/// документа: материалы и `<outline>` строятся из [units]. Поэтому юнит,
/// не прошедший ограничение пожеланий, физически не может попасть в промпт.
String buildGenerationUserContentFromUnits({
  required List<Unit> units,
  String? wishes,
  required int limit,
  String? imagesCatalog,
  int? partIndexHint,
  int? partCountHint,
  List<String> focusSectionIds = const <String>[],
  String? contextOnly,
  String? alreadyCreated,
  String? coverage,
  String? rulesBlock,
  String? skeletonBlock,
  List<GenerationUnitQuota> unitQuotas = const <GenerationUnitQuota>[],
}) {
  final SelectedUnits selected = SelectedUnits(units: units);
  final String outline = selected.renderOutline();
  return buildGenerationUserContent(
    materialsText: selected.renderMaterials(),
    wishes: wishes,
    limit: limit,
    imagesCatalog: imagesCatalog,
    outline: outline.isEmpty ? null : outline,
    partIndexHint: partIndexHint,
    partCountHint: partCountHint,
    focusSectionIds: focusSectionIds,
    contextOnly: contextOnly,
    alreadyCreated: alreadyCreated,
    coverage: coverage,
    rulesBlock: rulesBlock,
    skeletonBlock: skeletonBlock,
    unitQuotas: unitQuotas,
  );
}
