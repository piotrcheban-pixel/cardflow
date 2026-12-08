// CF-39 (RED): production-путь заполняет sourceAnchorText проверенной цитатой.
//
// Дефект: поле `sourceAnchorText` не заполнял ни один production-путь (его
// присваивал только v3-пайплайн в `copyWith`), поэтому кнопка «Почему?» в
// предпросмотре не появлялась ни у одной карточки. Проверенная цитата при этом
// лежит в `sourceExcerpt` (SPEC A8.1 правило 8, A8.4).
//
// Контракт (SPEC A6.4, A8.4): объяснение опирается на дословный фрагмент
// материала; фрагмент — текст **своего** юнита, а не соседний и не чужой.
//
// Тест идёт через реальную production-проводку: парсер файла, план P1/P2,
// приёмка P5 с проверкой происхождения, маппинг payload → GeneratedCard,
// запись черновиков и плана. Подменён только HTTP-вызов модели.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/parsers/docx_parser.dart';
import 'package:tezo/api/parsers/txt_parser.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import '../helpers/source_anchor_callers.dart';
import '../unit/api/parsers/fixtures/document_fixtures.dart';

/// Фиксированные часы прогона.
class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 6, 10);
}

void main() {
  late AppDatabase database;
  late DriftGenerationPlanStore planStore;

  setUp(() {
    database = AppDatabase.inMemory();
    planStore = DriftGenerationPlanStore(database);
  });

  tearDown(() async {
    await database.close();
  });

  GenerationPPathRunner runner(AnchorPayloadCaller caller) {
    return GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      planStore: planStore,
      clock: const _FixedClock(),
      random: math.Random(42),
    );
  }

  test('TXT: production-путь заполняет sourceAnchorText дословным фрагментом '
      'своего юнита', () async {
    final Uint8List bytes = File(
      'test/fixtures/documents/lab_works_extract.txt',
    ).readAsBytesSync();
    final ParsedDocument document = await const TxtParser().parse(
      bytes,
      fileName: 'lab_works_extract.txt',
    );
    final AnchorPayloadCaller caller = AnchorPayloadCaller();
    const String runId = 'run-anchor-txt';
    final GenerationRunResult result = await runner(caller).run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        wishes: 'Только Работа №5',
        requestedCards: 3,
      ),
      runId: runId,
    );

    final GenerationPlanSnapshot? snapshot = await planStore.loadSnapshot(
      runId,
    );
    expect(snapshot, isNotNull);
    final Map<String, String> unitTextById = <String, String>{
      for (final PlanUnitState unit in snapshot!.units) unit.unitId: unit.text,
    };
    expect(
      result.cards,
      isNotEmpty,
      reason: 'production-путь должен принять хотя бы одну карточку',
    );
    for (final GeneratedCard card in result.cards) {
      final String? anchor = card.sourceAnchorText;
      expect(
        anchor,
        isNotNull,
        reason:
            'sourceAnchorText не заполнен production-путём '
            '(было: null, ожидалось: проверенная цитата)',
      );
      expect(card.sourceExcerpt, isNotNull);
      expect(
        anchor,
        card.sourceExcerpt,
        reason: 'anchor — та же проверенная цитата, а не другой текст',
      );
      expect(card.unitId, isNotNull, reason: 'unitId присваивает приложение');
      final String? unitText = unitTextById[card.unitId];
      expect(unitText, isNotNull, reason: 'юнит карточки есть в плане прогона');
      expect(
        unitText!.contains(anchor!),
        isTrue,
        reason: 'anchor обязан дословно входить в текст своего юнита',
      );
      expect(
        card.sourceAnchorSection,
        isNotNull,
        reason: 'у раздела работы №5 есть заголовок',
      );
    }
  });

  test('DOCX: две карточки одного документа получают разные проверенные '
      'фрагменты, раздел — заголовок своего юнита', () async {
    const String first =
        'Первое положение: сила тока в цепи прямо пропорциональна '
        'напряжению и обратно пропорциональна сопротивлению.';
    const String second =
        'Второе положение: мощность постоянного тока равна произведению '
        'напряжения на силу тока в цепи.';
    final ParsedDocument document = await const DocxParser().parse(
      buildDocx(
        bodyXml:
            docxParagraph('Глава 1', style: 'Heading1') +
            docxParagraph(first) +
            docxParagraph(second),
      ),
      fileName: 'лекция.docx',
    );
    final AnchorPayloadCaller caller = AnchorPayloadCaller();
    const String runId = 'run-anchor-docx';
    final GenerationRunResult result = await runner(caller).run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Лекция',
        requestedCards: 2,
      ),
      runId: runId,
    );

    expect(
      result.cards,
      hasLength(2),
      reason: 'оба положения материала должны дать карточки',
    );
    final Set<String?> anchors = <String?>{
      for (final GeneratedCard card in result.cards) card.sourceAnchorText,
    };
    expect(
      anchors,
      <String?>{first, second},
      reason:
          'у двух карточек одного документа — свои фрагменты, '
          'а не общий или чужой текст',
    );
    final GenerationPlanSnapshot? snapshot = await planStore.loadSnapshot(
      runId,
    );
    final String unitText = snapshot!.units.single.text;
    for (final GeneratedCard card in result.cards) {
      expect(
        unitText.contains(card.sourceAnchorText!),
        isTrue,
        reason: 'anchor карточки — из текста её собственного юнита',
      );
      expect(
        card.sourceExcerpt,
        card.sourceAnchorText,
        reason: 'excerpt и anchor — один проверенный фрагмент',
      );
      expect(
        card.sourceAnchorSection,
        'Глава 1',
        reason: 'раздел источника — заголовок DOCX, а не имя файла',
      );
    }
  });

  test(
    'DOCX с двумя разделами: карточки разных разделов не обмениваются anchor',
    () async {
      const String first =
          'Первая глава: последовательное соединение проводников сохраняет '
          'силу тока на всех участках цепи неизменной.';
      const String second =
          'Вторая глава: параллельное соединение проводников сохраняет '
          'напряжение на всех ветвях цепи одинаковым.';
      final ParsedDocument document = await const DocxParser().parse(
        buildDocx(
          bodyXml:
              docxParagraph('Глава 1', style: 'Heading1') +
              docxParagraph(first) +
              docxParagraph('Глава 2', style: 'Heading1') +
              docxParagraph(second),
        ),
        fileName: 'длинная_лекция.docx',
      );
      final AnchorPayloadCaller caller = AnchorPayloadCaller();
      const String runId = 'run-anchor-docx-sections';
      final GenerationRunResult result = await runner(caller).run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Лекция',
          requestedCards: 2,
        ),
        runId: runId,
      );

      expect(result.cards, hasLength(2));
      final Map<String?, String?> sectionByAnchor = <String?, String?>{
        for (final GeneratedCard card in result.cards)
          card.sourceAnchorText: card.sourceAnchorSection,
      };
      expect(sectionByAnchor.keys, <String?>{
        first,
        second,
      }, reason: 'каждый раздел даёт свой проверенный фрагмент');
      expect(sectionByAnchor, <String?, String?>{
        first: 'Глава 1',
        second: 'Глава 2',
      }, reason: 'карточка не привязывается к чужому разделу документа');
      final GenerationPlanSnapshot? snapshot = await planStore.loadSnapshot(
        runId,
      );
      final Map<String, String> textByUnit = <String, String>{
        for (final PlanUnitState unit in snapshot!.units)
          unit.unitId: unit.text,
      };
      for (final GeneratedCard card in result.cards) {
        expect(
          textByUnit[card.unitId]!.contains(card.sourceAnchorText!),
          isTrue,
          reason: 'anchor каждой карточки — из её собственного раздела',
        );
      }
    },
  );

  test('prompt-only: у карточки без материала источника нет ни excerpt, '
      'ни выдуманного anchor', () async {
    final AnchorPayloadCaller caller = AnchorPayloadCaller();
    const String runId = 'run-anchor-prompt-only';
    final GenerationRunResult result = await runner(caller).run(
      GenerationRunRequest(
        documents: const <ParsedDocument>[],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Тема',
        wishes: 'Тема: электрические цепи переменного тока',
        requestedCards: 2,
      ),
      runId: runId,
    );

    expect(result.cards, isNotEmpty);
    for (final GeneratedCard card in result.cards) {
      expect(
        card.sourceExcerpt,
        isNull,
        reason: 'у прогона без материала нет проверяемой цитаты',
      );
      expect(
        card.sourceAnchorText,
        isNull,
        reason: 'без источника anchor не выдумывается',
      );
    }
  });
}
