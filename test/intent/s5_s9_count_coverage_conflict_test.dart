/// S5-P4.0d · RED — S9: «ровно N карточек, но покрой все M концептов».
///
/// Живой прогон S9 (`2026-12-11 13:45`, label `s5_p4_s9`) показал дефект:
/// запрос «Ровно 10 карточек, но покрой все 50 концептов» ушёл в генерацию
/// (10/10 карточек, ¥0.03), `reasonCode = null`, `confidence 0.97`. По контракту
/// S4 это конфликт `zeroCountFullCoverageConflict` — остановка до любого
/// платного вызова с `userMessage` и `suggestedFixes`.
///
/// Контракт (бриф S5-P4.0d-T):
/// 1. `UserHardConstraints.statedConceptCount` (`int?`) — сколько концептов
///    пользователь назвал сам в «покрой все M»; `null` — не названо;
/// 2. `IntentRouter` заполняет его числом из фразы («покрой все 50 концептов»,
///    «cover all 50 concepts», …); фраза без числа — `null`;
/// 3. `AmbiguityConflictValidator`: `exactCardCount != null &&
///    statedConceptCount != null && exactCardCount < statedConceptCount` →
///    `ValidationAmbiguous(zeroCountFullCoverageConflict)`; `N >= M` — ok;
///    `statedConceptCount == null` — ok.
///
/// Поля `statedConceptCount` ещё нет: оно читается через `dynamic`, а отсутствие
/// превращается в ассерт с внятным `reason`, а не в немой `NoSuchMethodError` —
/// красная фаза обязана показывать ожидаемое поведение (ретроспектива итерации
/// 0, AGENTS.md). Сети в файле нет: `UicePreflight` работает только правилами
/// (`IntentClassifierPort` не задан), поэтому платных вызовов быть не может.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/uice_preflight.dart';
import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/intent_router.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

const String _threeChapters = '''
# Глава 1
Первый раздел: общие сведения о предмете и его истории.

# Глава 2
Второй раздел: основные формулы и расчёты, например F = m * a.

# Глава 3
Третий раздел: определения и классификации, фотосинтез — это процесс.
''';

const String _requestCount10Coverage50 =
    'Ровно 10 карточек, но покрой все 50 концептов';
const String _requestCount10Coverage50En =
    'Exactly 10 cards, cover all 50 concepts';
const String _requestCount50Coverage50 =
    'Ровно 50 карточек, покрой все 50 концептов';
const String _requestCount10Only = 'Ровно 10 карточек';
const String _requestCoverageOnly = 'Покрой все концепты';

const DocumentStructureAnalyzer _analyzer = DocumentStructureAnalyzer();
const IntentRouter _router = IntentRouter();
const AmbiguityConflictValidator _validator = AmbiguityConflictValidator();
const UicePreflight _preflight = UicePreflight();

final DocumentStructureReport _document = _analyzer.analyze(_threeChapters);

/// Маркер «поля нет»: отличает отсутствие `statedConceptCount` от `null`.
final class _MissingField {
  const _MissingField();

  @override
  String toString() => '<поля statedConceptCount нет>';
}

const Object _missingField = _MissingField();

/// `statedConceptCount` через `dynamic`: поля пока нет, но файл компилируется.
Object? _statedConceptCount(UserHardConstraints constraints) {
  try {
    final dynamic dynamicConstraints = constraints;
    return dynamicConstraints.statedConceptCount;
  } on NoSuchMethodError {
    return _missingField;
  }
}

UserHardConstraints _constraintsFor(String request) =>
    _router.route(request, _document).constraints;

ValidationAmbiguous? _asAmbiguous(ValidationResult result) =>
    result is ValidationAmbiguous ? result : null;

/// Ждёт остановку `zeroCountFullCoverageConflict` с сообщением и подсказками.
void _expectConflict(
  ValidationResult result, {
  List<String> messageMustContain = const <String>[],
}) {
  final ValidationAmbiguous? ambiguous = _asAmbiguous(result);
  expect(
    ambiguous,
    isNotNull,
    reason:
        'ожидалось ValidationAmbiguous(zeroCountFullCoverageConflict): '
        '«ровно N карточек» при N меньше названного числа концептов M '
        'несовместимо с «покрой все M»; получено ${result.runtimeType}',
  );
  expect(
    ambiguous?.reasonCode.name,
    'zeroCountFullCoverageConflict',
    reason:
        'ожидалось reasonCode.name == zeroCountFullCoverageConflict, '
        'получено ${ambiguous?.reasonCode.name}',
  );
  final String message = ambiguous?.userMessage ?? '';
  expect(
    message.trim(),
    isNotEmpty,
    reason: 'userMessage обязан объяснить конфликт «ровно N» и «покрой M»',
  );
  for (final String fragment in messageMustContain) {
    expect(
      message,
      contains(fragment),
      reason:
          'userMessage обязан назвать оба числа конфликта: нет «$fragment» '
          'в «$message»',
    );
  }
  final List<String> fixes = ambiguous?.suggestedFixes ?? const <String>[];
  expect(
    fixes,
    isNotEmpty,
    reason: 'suggestedFixes обязан дать выбор: ровно N карточек ИЛИ покрытие всех M',
  );
  for (final String fix in fixes) {
    expect(fix.trim(), isNotEmpty, reason: 'пустая подсказка в suggestedFixes');
  }
}

/// Ждёт, что валидатор не остановил запрос.
void _expectOk(ValidationResult result, {required String scenario}) {
  final String detail = result is ValidationAmbiguous
      ? ' (${result.reasonCode.name})'
      : '';
  expect(
    result,
    isA<ValidationOk>(),
    reason: '$scenario — не конфликт; получено ${result.runtimeType}$detail',
  );
}

/// Запрос production-пути: непустые пожелания + непустой документ.
GenerationRunRequest _runRequest(String wishes) {
  return GenerationRunRequest(
    documents: <ParsedDocument>[
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: 'article.txt',
        text: _threeChapters,
        sections: <ParsedSection>[
          ParsedSection(start: 0, end: _threeChapters.length),
        ],
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-flash'),
    deckName: 'S9 count/coverage',
    wishes: wishes,
    requestedCards: 20,
  );
}

void main() {
  group('S9 · «ровно N карточек» против «покрой все M концептов»', () {
    test('1. «Ровно 10 карточек, но покрой все 50 концептов» → '
        'zeroCountFullCoverageConflict', () {
      final UserHardConstraints constraints = _constraintsFor(
        _requestCount10Coverage50,
      );

      expect(
        constraints.exactCardCount,
        10,
        reason:
            'роутер обязан разобрать «Ровно 10 карточек» в '
            'exactCardCount = 10; получено ${constraints.exactCardCount}',
      );
      expect(
        _statedConceptCount(constraints),
        50,
        reason:
            'UserHardConstraints.statedConceptCount должен появиться '
            '(S5-P4.0d §1) и роутер обязан заполнить его числом из фразы '
            '«покрой все 50 концептов» (S5-P4.0d §2); получено '
            '${_statedConceptCount(constraints)}',
      );

      _expectConflict(
        _validator.validate(constraints, _document),
        messageMustContain: const <String>['10', '50'],
      );
    });

    test('2. «Exactly 10 cards, cover all 50 concepts» → тот же код', () {
      final UserHardConstraints constraints = _constraintsFor(
        _requestCount10Coverage50En,
      );

      expect(
        constraints.exactCardCount,
        10,
        reason:
            'английский маркер точного числа тоже обязан разбираться в '
            'exactCardCount = 10; получено ${constraints.exactCardCount}',
      );
      expect(
        _statedConceptCount(constraints),
        50,
        reason:
            'маркер «cover all 50 concepts» обязан дать '
            'statedConceptCount = 50 (S5-P4.0d §2); получено '
            '${_statedConceptCount(constraints)}',
      );

      _expectConflict(_validator.validate(constraints, _document));
    });

    test('3. «Ровно 50 карточек, покрой все 50 концептов» → ValidationOk '
        '(N ≥ M)', () {
      final UserHardConstraints constraints = _constraintsFor(
        _requestCount50Coverage50,
      );

      expect(
        constraints.exactCardCount,
        50,
        reason:
            'роутер обязан разобрать «Ровно 50 карточек»; получено '
            '${constraints.exactCardCount}',
      );
      expect(
        _statedConceptCount(constraints),
        50,
        reason:
            '«покрой все 50 концептов» обязан дать statedConceptCount = 50; '
            'получено ${_statedConceptCount(constraints)}',
      );

      _expectOk(
        _validator.validate(constraints, _document),
        scenario: 'N = M = 50 (карточек не меньше названных концептов)',
      );
    });

    test('4. «Ровно 10 карточек» без coverage-фразы → ValidationOk', () {
      final UserHardConstraints constraints = _constraintsFor(
        _requestCount10Only,
      );

      expect(
        constraints.exactCardCount,
        10,
        reason:
            'роутер обязан разобрать «Ровно 10 карточек»; получено '
            '${constraints.exactCardCount}',
      );
      expect(
        _statedConceptCount(constraints),
        isNull,
        reason:
            'без фразы о покрытии число концептов не названо — '
            'statedConceptCount обязан быть null (S5-P4.0d §1–§2); получено '
            '${_statedConceptCount(constraints)}',
      );

      _expectOk(
        _validator.validate(constraints, _document),
        scenario: 'точное число без требования покрытия',
      );
    });

    test('5. «Покрой все концепты» без числа → ValidationOk', () {
      final UserHardConstraints constraints = _constraintsFor(
        _requestCoverageOnly,
      );

      expect(
        constraints.exactCardCount,
        isNull,
        reason:
            'в запросе нет точного числа карточек; получено '
            '${constraints.exactCardCount}',
      );
      expect(
        _statedConceptCount(constraints),
        isNull,
        reason:
            'фраза покрытия без числа не даёт M — конфликт недоказуем, '
            'statedConceptCount обязан быть null (S5-P4.0d §2); получено '
            '${_statedConceptCount(constraints)}',
      );

      _expectOk(
        _validator.validate(constraints, _document),
        scenario: 'покрытие без числа концептов (нельзя доказать конфликт)',
      );
    });
  });

  group('S9 · UicePreflight (production-путь, 0 платных вызовов)', () {
    test('6. запрос №1: decision.rejected = zeroCountFullCoverageConflict, '
        '0 карточек', () async {
      final UicePreflightDecision decision = await _preflight.evaluate(
        _runRequest(_requestCount10Coverage50),
      );

      expect(
        decision.bypass,
        isFalse,
        reason:
            'в запросе есть явные маркеры (ровно 10 карточек + число '
            'концептов), поэтому UICE обязан принять решение, а не bypass',
      );
      final ValidationAmbiguous? rejected = decision.rejected;
      expect(
        rejected,
        isNotNull,
        reason:
            'preflight обязан остановить запрос до P-пути и LLM '
            '(live S9: генерация пошла, reasonCode = null); получено '
            'rejected = ${rejected?.reasonCode.name}, '
            'directCards = ${decision.directCards?.length}',
      );
      expect(
        rejected?.reasonCode.name,
        'zeroCountFullCoverageConflict',
        reason:
            'ожидалось reasonCode.name == zeroCountFullCoverageConflict, '
            'получено ${rejected?.reasonCode.name}',
      );
      expect(
        rejected?.suggestedFixes ?? const <String>[],
        isNotEmpty,
        reason: 'остановка preflight обязана нести suggestedFixes для UI',
      );

      final List<GeneratedCard> cards =
          decision.directCards ?? const <GeneratedCard>[];
      expect(
        cards,
        isEmpty,
        reason:
            'при остановке preflight не создаёт ни direct-карточек, ни '
            'вызовов модели: ожидалось 0 карточек, получено ${cards.length}',
      );
    });
  });
}
