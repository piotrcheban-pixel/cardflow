// CF-39 (RED): PDF через настоящий парсер и production P-путь.
//
// Проверяется, что якорь карточки — дословный фрагмент текстового слоя PDF, а
// не имя файла и не соседний текст. Формат без заголовков не притворяется
// разделом: `sourceAnchorSection` остаётся null.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/parsers/pdf_parser.dart';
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

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 6, 10);
}

void main() {
  setUpAll(() async {
    await pdfrxInitialize();
  });

  late AppDatabase database;
  late DriftGenerationPlanStore planStore;

  setUp(() {
    database = AppDatabase.inMemory();
    planStore = DriftGenerationPlanStore(database);
  });

  tearDown(() async {
    await database.close();
  });

  test(
    'PDF: anchor — дословный фрагмент текстового слоя, без выдуманного раздела',
    () async {
      final Uint8List bytes = buildPdf(
        'The current in a series circuit is the same through all elements. '
        'Voltage divides across the resistors of the circuit.',
      );
      final ParsedDocument document = await const PdfParser().parse(
        bytes,
        fileName: 'материалы.pdf',
      );
      final AnchorPayloadCaller caller = AnchorPayloadCaller();
      const String runId = 'run-anchor-pdf';
      final GenerationRunResult result =
          await GenerationPPathRunner(
            caller: caller,
            runStore: DriftGenerationRunStore(database),
            planStore: planStore,
            clock: const _FixedClock(),
            random: math.Random(42),
          ).run(
            GenerationRunRequest(
              documents: <ParsedDocument>[document],
              account: testProviderAccount(modelId: 'deepseek-chat'),
              deckName: 'PDF',
              requestedCards: 1,
            ),
            runId: runId,
          );

      expect(result.cards, hasLength(1));
      final GeneratedCard card = result.cards.single;
      final String? anchor = card.sourceAnchorText;
      expect(
        anchor,
        isNotNull,
        reason:
            'PDF-карточка без sourceAnchorText: «Почему?» недоступна '
            '(SPEC A6.4)',
      );
      expect(card.sourceExcerpt, anchor);
      final GenerationPlanSnapshot? snapshot = await planStore.loadSnapshot(
        runId,
      );
      final String unitText = snapshot!.units.single.text;
      expect(
        unitText.contains(anchor!),
        isTrue,
        reason: 'anchor — дословный фрагмент текстового слоя PDF',
      );
      expect(
        card.sourceAnchorSection,
        isNull,
        reason: 'у PDF без заголовков нет раздела: имя файла — не раздел',
      );
    },
  );
}
