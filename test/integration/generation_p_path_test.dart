import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/parsers/txt_parser.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_ledger.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_builder.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/generation/wishes_scope.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

/// P-пайплайн на production-проводке (без сети): реальная drift-БД,
/// реальный парсер и план P1/P2 по фикстуре методички.
///
/// Проверки ШАГ 1 финальной интеграции:
/// - материал запроса — только юниты работы №5 (`plan.units`), текст других
///   работ в запрос не попадает;
/// - `<coverage>` строится из юнитов (`CoverageState.fromUnits`), а не из
///   разделов парсера — счётчик покрытия есть в отчёте;
/// - принятые карточки пишутся в черновики прогона по ходу и импортируются;
/// - `crossUnitLeak == 0`: цитата каждой карточки найдена в своём юните.
void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  Future<ParsedDocument> fixture() async {
    final Uint8List bytes = File(
      'test/fixtures/documents/lab_works_extract.txt',
    ).readAsBytesSync();
    return const TxtParser().parse(bytes, fileName: 'lab_works_extract.txt');
  }

  test(
    '50 карточек по работе №5: план из юнитов, черновики, без утечки',
    () async {
      final ParsedDocument document = await fixture();
      final _FakeUnitCaller caller = _FakeUnitCaller();
      final GenerationPPathRunner runner = GenerationPPathRunner(
        caller: caller,
        runStore: DriftGenerationRunStore(database),
        clock: const _FixedClock(),
      );
      final GenerationRunRequest request = GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        wishes: 'Только Работа №5',
        requestedCards: 50,
      );

      final GenerationRunResult result = await runner.run(
        request,
        runId: 'run-p-1',
      );
      // Независимая проверка охвата: юниты работы №5 из того же ограничения.
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[document],
        parseWishesScope('Только Работа №5'),
      );
      final Set<String> expectedUnitIds = <String>{
        for (final Unit unit in const UnitBuilder().build(scoped.documents))
          unit.id,
      };
      expect(expectedUnitIds, isNotEmpty);

      expect(result.report, isNotNull, reason: 'отчёт P-прогона обязателен');
      expect(result.report!.requested, 50);
      expect(result.report!.accepted, 50);
      expect(result.cards, hasLength(50));
      expect(result.report!.isComplete, isTrue);
      expect(
        caller.requests,
        isNotEmpty,
        reason: 'модель обязана получить запросы по юнитам',
      );
      for (final GenerationRequest sent in caller.requests) {
        final RegExpMatch? unit = RegExp(r'## \[([^\]]+)\]')
            .firstMatch(sent.materialsText);
        expect(unit, isNotNull, reason: 'запрос собран из юнита P1');
        expect(
          expectedUnitIds,
          contains(unit!.group(1)),
          reason: 'юнит запроса — из выбранной работы №5',
        );
        for (final String foreign in <String>[
          'трансформатора',
          'Цепь синусоидального тока',
          'соединении электроприемников звездой',
          'Порядок проведения лабораторных работ',
        ]) {
          expect(
            sent.materialsText,
            isNot(contains(foreign)),
            reason: 'текст других работ не должен попадать в запрос',
          );
        }
      }
      expect(
        caller.requests.where(
          (GenerationRequest request) => request.coverage != null,
        ),
        isNotEmpty,
        reason: 'P3: <coverage> строится из CoverageState.fromUnits',
      );
      expect(
        result.crossUnitLeak,
        0,
        reason: 'цитаты не утекают из чужого юнита',
      );
      expect(
        result.cards.every((GeneratedCard card) => card.unitId != null),
        isTrue,
        reason: 'unitId присваивает приложение',
      );
      final List<CardDraftRow> drafts = await database
          .select(database.cardDrafts)
          .get();
      expect(
        drafts,
        hasLength(50),
        reason: 'принятое пишется в черновики по ходу цикла',
      );
      expect(result.report!.unitCoverage, isNotEmpty);
    },
  );

  test('нехватка фактов: честный partial, недобор в отчёте', () async {
    final ParsedDocument document = await fixture();
    // Модель отвечает одной карточкой на запрос, какой бы заказ ни был.
    // Модель отдаёт карточки, пока факты есть, затем честно сообщает
    // `fewFacts` — вот это и есть исчерпание материала (GH-02).
    final _FakeUnitCaller caller = _FakeUnitCaller(
      cardsPerRequest: 1,
      stopAfter: 5,
    );
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        wishes: 'Только Работа №5',
        requestedCards: 20,
      ),
      runId: 'run-p-2',
    );

    expect(result.report!.accepted, lessThan(20));
    expect(result.report!.accepted, 5);
    expect(result.shortfallCards, greaterThan(0));
    expect(result.report!.shortfallReasons, isNotEmpty);
    expect(
      result.report!.shortfallReasons,
      contains(ShortfallKind.exhaustedMaterial),
    );
    expect(result.status, isNot(GenerationJobStatus.done));
  });

  test('заказ 50 и медленная модель: honest partial с roundsExhausted, не «мало фактов»', () async {
    final ParsedDocument document = await fixture();
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: _FakeUnitCaller(cardsPerRequest: 1),
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
      generatorFactory: (RoundGenerationScope scope) =>
          _OneCardPerWaveGenerator(scope),
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        wishes: 'Только Работа №5',
        requestedCards: 50,
      ),
      runId: 'run-p-3',
    );

    // Заказ и достижимая цель доходят до результата: без этого диалог
    // «Создано меньше, чем запрошено» недостижим (GH-02).
    expect(result.requestedCards, 50);
    expect(result.achievableCards, 50);
    expect(result.cards.length, lessThan(50));
    expect(result.shortfallCards, 50 - result.cards.length);
    expect(result.report!.stage, GenerationStage.partial);
    expect(
      result.report!.shortfallReasons,
      contains(ShortfallKind.roundsExhausted),
      reason: 'остановка предохранителем волн — машинная причина',
    );
    expect(
      result.report!.shortfallReasons,
      isNot(contains(ShortfallKind.exhaustedMaterial)),
      reason: 'модель не сообщала fewFacts — выдавать исчерпание нельзя',
    );
  });
}

/// Генератор «одна карточка за волну»: модель не говорит `fewFacts`, но и не
/// закрывает заказ. Проверяет предохранитель волн и честную причину недобора.
final class _OneCardPerWaveGenerator implements GenerationRoundGenerator {
  _OneCardPerWaveGenerator(this.scope);

  final RoundGenerationScope scope;
  int _sequence = 0;

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    final UnitCardRequest first = request.units.first;
    final Unit? unit = scope.units[first.unitId];
    if (unit == null) {
      return RoundReply(
        units: <UnitReply>[UnitReply(unitId: first.unitId, fewFacts: true)],
      );
    }
    final String excerpt = unit.text.length > 120
        ? unit.text.substring(0, 120).trim()
        : unit.text.trim();
    _sequence++;
    return RoundReply(
      units: <UnitReply>[
        UnitReply(
          unitId: first.unitId,
          cards: <AcceptanceCard>[
            AcceptanceCard(<String, Object?>{
              'front':
                  'Какой физический смысл у величины $_sequence '
                  'в работе пять?',
              'back':
                  'Величина $_sequence описывает измеряемое явление '
                  'в лабораторной работе пять.',
              'card_type': 'basic',
              'source_excerpt': excerpt,
            }),
          ],
        ),
      ],
    );
  }
}

/// Фейк вызова модели: отдаёт карточки по `<cards>`, цитата — строка юнита.
class _FakeUnitCaller implements PayloadCardCaller {
  _FakeUnitCaller({this.cardsPerRequest, this.stopAfter});

  /// Сколько карточек вернуть на запрос; `null` — ровно `request.limit`.
  final int? cardsPerRequest;

  /// После этого числа карточек модель сообщает, что факты кончились.
  final int? stopAfter;

  final List<GenerationRequest> requests = <GenerationRequest>[];
  int _sequence = 0;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    requests.add(request);
    final String excerpt = _excerptOf(request.materialsText);
    final bool materialEnded = stopAfter != null && _sequence >= stopAfter!;
    final int count = materialEnded
        ? 0
        : cardsPerRequest == null
        ? request.limit
        : (request.limit < cardsPerRequest! ? request.limit : cardsPerRequest!);
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[
      for (var index = 0; index < count; index++)
        <String, Object?>{
          'front':
              'Вопрос ${_sequence + index}: как работает асинхронный '
              'двигатель?',
          'back':
              'Ответ ${_sequence + index}: вращение ротора за счёт '
              'бегущего магнитного поля.',
          'card_type': 'basic',
          'source_excerpt': excerpt,
          'tags': <String>['двигатель'],
        },
    ];
    _sequence += count;
    payloadSink?.call(cards, materialEnded ? ShortfallReason.fewFacts : null);
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: request.account.modelId,
      promptVersion: promptVersion,
      cards: const <GeneratedCard>[],
      usage: const TokenUsage(
        promptTokens: 100,
        completionTokens: 50,
        totalTokens: 150,
      ),
    );
  }

  /// Цитата — тело юнита из материалов (после заголовка `## [id]`): она
  /// дословно входит в текст юнита, поэтому проверка происхождения её находит.
  static String _excerptOf(String materials) {
    final List<String> lines = materials.split('\n');
    final int heading = lines.indexWhere(
      (String line) => line.trimLeft().startsWith('## ['),
    );
    final String body = (heading >= 0 ? lines.sublist(heading + 1) : lines)
        .join('\n')
        .trim();
    if (body.length <= 400) return body;
    return body.substring(0, 400);
  }
}

/// Фиксированные часы прогона.
class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 2, 10);
}
