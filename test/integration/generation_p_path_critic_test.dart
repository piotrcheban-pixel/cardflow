import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/acceptance/critic_stage.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import '../helpers/distinct_questions.dart';

/// P6 в production-проводке P-пути: drop-only (без repair), fail-open.
void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  ParsedDocument lecture() {
    const String text =
        'Скольжение ротора — это отношение разности частот вращения '
        'магнитного поля и ротора к частоте поля. '
        'КПД двигателя — отношение полезной мощности к потребляемой. '
        'Вращающий момент пропорционален квадрату напряжения.';
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'лекция.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
  }

  GenerationPPathRunner runnerFor({
    required _FakeCritic critic,
    required _FakeCaller caller,
    bool skipDeterministic = false,
  }) {
    return GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
      criticFor: (_) => critic,
      criticSettings: CriticSettings(
        repairEnabled: false,
        skipDeterministicallyConfirmed: skipDeterministic,
      ),
    );
  }

  test(
    'drop: слот возвращается, добор закрывает заказ, repair не нужен',
    () async {
      final _FakeCaller caller = _FakeCaller();
      final _FakeCritic critic = _FakeCritic((_FakeCritic self, request) {
        if (self.calls == 1) {
          return _reply(
            request,
            (CriticCardInput card, int index) =>
                index < 8 ? CriticVerdict.drop : CriticVerdict.ok,
          );
        }
        if (request.stricter) {
          return _reply(
            request,
            (CriticCardInput card, int index) => CriticVerdict.drop,
          );
        }
        return _reply(
          request,
          (CriticCardInput card, int index) => CriticVerdict.ok,
        );
      });
      final GenerationRunResult result =
          await runnerFor(critic: critic, caller: caller).run(
            GenerationRunRequest(
              documents: <ParsedDocument>[lecture()],
              account: testProviderAccount(modelId: 'deepseek-chat'),
              deckName: 'Критик',
              requestedCards: 50,
            ),
            runId: 'run-critic-drop',
          );

      expect(result.cards, hasLength(50));
      expect(result.report, isNotNull);
      expect(result.report!.criticRejected, 8);
      expect(result.report!.isComplete, isTrue);
      expect(critic.requests, hasLength(greaterThan(1)));
      expect(
        critic.requests.any((CriticBatchRequest request) => request.repair),
        isFalse,
        reason: 'production работает в drop-only, протокола правки нет',
      );
    },
  );

  test(
    'fix при repairEnabled=false: drop, UnsupportedError не бросается',
    () async {
      final _FakeCaller caller = _FakeCaller();
      final _FakeCritic critic = _FakeCritic((_FakeCritic self, request) {
        if (self.calls == 1) {
          // Малая доля fix (3 из 15) не делает порцию подозрительной: второго
          // прохода нет, и repairEnabled=false сразу возвращает слоты.
          return _reply(
            request,
            (CriticCardInput card, int index) =>
                index < 3 ? CriticVerdict.fix : CriticVerdict.ok,
            hint: 'Уточните вопрос',
          );
        }
        return _reply(
          request,
          (CriticCardInput card, int index) => CriticVerdict.ok,
        );
      });
      final GenerationRunResult result =
          await runnerFor(critic: critic, caller: caller).run(
            GenerationRunRequest(
              documents: <ParsedDocument>[lecture()],
              account: testProviderAccount(modelId: 'deepseek-chat'),
              deckName: 'Критик fix',
              requestedCards: 50,
            ),
            runId: 'run-critic-fix',
          );

      expect(result.report, isNotNull);
      expect(
        result.report!.criticRejected,
        greaterThan(0),
        reason: 'fix возвращает слот, а не уходит в repair',
      );
      expect(caller.repairCalls, 0);
    },
  );

  test('сбой критика: fail-open, прогон завершён', () async {
    final _FakeCaller caller = _FakeCaller();
    final _FakeCritic critic = _FakeCritic((_FakeCritic self, request) async {
      throw const GenerationException(GenerationErrorCode.network);
    });
    final GenerationRunResult result =
        await runnerFor(critic: critic, caller: caller).run(
          GenerationRunRequest(
            documents: <ParsedDocument>[lecture()],
            account: testProviderAccount(modelId: 'deepseek-chat'),
            deckName: 'Критик недоступен',
            requestedCards: 50,
          ),
          runId: 'run-critic-failopen',
        );

    expect(result.cards, hasLength(50));
    expect(result.report!.criticUnreliable, isTrue);
  });

  // S3-A3: S1-профиль на фейковом транспорте. Цитаты — префикс юнита, вопросы
  // разные, ответы в вопросах не видны ⇒ все карточки детерминированно
  // подтверждены и не стоят вызова критика. Принятое и `criticRejected` при
  // этом не меняются: пропуск не отклоняет и не теряет карточки. S3-REVERT (A6):
  // пропуск — экспериментальный шов, включается явно (`skipDeterministic: true`),
  // прод-дефолт — проверять критиком каждую карточку (тест ниже).
  test('S1-профиль: детерминированные не уходят критику, accepted = 50, '
      'criticRejected не растёт', () async {
    final _FakeCaller caller = _FakeCaller();
    final _FakeCritic critic = _FakeCritic(
      (_FakeCritic self, request) =>
          const CriticBatchResult(items: <CriticVerdictItem>[]),
    );
    final GenerationRunResult result =
        await runnerFor(
          critic: critic,
          caller: caller,
          skipDeterministic: true,
        ).run(
          GenerationRunRequest(
            documents: <ParsedDocument>[lecture()],
            account: testProviderAccount(modelId: 'deepseek-chat'),
            deckName: 'S1 skip',
            requestedCards: 50,
          ),
          runId: 'run-critic-skip',
        );

    expect(result.cards, hasLength(50), reason: 'accepted не регрессирует');
    expect(result.report!.criticRejected, 0);
    expect(critic.requests, isEmpty, reason: 'критик не вызывался');
    expect(
      result.report!.criticSkipped,
      50,
      reason: 'метрика пропуска доходит до отчёта',
    );
  });

  test(
    'S1-профиль: с выключенным пропуском критик вызывается, accepted тот же',
    () async {
      final _FakeCaller caller = _FakeCaller();
      final _FakeCritic critic = _FakeCritic(
        (_FakeCritic self, request) =>
            const CriticBatchResult(items: <CriticVerdictItem>[]),
      );
      final GenerationRunResult result =
          await runnerFor(
            critic: critic,
            caller: caller,
            skipDeterministic: false,
          ).run(
            GenerationRunRequest(
              documents: <ParsedDocument>[lecture()],
              account: testProviderAccount(modelId: 'deepseek-chat'),
              deckName: 'S1 no skip',
              requestedCards: 50,
            ),
            runId: 'run-critic-noskip',
          );

      expect(result.cards, hasLength(50));
      expect(result.report!.criticRejected, 0);
      expect(critic.requests, isNotEmpty, reason: 'контроль: критик работал');
      expect(result.report!.criticSkipped, 0);
    },
  );
}

typedef _CriticResponder = FutureOr<CriticBatchResult> Function(
  _FakeCritic self,
  CriticBatchRequest request,
);

final class _FakeCritic implements CardCritic {
  _FakeCritic(this._responder);

  final _CriticResponder _responder;
  int calls = 0;
  final List<CriticBatchRequest> requests = <CriticBatchRequest>[];

  @override
  Future<CriticBatchResult> evaluate(CriticBatchRequest request) async {
    calls++;
    requests.add(request);
    return _responder(this, request);
  }
}

CriticBatchResult _reply(
  CriticBatchRequest request,
  CriticVerdict Function(CriticCardInput card, int index) verdictFor, {
  String hint = '',
}) {
  return CriticBatchResult(
    items: <CriticVerdictItem>[
      for (var index = 0; index < request.cards.length; index++)
        CriticVerdictItem(
          id: request.cards[index].id,
          verdict: verdictFor(request.cards[index], index),
          reason: CriticReason.irrelevant,
          fixHint: hint,
        ),
    ],
    promptTokens: request.cards.length * 10,
    completionTokens: request.cards.length * 2,
  );
}

class _FakeCaller implements PayloadCardCaller {
  final List<GenerationRequest> requests = <GenerationRequest>[];
  int repairCalls = 0;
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
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front': distinctQuestion(_sequence + index),
          'back': distinctAnswer(_sequence + index),
          'card_type': 'basic',
          'source_excerpt': excerpt,
          'tags': <String>['двигатель'],
        },
    ];
    _sequence += request.limit;
    payloadSink?.call(cards, null);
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

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 2, 10);
}
