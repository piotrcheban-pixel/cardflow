// CF-39 (RED): объяснение переживает перезапуск приложения.
//
// Первый прогон обрывается после одной принятой карточки. Черновик в БД не
// хранит `sourceAnchorText` (это представление предпросмотра), поэтому новый
// экземпляр раннера обязан восстановить якорь из сохранённой проверенной цитаты
// и текста юнита — иначе после «Продолжить» кнопка «Почему?» снова исчезнет.
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/generation_runner.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import '../helpers/distinct_questions.dart';

const String _jobId = 'job-anchor-resume';
const String _fileName = 'лекция.txt';

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 6, 11);
}

/// Материал одного юнита с заголовком главы: раздел источника — «Глава 2».
String _material() {
  final StringBuffer buffer = StringBuffer('Глава 2\n');
  for (var index = 0; index < 30; index++) {
    buffer.write(
      'Определение $index: физическая величина описывается формулой и '
      'измеряется в единицах СИ. ',
    );
  }
  return buffer.toString();
}

final class _NoopCaller implements PayloadCardCaller {
  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) {
    throw StateError('HTTP-вызов не ожидался: генератор подменён фабрикой');
  }
}

final class _RecordingGenerator implements GenerationRoundGenerator {
  _RecordingGenerator(this.scope, this._onCall);

  final RoundGenerationScope scope;
  final Future<RoundReply> Function(RoundRequest request, int call) _onCall;
  final List<RoundRequest> requests = <RoundRequest>[];

  @override
  Future<RoundReply> generate(RoundRequest request) {
    requests.add(request);
    return _onCall(request, requests.length - 1);
  }
}

AcceptanceCard _card(RoundGenerationScope scope, UnitCardRequest unit) {
  final String text = scope.units[unit.unitId]?.text ?? '';
  final String excerpt = text.length > 80 ? text.substring(0, 80) : text;
  final int sequence = _cardSequence++;
  return AcceptanceCard(<String, Object?>{
    'front': distinctQuestion(sequence),
    'back': distinctAnswer(sequence),
    'card_type': 'basic',
    'source_excerpt': excerpt,
  }, sourceUnitId: unit.unitId);
}

/// Сквозной счётчик: вопросы должны различаться, иначе стадия почти-дублей
/// (P1, ADR-089) справедливо отклонит одинаковые фронты.
int _cardSequence = 0;

RoundReply _reply(RoundGenerationScope scope, RoundRequest request, int count) {
  return RoundReply(
    units: <UnitReply>[
      for (final UnitCardRequest unit in request.units)
        UnitReply(
          unitId: unit.unitId,
          cards: <AcceptanceCard>[
            for (var index = 0; index < count; index++) _card(scope, unit),
          ],
        ),
    ],
  );
}

GenerationRunRequest _request() {
  final String text = _material();
  return GenerationRunRequest(
    documents: <ParsedDocument>[
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: _fileName,
        text: text,
        sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-chat'),
    deckName: 'Колода',
    requestedCards: 2,
  );
}

PPathGenerationRunner _runner(
  AppDatabase database,
  DriftGenerationPlanStore planStore,
  RoundGeneratorFactory factory,
) {
  return PPathGenerationRunner(
    path: GenerationPPathRunner(
      caller: _NoopCaller(),
      runStore: DriftGenerationRunStore(database),
      planStore: planStore,
      clock: const _FixedClock(),
      generatorFactory: factory,
    ),
    planStore: planStore,
    jobIdFactory: () => _jobId,
  );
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

  test('после обрыва и перезапуска восстановленная карточка снова имеет '
      'достоверный anchor и раздел источника', () async {
    // Первый экземпляр: одна карточка принята, затем сетевой обрыв.
    final PPathGenerationRunner first = _runner(database, planStore, (
      RoundGenerationScope scope,
    ) {
      return _RecordingGenerator(scope, (RoundRequest request, int call) async {
        if (call == 0) return _reply(scope, request, 1);
        throw const GenerationException(
          GenerationErrorCode.network,
          details: 'тестовый обрыв после одной принятой карточки',
        );
      });
    });

    await expectLater(
      first.run(_request()),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.network,
        ),
      ),
    );

    final GenerationPlanSnapshot? crashed = await planStore.loadSnapshot(
      _jobId,
    );
    expect(crashed, isNotNull);
    expect(crashed!.acceptedCount, 1);
    expect(crashed.isResumable, isTrue);
    final GeneratedCard saved = crashed.acceptedCards.single.card;
    expect(
      saved.sourceExcerpt,
      isNotNull,
      reason: 'проверенная цитата сохраняется в черновике',
    );

    // Новый экземпляр раннера — как после перезапуска приложения.
    final PPathGenerationRunner restarted = _runner(database, planStore, (
      RoundGenerationScope scope,
    ) {
      return _RecordingGenerator(
        scope,
        (RoundRequest request, int call) async =>
            _reply(scope, request, request.requestedCards),
      );
    });

    final GenerationRunResult resumed = await restarted.resume(
      _jobId,
      GenerationRunRequest(
        documents: const <ParsedDocument>[],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Колода',
      ),
    );

    expect(resumed.cards, hasLength(2));
    final GeneratedCard restored = resumed.cards.firstWhere(
      (GeneratedCard card) => card.front == saved.front,
    );
    final String? anchor = restored.sourceAnchorText;
    expect(
      anchor,
      isNotNull,
      reason:
          'после перезапуска sourceAnchorText не восстановлен: '
          '«Почему?» снова недоступна',
    );
    expect(
      restored.sourceExcerpt,
      anchor,
      reason: 'восстановленный anchor — сохранённая проверенная цитата',
    );
    expect(
      restored.sourceAnchorSection,
      'Глава 2',
      reason: 'раздел восстановлен из заголовка юнита плана',
    );
    final GenerationPlanSnapshot? done = await planStore.loadSnapshot(_jobId);
    final String unitText = done!.units.single.text;
    expect(
      unitText.contains(anchor!),
      isTrue,
      reason: 'восстановленный anchor — дословный фрагмент своего юнита',
    );
    for (final GeneratedCard card in resumed.cards) {
      expect(
        card.sourceAnchorText,
        isNotNull,
        reason: 'у всех карточек прогона с материалом есть проверенный anchor',
      );
    }
  });
}
