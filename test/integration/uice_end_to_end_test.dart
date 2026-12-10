/// E2E-сценарии UICE: от сырого текста запроса и документа до карточек/ошибки.
///
/// DeepSeek заменён мок-портом (без сети и живых трат): порт эмулирует ответ
/// модели, а весь остальной поток — реальный (IntentRouter, анализатор,
/// валидатор, pairing, промпт, Coverage-Repair, критик).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/generation/generation_orchestrator.dart';
import 'package:tezo/core/intent/filter_mask.dart';

import '../generation/uice_fakes.dart';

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

const String _article = '''
# Глава 1
Фотосинтез — это процесс преобразования энергии света в химическую энергию.

# Глава 2
F = m * a — второй закон Ньютона.

# Глава 3
Масса зависит от объёма тела.
''';

const String _table = '''
# Сравнение событий
| Событие | Дата | Значение |
|---|---|---|
| Битва при Гастингсе | 1066 | Нормандское завоевание |
| Открытие Америки | 1492 | Колумб |
| Полёт Гагарина | 1961 | Первый человек в космосе |
''';

const String _code = '''
# Код
```dart
int add(int a, int b) {
  return a + b;
}
```
''';

GenerationOrchestrator _orchestrator(
  FakeGenerationPort generation,
  FakeCriticPort critic,
) {
  return GenerationOrchestrator(generationPort: generation, criticPort: critic);
}

void main() {
  test('e2e 1: Q/A документ + «только формулы, без цифр» — 0 LLM', () async {
    final FakeGenerationPort generation = FakeGenerationPort();
    final FakeCriticPort critic = FakeCriticPort();
    final UiceCompleted outcome = await _orchestrator(generation, critic).run(
      const UiceRequest(
        rawText: _qaDocument,
        userRequest: 'Только формулы, без цифр',
        requestedCards: 10,
      ),
    ) as UiceCompleted;
    expect(outcome.llmCalls, 0);
    expect(outcome.cards.length, 1);
    expect(outcome.cards.single.back, 'E = mc^2.');
    expect(outcome.cards.single.type, ConceptType.formula);
  });

  test('e2e 2: ровно 15 карточек соблюдается при избытке', () async {
    final FakeGenerationPort generation = FakeGenerationPort(
      baseBuilder: (GenerationInvocation invocation) => <UiceCard>[
        for (var index = 0; index < 20; index++)
          UiceCard(
            front: 'вопрос $index',
            back: 'ответ $index',
            type: index < 10 ? ConceptType.definition : ConceptType.numeric,
          ),
      ],
    );
    final FakeCriticPort critic = FakeCriticPort();
    final UiceCompleted outcome = await _orchestrator(generation, critic).run(
      const UiceRequest(
        rawText: _article,
        userRequest: 'Сделай ровно 15 карточек',
        requestedCards: 15,
        goldPlan: <ConceptRef>[],
      ),
    ) as UiceCompleted;
    expect(outcome.cards.length, 15);
    expect(outcome.cards.where((c) => c.isBroad).length, 10);
    expect(outcome.llmCalls, greaterThan(0));
  });

  test('e2e 3: scope — карточки только по третьему разделу', () async {
    final List<ConceptRef> gold = <ConceptRef>[
      const ConceptRef(
        id: 'g1',
        text: 'Определение фотосинтеза',
        type: ConceptType.definition,
        anchor: 'Фотосинтез — это процесс',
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
        text: 'Зависимость',
        type: ConceptType.relation,
        anchor: 'Масса зависит от объёма',
        segmentIndex: 3,
      ),
    ];
    final FakeGenerationPort generation = FakeGenerationPort(
      baseBuilder: (GenerationInvocation invocation) => <UiceCard>[
        const UiceCard(
          front: 'От чего зависит масса?',
          back: 'Масса зависит от объёма',
          type: ConceptType.relation,
          sourceExcerpt: 'Масса зависит от объёма',
          conceptIds: <String>{'g3'},
        ),
      ],
    );
    final FakeCriticPort critic = FakeCriticPort();
    final UiceCompleted outcome = await _orchestrator(generation, critic).run(
      UiceRequest(
        rawText: _article,
        userRequest: 'Игнорируй первые 2 раздела, делай только по третьему',
        requestedCards: 3,
        goldPlan: gold,
      ),
    ) as UiceCompleted;
    expect(outcome.filteredGoldPlan.length, 1);
    expect(outcome.filteredGoldPlan.single.id, 'g3');
    expect(generation.repairCalls, 0);
    expect(outcome.cards.single.back, contains('Масса зависит'));
  });

  test('e2e 4: «карточки без слов» — ошибка без единого вызова LLM', () async {
    final FakeGenerationPort generation = FakeGenerationPort();
    final FakeCriticPort critic = FakeCriticPort();
    final UiceOutcome outcome = await _orchestrator(generation, critic).run(
      const UiceRequest(rawText: _article, userRequest: 'Карточки без слов'),
    );
    expect(outcome, isA<UiceRejected>());
    expect(outcome.llmCalls, 0);
    expect(generation.generateCalls, 0);
    expect(critic.calls, 0);
    expect(outcome.audit.join(' '), contains('llm_calls=0'));
  });

  test('e2e 5: «переведи документ» — OUT_OF_DOMAIN без вызовов', () async {
    final FakeGenerationPort generation = FakeGenerationPort();
    final FakeCriticPort critic = FakeCriticPort();
    final UiceOutcome outcome = await _orchestrator(generation, critic).run(
      const UiceRequest(rawText: _article, userRequest: 'Переведи документ'),
    );
    expect(outcome, isA<UiceRejected>());
    expect(outcome.llmCalls, 0);
    expect(generation.generateCalls, 0);
  });

  test('e2e 6: код дословно — карточка без перефразирования, 0 LLM', () async {
    final FakeGenerationPort generation = FakeGenerationPort();
    final FakeCriticPort critic = FakeCriticPort();
    final UiceCompleted outcome = await _orchestrator(generation, critic).run(
      const UiceRequest(
        rawText: _code,
        userRequest: 'Сделай карточки по синтаксису функции add дословно',
      ),
    ) as UiceCompleted;
    expect(outcome.llmCalls, 0);
    expect(outcome.cards, isNotEmpty);
    for (final UiceCard card in outcome.cards) {
      expect(_code.contains(card.back), isTrue);
    }
  });

  test('e2e 7: таблица сравнений — пары по ячейкам', () async {
    final FakeGenerationPort generation = FakeGenerationPort();
    final FakeCriticPort critic = FakeCriticPort();
    final UiceCompleted outcome = await _orchestrator(generation, critic).run(
      const UiceRequest(
        rawText: _table,
        userRequest: 'Сопоставь даты и события',
      ),
    ) as UiceCompleted;
    expect(outcome.llmCalls, 0);
    expect(outcome.cards.length, 6);
    expect(outcome.cards.map((c) => c.back), contains('1066'));
  });

  test('e2e 8: сегментный план — cloze + обычные Q&A', () async {
    final FakeGenerationPort generation = FakeGenerationPort(
      baseBuilder: (GenerationInvocation invocation) => <UiceCard>[
        UiceCard(front: 'сегмент ${invocation.segmentIndex}', back: 'ответ'),
      ],
    );
    final FakeCriticPort critic = FakeCriticPort();
    final UiceCompleted outcome = await _orchestrator(generation, critic).run(
      const UiceRequest(
        rawText: _article,
        userRequest:
            'Сначала Cloze по формулам, потом обычные Q&A по остальному',
        requestedCards: 4,
        goldPlan: <ConceptRef>[],
      ),
    ) as UiceCompleted;
    expect(outcome.cards.length, 3);
    expect(generation.invocations.where((i) => !i.isRepair).length, 3);
  });
}
