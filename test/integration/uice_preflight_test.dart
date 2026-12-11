/// Тесты production-preflight UICE: 0 LLM на остановках и direct extraction.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/uice_preflight.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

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

const String _code = '''
# Код
```dart
int add(int a, int b) {
  return a + b;
}
```
''';

GenerationRunRequest _request(String text, String wishes) {
  return GenerationRunRequest(
    documents: <ParsedDocument>[
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: 'doc.txt',
        text: text,
        sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-flash'),
    deckName: 'UICE',
    wishes: wishes,
    requestedCards: 20,
  );
}

void main() {
  const UicePreflight preflight = UicePreflight();

  test('пустые пожелания: UICE не применяется (baseline-байты)', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request(_article, ''),
    );
    expect(decision.bypass, isTrue);
    expect(decision.rulesBlock, isNull);
    expect(decision.directCards, isNull);
  });

  test(
    'обычный запрос без маркеров: bypass, поведение TEZO не меняется',
    () async {
      final UicePreflightDecision decision = await preflight.evaluate(
        _request(_article, 'Сделай хорошие карточки для повторения'),
      );
      expect(decision.bypass, isTrue);
      expect(decision.rejected, isNull);
    },
  );

  test('«карточки без слов»: остановка до LLM', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request(_article, 'Карточки без слов'),
    );
    expect(decision.rejected, isNotNull);
    expect(decision.directCards, isNull);
    expect(decision.rejected!.reasonCode.name, 'contradictoryFormat');
  });

  test('«переведи документ»: остановка до LLM с OUT_OF_DOMAIN', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request(_article, 'Переведи документ'),
    );
    expect(decision.rejected, isNotNull);
    expect(decision.rejected!.reasonCode.name, 'outOfDomainIntent');
  });

  test('Q/A + «только формулы, без цифр»: direct cards без LLM', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request(_qaDocument, 'Только формулы, без цифр'),
    );
    expect(decision.directCards, isNotNull);
    expect(decision.directCards!.length, 1);
    expect(decision.directCards!.single.back, 'E = mc^2.');
    expect(
      decision.filterMask.excludedFromGoldPlan,
      contains(ConceptType.numeric),
    );
  });

  test('только формулы: <rules> и маска без direct extraction', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request(_article, 'Только формулы, никаких текстовых вопросов'),
    );
    expect(decision.directCards, isNull);
    expect(decision.rulesBlock, isNotNull);
    expect(decision.rulesBlock, contains('[HARD CONSTRAINT]'));
    expect(decision.rulesBlock, contains('РАЗРЕШЕНО ТОЛЬКО'));
    expect(
      decision.rulesBlock!.split('\n'),
      isNot(contains('[BASE TEMPLATE]')),
      reason: 'базовый шаблон в <rules> не вставляется',
    );
    expect(
      decision.filterMask.excludedFromGoldPlan,
      contains(ConceptType.definition),
    );
  });

  test('ровно 15: правило точного числа в <rules>', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request(_article, 'Сделай ровно 15 карточек'),
    );
    expect(
      decision.rulesBlock,
      contains('ЧИСЛО КАРТОЧЕК: пользователь просит 15'),
    );
  });

  test('глава 99: остановка OUT_OF_SCOPE до LLM', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request(_article, 'Сделай карточки по главе 99'),
    );
    expect(decision.rejected, isNotNull);
    expect(decision.rejected!.reasonCode.name, 'outOfScopeRange');
  });

  test('код дословно: direct cards, код остаётся подстрокой', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request(_code, 'Сделай карточки по синтаксису функции add дословно'),
    );
    expect(decision.directCards, isNotNull);
    expect(decision.directCards, isNotEmpty);
    for (final card in decision.directCards!) {
      expect(_code.contains(card.back), isTrue);
    }
  });

  test('copyWith несёт mask/rules/intent в P-путь', () {
    final GenerationRunRequest request = _request(_article, 'Только формулы');
    final GenerationRunRequest copy = request.copyWith(
      filterMask: const FilterMask(
        excludedFromGoldPlan: <ConceptType>{ConceptType.numeric},
      ),
      rulesBlock: '<rules>',
    );
    expect(copy.filterMask.excludedFromGoldPlan, contains(ConceptType.numeric));
    expect(copy.rulesBlock, '<rules>');
    expect(copy.documents, same(request.documents));
    expect(copy.wishes, request.wishes);
  });
}
