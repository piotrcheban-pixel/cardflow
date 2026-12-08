import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

/// GH-03 (P0): просьба «извлеки вопросы из начала и ответы из конца дословно»
/// больше не уходит в генерацию «других» вопросов.
///
/// Режим детерминированный: модель не вызывается вообще, карточки — подстроки
/// документа, порядок документа сохраняется.
void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  ParsedDocument document(String text) {
    return ParsedDocument(
      format: DocumentFormat.docx,
      fileName: 'metodichka.docx',
      text: text,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: text.length, title: 'Методичка'),
      ],
    );
  }

  final String qaText = <String>[
    'Лабораторная работа № 5. Электрические машины',
    '',
    'Вопросы к работе 5',
    '1. Что такое асинхронный двигатель?',
    '2. Как устроен ротор?',
    '3. Чем отличается синхронный двигатель от асинхронного?',
    '',
    'Теоретический материал',
    'Асинхронный двигатель — электрическая машина переменного тока.',
    '',
    'Ответы к работе 5',
    '1. Асинхронный двигатель — электрическая машина, у которой скорость '
        'ротора не совпадает со скоростью магнитного поля.',
    '2. Ротор состоит из сердечника и обмотки, уложенной в пазы.',
    '3. Синхронный двигатель имеет скорость ротора, равную скорости поля.',
  ].join('\n');

  const String wishes =
      'Извлеки вопросы из начала методички и соответствующие ответы из конца '
      'без изменений';

  test(
    'дословное извлечение: ноль вызовов модели, порядок и формулировки',
    () async {
      final _NoCallCaller caller = _NoCallCaller();
      final GenerationPPathRunner runner = GenerationPPathRunner(
        caller: caller,
        runStore: DriftGenerationRunStore(database),
        clock: const _FixedClock(),
      );
      final GenerationRunResult result = await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document(qaText)],
          documentImages: const <Object>[].cast(),
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Работа 5',
          wishes: wishes,
          requestedCards: 50,
        ),
        runId: 'run-extract-1',
      );

      expect(caller.calls, 0, reason: 'извлечение не должно ходить в модель');
      expect(result.cards, hasLength(3));
      expect(result.cards.map((GeneratedCard card) => card.front), <String>[
        '1. Что такое асинхронный двигатель?',
        '2. Как устроен ротор?',
        '3. Чем отличается синхронный двигатель от асинхронного?',
      ], reason: 'порядок документа и дословная формулировка');
      expect(
        result.cards[1].back,
        '2. Ротор состоит из сердечника и обмотки, уложенной в пазы.',
      );
      expect(result.cards.first.sourceExcerpt, result.cards.first.front);
      expect(result.report!.extraction, isNotNull);
      expect(result.report!.extraction!.pairs, 3);
      expect(result.requestedCards, 3, reason: 'заказ = числу найденных пар');
      expect(result.status, GenerationJobStatus.done);
    },
  );

  test('нет блока ответов: честная ошибка extractionNotFound', () async {
    final String questionsOnly = <String>[
      'Вопросы к работе 5',
      '1. Вопрос без ответа?',
      '2. Ещё вопрос?',
    ].join('\n');
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: _NoCallCaller(),
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    await expectLater(
      runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document(questionsOnly)],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Работа 5',
          wishes: wishes,
        ),
        runId: 'run-extract-2',
      ),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.extractionNotFound,
        ),
      ),
    );
  });

  test('извлечение только указанной работы: чужие пары не попадают', () async {
    final String foreign = <String>[
      'Лабораторная работа № 1. Кинематика',
      '',
      'Вопросы к работе 1',
      '1. Что такое скорость?',
      '',
      'Ответы к работе 1',
      '1. Скорость — производная координаты по времени.',
    ].join('\n');
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: _NoCallCaller(),
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document('$foreign\n\n$qaText')],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        wishes: 'Извлеки вопросы и ответы только работы 5',
        requestedCards: 50,
      ),
      runId: 'run-extract-scope-ok',
    );
    expect(result.cards, hasLength(3));
    expect(
      result.cards.map((GeneratedCard card) => card.front),
      isNot(contains('1. Что такое скорость?')),
      reason: 'пары чужой работы не должны попасть в колоду',
    );
    expect(result.report!.extraction!.pairs, 3);
  });

  test('работа не найдена: wishesScopeNotFound, а не генерация', () async {
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: _NoCallCaller(),
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    await expectLater(
      runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document(qaText)],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Работа 5',
          wishes: 'Извлеки вопросы и ответы только работы 1',
        ),
        runId: 'run-extract-scope-missing',
      ),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.wishesScopeNotFound,
        ),
      ),
    );
  });
  test('обычные пожелания не включают режим извлечения', () async {
    final _NoCallCaller caller = _NoCallCaller();
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    // Модель не вызывается и здесь (нет ключа/сети в фейке), но режим
    // извлечения не должен сработать: проверяем отсутствие extraction-отчёта
    // через исключение генератора — редирект в extractor означал бы его
    // отсутствие. Фейк бросает, если его позовут, — это доказывает, что путь
    // ушёл в обычную генерацию.
    await expectLater(
      runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document(qaText)],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Работа 5',
          wishes: 'Сделай 3 карточки по вопросам и ответам',
          requestedCards: 3,
        ),
        runId: 'run-extract-3',
      ),
      throwsA(anything),
    );
    expect(caller.calls, greaterThan(0));
  });
}

/// Фейк модели, который падает, если его вызвали.
class _NoCallCaller implements PayloadCardCaller {
  int calls = 0;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    calls++;
    throw StateError('модель не должна вызываться в режиме извлечения');
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 7, 12);
}
