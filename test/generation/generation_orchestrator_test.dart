/// Сценарии GenerationOrchestrator с мок-портами (без живых вызовов).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/generation/generation_orchestrator.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

import 'uice_fakes.dart';

const String _threeChapters = '''
# Глава 1
Первый раздел: общие сведения о предмете и его истории.

# Глава 2
Второй раздел: основные формулы и расчёты, например F = m * a.

# Глава 3
Третий раздел: определения и классификации, фотосинтез — это процесс.
''';

const String _qaDocument = '''
# Вопросы
1. Запиши закон сохранения энергии.
2. Сколько стадий у фотосинтеза?
3. Что такое фотосинтез?

Ответы:
1. E = mc^2.
2. Две стадии.
3. Фотосинтез — процесс преобразования энергии света.
''';

const String _tableDocument = '''
# Сравнение событий
| Событие | Дата | Значение |
|---|---|---|
| Битва при Гастингсе | 1066 | Нормандское завоевание |
| Открытие Америки | 1492 | Колумб |
| Полёт Гагарина | 1961 | Первый человек в космосе |
''';

const String _codeDocument = '''
# Код
```dart
int add(int a, int b) {
  return a + b;
}
```
''';

const String _definitionsDocument = '''
# Глава
Фотосинтез — это процесс преобразования энергии света.
F = m * a.
Масса зависит от объёма тела.
''';

UiceRequest _request(
  String text,
  String userRequest, {
  int cards = 20,
  List<ConceptRef>? gold,
}) {
  return UiceRequest(
    rawText: text,
    userRequest: userRequest,
    requestedCards: cards,
    goldPlan: gold,
  );
}

GenerationOrchestrator _orchestrator(
  FakeGenerationPort generation,
  FakeCriticPort critic,
) {
  return GenerationOrchestrator(generationPort: generation, criticPort: critic);
}

void main() {
  group('UICE · контент и маска', () {
    test('1. только формулы: дефицит не добирает определения', () async {
      final FakeGenerationPort generation = FakeGenerationPort(
        baseBuilder: (GenerationInvocation invocation) => <UiceCard>[
          const UiceCard(
            front: 'Запиши второй закон Ньютона',
            back: 'F = m * a',
            type: ConceptType.formula,
            sourceExcerpt: 'F = m * a',
            conceptIds: <String>{'g-formula'},
          ),
        ],
      );
      final FakeCriticPort critic = FakeCriticPort();
      final UiceCompleted result = await _orchestrator(generation, critic).run(
        _request(
          _definitionsDocument,
          'Только формулы, никаких текстовых вопросов',
          cards: 5,
          gold: const <ConceptRef>[
            ConceptRef(
              id: 'g-def',
              text: 'Фотосинтез — это процесс',
              type: ConceptType.definition,
              anchor: 'Фотосинтез — это процесс',
            ),
            ConceptRef(
              id: 'g-formula',
              text: 'F = m * a',
              type: ConceptType.formula,
              anchor: 'F = m * a',
            ),
          ],
        ),
      ) as UiceCompleted;
      expect(result.repairCalls, 0);
      expect(result.filteredGoldPlan.length, 1);
      expect(result.filteredGoldPlan.single.type, ConceptType.formula);
      expect(generation.repairCalls, 0);
      expect(result.cards.length, 1);
      expect(result.cards.single.back, 'F = m * a');
    });

    test('2. cloze: формат уходит в порт и промпт', () async {
      final FakeGenerationPort generation = FakeGenerationPort(
        baseBuilder: (GenerationInvocation invocation) => <UiceCard>[
          const UiceCard(
            front: 'Фотосинтез — это {{процесс}} преобразования энергии',
            back: 'процесс',
          ),
        ],
      );
      final FakeCriticPort critic = FakeCriticPort();
      await _orchestrator(
        generation,
        critic,
      ).run(_request(_definitionsDocument, 'Сделай карточки в виде Cloze'));
      final GenerationInvocation invocation = generation.invocations.first;
      expect(invocation.constraints.forcedCardFormat, CardFormat.cloze);
      expect(invocation.mode, GenerationMode.clozeOnly);
      expect(invocation.prompt, contains('card_type "cloze"'));
      expect(invocation.prompt, contains('{{c1::…}}'));
    });

    test(
      '6. только формулы без цифр + Q/A: 0 LLM, числа отфильтрованы',
      () async {
        final FakeGenerationPort generation = FakeGenerationPort();
        final FakeCriticPort critic = FakeCriticPort();
        final UiceCompleted result =
            await _orchestrator(generation, critic).run(
              _request(_qaDocument, 'Только формулы, без цифр'),
            ) as UiceCompleted;
        expect(result.llmCalls, 0);
        expect(generation.generateCalls, 0);
        expect(result.cards.length, 1);
        expect(result.cards.single.back, 'E = mc^2.');
        expect(
          result.parsed.filterMask.excludedFromGoldPlan,
          contains(ConceptType.numeric),
        );
      },
    );

    test('12. таблица сравнений: пары по ячейкам без LLM', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      final UiceCompleted result = await _orchestrator(generation, critic).run(
        _request(_tableDocument, 'Сопоставь даты и события'),
      ) as UiceCompleted;
      expect(result.llmCalls, 0);
      expect(result.cards.length, 6);
      expect(result.cards.any((c) => c.back == '1066'), isTrue);
    });

    test('15. код дословно: детерминированные карточки, 0 LLM', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      final UiceCompleted result = await _orchestrator(generation, critic).run(
        _request(
          _codeDocument,
          'Сделай карточки по синтаксису функции add дословно',
        ),
      ) as UiceCompleted;
      expect(result.llmCalls, 0);
      expect(result.cards.length, 1);
      expect(result.cards.single.back, contains('return a + b;'));
      expect(_codeDocument.contains(result.cards.single.back), isTrue);
    });
  });

  group('UICE · область и стиль', () {
    test('3. scope исключает первые два сегмента из Gold-плана', () async {
      final List<ConceptRef> gold = <ConceptRef>[
        const ConceptRef(
          id: 'g1',
          text: 'Первый факт',
          type: ConceptType.definition,
          anchor: 'общие сведения',
          segmentIndex: 1,
        ),
        const ConceptRef(
          id: 'g2',
          text: 'Формула',
          type: ConceptType.formula,
          anchor: 'F = m * a',
          segmentIndex: 2,
        ),
        const ConceptRef(
          id: 'g3',
          text: 'Определение',
          type: ConceptType.definition,
          anchor: 'фотосинтез — это процесс',
          segmentIndex: 3,
        ),
      ];
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      final UiceCompleted result = await _orchestrator(generation, critic).run(
        _request(
          _threeChapters,
          'Игнорируй первые 2 раздела, делай только по третьему',
          cards: 3,
          gold: gold,
        ),
      ) as UiceCompleted;
      expect(result.filteredGoldPlan.every((c) => c.segmentIndex == 3), isTrue);
      expect(
        generation.invocations.first.constraints.scope.excludeSegments,
        <int>{1, 2},
      );
      expect(generation.repairCalls, greaterThan(0));
      for (final GenerationInvocation invocation in generation.invocations) {
        if (invocation.isRepair) {
          expect(invocation.repairTarget!.segmentIndex, 3);
        }
      }
    });

    test('4. защита лабораторной: мета-вопросы разрешены в промпте', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      await _orchestrator(generation, critic).run(
        _request(
          _definitionsDocument,
          'Сделай вопросы для защиты лабораторной',
        ),
      );
      final GenerationInvocation invocation = generation.invocations.first;
      expect(invocation.constraints.allowMetaQuestions, isTrue);
      expect(invocation.prompt, contains('МЕТА-ВОПРОСЫ РАЗРЕШЕНЫ'));
    });

    test('7. eli5: стиль в промпте и режим', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      await _orchestrator(
        generation,
        critic,
      ).run(_request(_definitionsDocument, 'Объясни как 5-летнему'));
      final GenerationInvocation invocation = generation.invocations.first;
      expect(invocation.mode, GenerationMode.eli5);
      expect(invocation.prompt, contains('как пятилетнему'));
    });

    test('8. только на английском: язык сохраняется', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      await _orchestrator(generation, critic).run(
        _request(_definitionsDocument, 'Только на английском без перевода'),
      );
      final GenerationInvocation invocation = generation.invocations.first;
      expect(
        invocation.constraints.languagePolicy,
        LanguagePolicy.keepOriginal,
      );
      expect(invocation.prompt, contains('пиши на языке материала'));
    });
  });

  group('UICE · остановки до LLM', () {
    test('9. карточки без слов: 0 вызовов генерации и критика', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      final UiceOutcome outcome = await _orchestrator(
        generation,
        critic,
      ).run(_request(_definitionsDocument, 'Карточки без слов'));
      expect(outcome, isA<UiceRejected>());
      expect(outcome.llmCalls, 0);
      expect(generation.generateCalls, 0);
      expect(critic.calls, 0);
    });

    test('10. несуществующая глава: 0 вызовов', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      final UiceOutcome outcome = await _orchestrator(
        generation,
        critic,
      ).run(_request(_threeChapters, 'Сделай карточки по главе 99'));
      expect(outcome, isA<UiceRejected>());
      expect(outcome.llmCalls, 0);
      expect(generation.generateCalls, 0);
      expect(critic.calls, 0);
    });

    test('11. перевод документа: 0 вызовов', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      final UiceOutcome outcome = await _orchestrator(
        generation,
        critic,
      ).run(_request(_definitionsDocument, 'Переведи документ'));
      expect(outcome, isA<UiceRejected>());
      expect(outcome.llmCalls, 0);
      expect(generation.generateCalls, 0);
      expect(critic.calls, 0);
    });

    test('17. allowed ∩ forbidden: 0 вызовов', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      final UiceOutcome outcome = await _orchestrator(
        generation,
        critic,
      ).run(_request(_definitionsDocument, 'Только формулы и без формул'));
      expect(outcome, isA<UiceRejected>());
      expect(outcome.llmCalls, 0);
      expect(generation.generateCalls, 0);
      expect(critic.calls, 0);
    });
  });

  group('UICE · число карточек', () {
    test('13. ровно 15: избыток обрезается с приоритетом широких', () async {
      final List<UiceCard> base = <UiceCard>[
        for (var index = 0; index < 10; index++)
          UiceCard(
            front: 'широкий $index',
            back: 'ответ $index',
            type: ConceptType.definition,
            sourceExcerpt: 'определение $index',
          ),
        for (var index = 0; index < 10; index++)
          UiceCard(
            front: 'узкий $index',
            back: 'число $index',
            type: ConceptType.numeric,
            sourceExcerpt: 'число $index',
          ),
      ];
      final FakeGenerationPort generation = FakeGenerationPort(
        baseBuilder: (GenerationInvocation invocation) => base,
      );
      final FakeCriticPort critic = FakeCriticPort();
      final UiceCompleted result = await _orchestrator(generation, critic).run(
        _request(
          _definitionsDocument,
          'Сделай ровно 15 карточек',
          cards: 15,
          gold: const <ConceptRef>[],
        ),
      ) as UiceCompleted;
      expect(result.cards.length, 15);
      expect(result.cards.where((c) => c.isBroad).length, 10);
      expect(result.shortfall, 0);
    });

    test(
      '13b. недобор до exact фиксируется как shortfall, без выдумок',
      () async {
        final FakeGenerationPort generation = FakeGenerationPort(
          baseBuilder: (GenerationInvocation invocation) => <UiceCard>[
            for (var index = 0; index < 5; index++)
              UiceCard(
                front: 'факт $index',
                back: 'ответ $index',
                type: ConceptType.definition,
              ),
          ],
        );
        final FakeCriticPort critic = FakeCriticPort();
        final UiceCompleted result =
            await _orchestrator(generation, critic).run(
              _request(
                _definitionsDocument,
                'Сделай ровно 8 карточек',
                cards: 8,
                gold: const <ConceptRef>[],
              ),
            ) as UiceCompleted;
        expect(result.cards.length, 5);
        expect(result.shortfall, 3);
      },
    );

    test('14. только сложные: тривиальные и узкие не ремонтируются', () async {
      final FakeGenerationPort generation = FakeGenerationPort();
      final FakeCriticPort critic = FakeCriticPort();
      final UiceCompleted result = await _orchestrator(generation, critic).run(
        _request(
          _definitionsDocument,
          'Я уже всё знаю, нужны только сложные моменты',
          cards: 5,
          gold: const <ConceptRef>[
            ConceptRef(
              id: 'g-def',
              text: 'Определение',
              type: ConceptType.definition,
              anchor: 'Фотосинтез — это процесс',
            ),
            ConceptRef(
              id: 'g-trivia',
              text: 'Номер работы',
              type: ConceptType.trivia,
              anchor: 'работа 1',
            ),
            ConceptRef(
              id: 'g-num',
              text: 'Три этапа',
              type: ConceptType.numeric,
              anchor: 'три этапа',
            ),
          ],
        ),
      ) as UiceCompleted;
      expect(result.filteredGoldPlan.length, 2);
      expect(
        result.filteredGoldPlan.map((c) => c.type),
        isNot(contains(ConceptType.trivia)),
      );
      expect(generation.repairCalls, 1);
      expect(generation.invocations.last.repairTarget!.id, 'g-def');
    });
  });

  group('UICE · сегментный план и repair', () {
    test('16. разные режимы на сегментах одного документа', () async {
      const String document = '''
# Формулы
F = m * a.

# Текст
Фотосинтез — это процесс преобразования энергии.
''';
      final FakeGenerationPort generation = FakeGenerationPort(
        baseBuilder: (GenerationInvocation invocation) => <UiceCard>[
          UiceCard(
            front: 'сегмент ${invocation.segmentIndex}',
            back: 'ответ ${invocation.mode.name}',
          ),
        ],
      );
      final FakeCriticPort critic = FakeCriticPort();
      final UiceCompleted result = await _orchestrator(generation, critic).run(
        _request(
          document,
          'Сначала Cloze по формулам, потом обычные Q&A по остальному',
          cards: 4,
          gold: const <ConceptRef>[],
        ),
      ) as UiceCompleted;
      final List<GenerationInvocation> base = generation.invocations
          .where((i) => !i.isRepair)
          .toList();
      expect(base.length, 2);
      expect(base.map((i) => i.mode).toSet(), <GenerationMode>{
        GenerationMode.clozeOnly,
        GenerationMode.standardQA,
      });
      expect(result.cards.length, 2);
    });

    test(
      'repair: по одному концепту с reasoning, покрытие закрывается',
      () async {
        final List<ConceptRef> gold = <ConceptRef>[
          const ConceptRef(
            id: 'g1',
            text: 'Фотосинтез — это процесс',
            type: ConceptType.definition,
            anchor: 'Фотосинтез — это процесс',
          ),
          const ConceptRef(
            id: 'g2',
            text: 'F = m * a',
            type: ConceptType.formula,
            anchor: 'F = m * a',
          ),
          const ConceptRef(
            id: 'g3',
            text: 'Масса зависит от объёма',
            type: ConceptType.relation,
            anchor: 'Масса зависит от объёма',
          ),
        ];
        final FakeGenerationPort generation = FakeGenerationPort(
          baseBuilder: (GenerationInvocation invocation) => <UiceCard>[
            const UiceCard(
              front: 'Что такое фотосинтез?',
              back: 'Фотосинтез — это процесс',
              type: ConceptType.definition,
              sourceExcerpt: 'Фотосинтез — это процесс',
              conceptIds: <String>{'g1'},
            ),
          ],
        );
        final FakeCriticPort critic = FakeCriticPort();
        final UiceCompleted result =
            await _orchestrator(generation, critic).run(
              _request(
                _definitionsDocument,
                'Сделай карточки',
                cards: 3,
                gold: gold,
              ),
            ) as UiceCompleted;
        expect(generation.repairCalls, 2);
        final List<GenerationInvocation> repairs = generation.invocations
            .where((i) => i.isRepair)
            .toList();
        expect(repairs.every((i) => i.reasoningEnabled), isTrue);
        expect(repairs.map((i) => i.repairTarget!.id).toSet(), <String>{
          'g2',
          'g3',
        });
        expect(result.cards.length, 3);
        expect(result.coveragePlan!.targets, isEmpty);
        expect(result.llmCalls, 7);
      },
    );
  });

  test('дедупликация базы по front', () async {
    final FakeGenerationPort generation = FakeGenerationPort(
      baseBuilder: (GenerationInvocation invocation) => <UiceCard>[
        const UiceCard(front: 'Один вопрос', back: 'первый'),
        const UiceCard(front: 'один вопрос', back: 'второй'),
      ],
    );
    final FakeCriticPort critic = FakeCriticPort();
    final UiceCompleted result = await _orchestrator(generation, critic).run(
      _request(
        _definitionsDocument,
        'Сделай карточки',
        cards: 5,
        gold: const <ConceptRef>[],
      ),
    ) as UiceCompleted;
    expect(result.cards.length, 1);
  });
}
