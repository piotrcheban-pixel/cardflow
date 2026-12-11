/// S5-P4.1c · RED — `buildIntentPreview`: данные листа «Что я понял» (Ц5).
///
/// Контракт S5-P4.1-T:
/// `IntentPreview buildIntentPreview({required String requestText, required
/// String documentText})` = `IntentRouter().route()` →
/// `DocumentStructureAnalyzer.analyze()` → `AmbiguityConflictValidator.validate()`;
/// для `mode == directExtractionMatching` пары строит
/// `PairingPipeline().buildPairs(report, pattern)`.
///
/// Контракт правки S5-P4.1b-T (`orchestration/orch3/briefs/S5-P4.1b-T.md`):
/// * `IntentPreview.notApplicable` — `true`, когда `documentText` пуст/без
///   текста (production-preflight в этом случае делает bypass): `validation`
///   — `ValidationOk` (ложного `outOfScopeRange` нет), пары не строятся.
///
/// Контракт правки S5-P4.1c (Review B, фикс 2):
/// * `buildIntentPreview(..., int? requestedCards)` — N из поля «количество»
///   **не подменяет** `constraints.exactCardCount` для валидатора. Значение
///   живёт отдельным полем `IntentPreview.requestedCards`, а `constraints`
///   остаются разбором текста запроса: вердикт валидатора считается по
///   числам из текста, чип листа — по `requestedCards`.
///
/// **Честная фиксация RED (S5-P4.1c):** на дереве уже есть `notApplicable`
/// и параметр `requestedCards`, но нет поля `IntentPreview.requestedCards`.
/// Тесты ниже дают compile-level RED по `preview.requestedCards` (бриф §RED
/// это разрешает; прецедент — S5-P4.1-T): поведенческие проверки
/// (`exactCardCount` из текста, конфликт из текста) станут ассертами, как
/// только поле появится. Документы — программные фикстуры (ADR-010),
/// файлов нет.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/document/pairing_pipeline.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';
import 'package:tezo/ui/generation/intent_preview_service.dart';

/// Статья с формулами: «только формулы» находит материал.
const String _formulaArticle = '''
# Глава 1
E = mc^2 — закон сохранения энергии.

# Глава 2
F = m * a — второй закон Ньютона.
''';

/// Нейтральная статья: главы без пар «вопрос → ответ».
const String _article = '''
# Глава 1
Фотосинтез — это процесс преобразования энергии света в химическую энергию.

# Глава 2
Масса зависит от объёма тела.
''';

/// Документ «вопросы сначала, ответы в конце» (fixture ADR-010).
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

void main() {
  test('«Только формулы» на тексте с формулами: allowed непуст, ok', () {
    final IntentPreview preview = buildIntentPreview(
      requestText: 'Только формулы',
      documentText: _formulaArticle,
    );

    expect(
      preview.constraints.allowedContentTypes,
      isNotEmpty,
      reason: '«только формулы» — явное ограничение по типу содержимого',
    );
    expect(
      preview.constraints.allowedContentTypes,
      contains(ContentTypeConstraint.formulas),
    );
    expect(
      preview.validation,
      isA<ValidationOk>(),
      reason: 'ограничение непротиворечиво — валидация проходит',
    );
  });

  test('«Ровно 10 карточек, но покрой все 50 концептов»: '
      'zeroCountFullCoverageConflict', () {
    final IntentPreview preview = buildIntentPreview(
      requestText: 'Ровно 10 карточек, но покрой все 50 концептов',
      documentText: _article,
    );

    final ValidationResult validation = preview.validation;
    expect(
      validation,
      isA<ValidationAmbiguous>(),
      reason: 'взаимоисключающие требования к объёму — остановка до запуска',
    );
    final ValidationAmbiguous ambiguous = validation as ValidationAmbiguous;
    expect(
      ambiguous.reasonCode,
      ValidationReasonCode.zeroCountFullCoverageConflict,
    );
    expect(ambiguous.userMessage.trim(), isNotEmpty);
    expect(
      ambiguous.suggestedFixes,
      isNotEmpty,
      reason: 'баннер «Что я понял» показывает подсказки «как исправить»',
    );
  });

  test('«Переведи документ»: outOfDomainIntent', () {
    final IntentPreview preview = buildIntentPreview(
      requestText: 'Переведи документ',
      documentText: _article,
    );

    final ValidationResult validation = preview.validation;
    expect(validation, isA<ValidationAmbiguous>());
    expect(
      (validation as ValidationAmbiguous).reasonCode,
      ValidationReasonCode.outOfDomainIntent,
      reason: 'перевод — не генерация карточек',
    );
  });

  test('extraction-документ: пары «вопрос → ответ» непусты и дословны', () {
    final IntentPreview preview = buildIntentPreview(
      requestText: 'Извлеки вопросы и ответы дословно verbatim',
      documentText: _qaDocument,
    );

    expect(
      preview.mode,
      GenerationMode.directExtractionMatching,
      reason: '«извлеки … дословно» — детерминированное извлечение',
    );
    expect(preview.validation, isA<ValidationOk>());
    expect(
      preview.pairs,
      isNotEmpty,
      reason: 'для Q/A-документа пары строит PairingPipeline',
    );
    for (final QaBlockPair pair in preview.pairs) {
      expect(pair.questionRaw.trim(), isNotEmpty);
      expect(pair.answerRaw.trim(), isNotEmpty);
      expect(
        _qaDocument.contains(pair.answerRaw.trim()),
        isTrue,
        reason: 'ответ пары обязан быть дословной подстрокой материала',
      );
    }
  });

  group('S5-P4.1b · notApplicable (preflight-parity, D-043)', () {
    test('пустой documentText: ValidationOk вместо ложного outOfScopeRange', () {
      final IntentPreview preview = buildIntentPreview(
        requestText: 'Сделай карточки по главе 99',
        documentText: '',
      );

      expect(
        preview.notApplicable,
        isTrue,
        reason:
            'текста документа нет — preflight делает bypass, лист не блокирует',
      );
      expect(
        preview.validation,
        isA<ValidationOk>(),
        reason: 'главы 99 не существует только потому, что нет документа',
      );
      expect(preview.pairs, isEmpty, reason: 'карточки не строятся: пар нет');
    });

    test('documentText из одних пробелов — тоже «текста нет»', () {
      final IntentPreview preview = buildIntentPreview(
        requestText: 'Сделай карточки по главе 99',
        documentText: '   \n\t\n  ',
      );

      expect(preview.notApplicable, isTrue);
      expect(preview.validation, isA<ValidationOk>());
      expect(preview.pairs, isEmpty);
    });

    test(
      'непустой документ: notApplicable false, проверка области работает',
      () {
        final IntentPreview preview = buildIntentPreview(
          requestText: 'Сделай карточки по главе 99',
          documentText: _article,
        );

        expect(
          preview.notApplicable,
          isFalse,
          reason: 'текст есть — preflight работает штатно',
        );
        final ValidationResult validation = preview.validation;
        expect(validation, isA<ValidationAmbiguous>());
        expect(
          (validation as ValidationAmbiguous).reasonCode,
          ValidationReasonCode.outOfScopeRange,
          reason: 'в статье две главы, главы 99 не существует',
        );
      },
    );
  });

  group(
    'S5-P4.1c · requestedCards не подменяет constraints.exactCardCount',
    () {
      test(
        'N из поля «количество» — отдельное поле; ограничения — из текста',
        () {
          final IntentPreview preview = buildIntentPreview(
            requestText: 'Ровно 7 карточек по теме энтропии',
            documentText: _article,
            requestedCards: 20,
          );

          expect(
            preview.requestedCards,
            20,
            reason: 'N из поля «количество» хранится в preview.requestedCards',
          );
          expect(
            preview.constraints.exactCardCount,
            7,
            reason:
                'ограничение запроса остаётся текстовым: «ровно 7 карточек»',
          );
          expect(
            preview.validation,
            isA<ValidationOk>(),
            reason: 'валидатор видит текст (7 карточек), а не 20 из поля',
          );
        },
      );

      test('конфликт из текста: «ровно 10» + «покрой все 50» при '
          'requestedCards 10', () {
        final IntentPreview preview = buildIntentPreview(
          requestText: 'Ровно 10 карточек, покрой все 50 концептов',
          documentText: _article,
          requestedCards: 10,
        );

        expect(preview.requestedCards, 10);
        expect(
          preview.constraints.exactCardCount,
          10,
          reason: 'число из текста «ровно 10 карточек» остаётся ограничением',
        );

        final ValidationResult validation = preview.validation;
        expect(
          validation,
          isA<ValidationAmbiguous>(),
          reason: 'взаимоисключающие требования к объёму остановят запуск',
        );
        final ValidationAmbiguous ambiguous = validation as ValidationAmbiguous;
        expect(
          ambiguous.reasonCode,
          ValidationReasonCode.zeroCountFullCoverageConflict,
          reason: 'причина конфликта — из текста запроса',
        );
        expect(ambiguous.userMessage, contains('10'));
        expect(ambiguous.userMessage, contains('50'));
        expect(ambiguous.suggestedFixes, isNotEmpty);
      });

      test('requestedCards 100 не снимает текстовый конфликт «10 < 50»', () {
        final IntentPreview preview = buildIntentPreview(
          requestText: 'Ровно 10 карточек, покрой все 50 концептов',
          documentText: _article,
          requestedCards: 100,
        );

        expect(
          preview.requestedCards,
          100,
          reason: 'поле «количество» равно 100 и остаётся отдельным полем',
        );
        expect(
          preview.constraints.exactCardCount,
          10,
          reason: '100 из поля не заменяет «ровно 10» в ограничениях',
        );

        final ValidationResult validation = preview.validation;
        expect(
          validation,
          isA<ValidationAmbiguous>(),
          reason: 'валидатор обязан считать по тексту, а не по полю формы',
        );
        final ValidationAmbiguous ambiguous = validation as ValidationAmbiguous;
        expect(
          ambiguous.reasonCode,
          ValidationReasonCode.zeroCountFullCoverageConflict,
        );
        expect(
          ambiguous.userMessage,
          contains('ровно 10 карточек'),
          reason: 'в сообщении — число из текста, а не 100 из поля',
        );
        expect(ambiguous.userMessage, contains('50 концептов'));
      });
    },
  );
}
