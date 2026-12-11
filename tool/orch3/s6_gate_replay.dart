/// S7-P6.1 · Offline-реплей `ContentTypeGate` после смены семантики `allowed`.
///
/// Зачем. С P6.1 `allowed` — «≥1 allowed-детектор pass», а `definitionsOnly` в
/// `allowed` больше не жёсткий фильтр: карточка-формула проходит по `formulas`,
/// карточка-определение — по `definitionsOnly`. Реплей меряет это на снятых
/// карточках S6 (пожелание «Только формулы и определения»), не тратя деньги
/// второй раз: `cards.json` — ровно те карточки, что принял P-путь.
///
/// Отчёт `quality/s7_p6/gate_replay.json`:
/// * `strict` — гейт с `allowed {formulas, definitionsOnly}` (прод-путь, явный
///   оверрайд: роутер для этой фразы теряет «и определения»,
///   `intent_router.dart:341-367`);
/// * `union` — те же карточки, измеренные **раздельно**: `allowed {formulas}`,
///   `allowed {definitionsOnly}`, их объединение и проверка
///   `strict_equals_union` (OR-семантика обязана дать ровно объединение);
/// * `regression` — S0–S2: пустые constraints не должны отклонить ни одной
///   карточки (`ok=true`).
///
/// Live не запускает: только чтение `cards.json`, ни сети, ни ключей, ни
/// Flutter-тулчейна (`lib/core/` от Flutter не зависит).
///
/// Запуск: `fvm dart run tool/orch3/s6_gate_replay.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:tezo/core/intent/content_type_gate.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

/// Корень снимков качества (от корня репозитория — cwd прогона).
const String _qualityRoot = 'orchestration/orch3/quality';

/// Метка прогона S6 и его сценарий.
const String _s6Label = 's5_p4_s6';
const String _s6Scenario = 'bio';

/// Каталог отчёта P6.1 внутри [_qualityRoot].
const String _outputDir = 's7_p6';

/// Цель S6 по доле оставленных карточек (справочно, не гейт P6.1).
const double _s6TargetCompliantAfter = 0.90;

/// Прод-путь S6: формулы **или** определения одним множеством allowed.
const UserHardConstraints _strictConstraints = UserHardConstraints(
  allowedContentTypes: <ContentTypeConstraint>{
    ContentTypeConstraint.formulas,
    ContentTypeConstraint.definitionsOnly,
  },
);

/// Раздельный замер «формулы».
const UserHardConstraints _formulasAllowed = UserHardConstraints(
  allowedContentTypes: <ContentTypeConstraint>{ContentTypeConstraint.formulas},
);

/// Раздельный замер «определения».
const UserHardConstraints _definitionsAllowed = UserHardConstraints(
  allowedContentTypes: <ContentTypeConstraint>{
    ContentTypeConstraint.definitionsOnly,
  },
);

/// Регресс S0–S2: прогоны без ограничений на тип содержимого.
///
/// Метки — из карты интеграции S6-P5.1 и `briefs/S6-P5.1b-I.md`: S0 — три
/// сценария `s4_r0`, далее W4-прогоны `s5_w4_s0r1|s0r2|s1|s2`.
const List<_ReplayCase> _regressionCases = <_ReplayCase>[
  _ReplayCase('s4_r0', 'S0work5'),
  _ReplayCase('s4_r0', 'bio'),
  _ReplayCase('s4_r0', 'lab_all'),
  _ReplayCase('s5_w4_s0r1', 'S0work5'),
  _ReplayCase('s5_w4_s0r2', 'S0work5'),
  _ReplayCase('s5_w4_s1', 'bio'),
  _ReplayCase('s5_w4_s2', 'lab_all'),
];

/// Одна пара «метка прогона / сценарий» с файлом карточек.
final class _ReplayCase {
  /// Создаёт пару.
  const _ReplayCase(this.label, this.scenario);

  /// Метка прогона (`quality/<label>/...`).
  final String label;

  /// Сценарий (`bio`, `lab_all`, …).
  final String scenario;

  /// `label/scenario` для печати.
  String get id => '$label/$scenario';

  /// Путь к снятым карточкам.
  String get cardsPath => '$_qualityRoot/$label/$scenario/cards.json';
}

/// Точка входа: strict, union, регресс S0–S2; пишет JSON-отчёт.
void main() {
  const ContentTypeGate gate = ContentTypeGate();
  final List<CardCandidate> cards = _loadCards(
    '$_qualityRoot/$_s6Label/$_s6Scenario/cards.json',
  );
  final Map<String, Object?> strict = _measureStrict(gate, cards);
  final Map<String, Object?> union = _measureUnion(gate, cards);
  final Map<String, Object?> regression = _runRegression(gate);

  final Map<String, Object?> report = <String, Object?>{
    'label': '$_s6Label/$_s6Scenario',
    'strict': strict,
    'union': union,
    'regression': regression,
  };
  final File reportFile = File('$_qualityRoot/$_outputDir/gate_replay.json');
  reportFile.parent.createSync(recursive: true);
  reportFile.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(report)}\n',
  );

  _printStrict(strict);
  _printUnion(union);
  _printRegression(regression);
  stdout.writeln('Записано: ${reportFile.path}');
}

/// Пишет числа strict-замера.
void _printStrict(Map<String, Object?> strict) {
  stdout.writeln(
    'strict allowed={formulas,definitionsOnly}: total=${strict['total']} '
    'kept=${strict['kept']} rejected=${strict['rejected']} '
    'compliant_after=${_ratio(strict['compliant_after'])} '
    'target=$_s6TargetCompliantAfter met=${strict['target_met']} '
    'by_violation=${strict['by_violation']}',
  );
}

/// Пишет числа раздельного замера и объединения.
void _printUnion(Map<String, Object?> union) {
  final Map<String, Object?> formulas =
      union['formulas'] as Map<String, Object?>;
  final Map<String, Object?> definitions =
      union['definitions'] as Map<String, Object?>;
  stdout.writeln(
    'union: formulas_kept=${formulas['kept']}/${formulas['total']} '
    'definitions_kept=${definitions['kept']}/${definitions['total']} '
    'overlap=${union['overlap']} union_kept=${union['union_kept']} '
    'union_compliant_after=${_ratio(union['union_compliant_after'])} '
    'strict_equals_union=${union['strict_equals_union']}',
  );
}

/// Пишет строки регресса S0–S2.
void _printRegression(Map<String, Object?> regression) {
  final List<Object?> cases = regression['cases'] as List<Object?>;
  for (final Object? item in cases) {
    final Map<String, Object?> replayCase = item as Map<String, Object?>;
    stdout.writeln(
      'S0-S2 ${replayCase['id']}: total=${replayCase['total']} '
      'kept=${replayCase['kept']} rejected=${replayCase['rejected']} '
      'ok=${replayCase['ok']}',
    );
  }
  stdout.writeln('regression_ok=${regression['ok']}');
}

/// strict-замер: сводка, цель S6 и факт её достижения.
Map<String, Object?> _measureStrict(
  ContentTypeGate gate,
  List<CardCandidate> cards,
) {
  final Map<String, Object?> counts = _counts(
    cards,
    gate.filter(cards, _strictConstraints),
  );
  final double ratio = counts['compliant_after']! as double;
  return <String, Object?>{
    'allowed': <String>['formulas', 'definitionsOnly'],
    ...counts,
    'target_compliant_after': _s6TargetCompliantAfter,
    'target_met': ratio >= _s6TargetCompliantAfter,
  };
}

/// Раздельный замер: формулы, определения, их объединение и сверка со strict.
Map<String, Object?> _measureUnion(
  ContentTypeGate gate,
  List<CardCandidate> cards,
) {
  final FilterResult formulas = gate.filter(cards, _formulasAllowed);
  final FilterResult definitions = gate.filter(cards, _definitionsAllowed);
  final Set<CardCandidate> formulaKept = formulas.kept.toSet();
  final Set<CardCandidate> definitionKept = definitions.kept.toSet();
  final Set<CardCandidate> union = <CardCandidate>{
    ...formulaKept,
    ...definitionKept,
  };
  final Set<CardCandidate> strictKept = gate
      .filter(cards, _strictConstraints)
      .kept
      .toSet();
  final int total = cards.length;
  return <String, Object?>{
    'formulas': _counts(cards, formulas),
    'definitions': _counts(cards, definitions),
    'overlap': formulaKept.intersection(definitionKept).length,
    'union_kept': union.length,
    'union_compliant_after': total == 0 ? 0.0 : union.length / total,
    'strict_equals_union':
        union.length == strictKept.length && union.containsAll(strictKept),
  };
}

/// Регресс S0–S2: пустые constraints не отклоняют ни одной карточки.
Map<String, Object?> _runRegression(ContentTypeGate gate) {
  final List<Map<String, Object?>> cases = <Map<String, Object?>>[];
  var ok = true;
  for (final _ReplayCase replayCase in _regressionCases) {
    final List<CardCandidate> cards = _loadCards(replayCase.cardsPath);
    final FilterResult result = gate.filter(cards, UserHardConstraints.none);
    final bool caseOk = result.rejected.isEmpty;
    ok = ok && caseOk;
    cases.add(<String, Object?>{
      'id': replayCase.id,
      'total': cards.length,
      'kept': result.kept.length,
      'rejected': result.rejected.length,
      'ok': caseOk,
    });
  }
  return <String, Object?>{'ok': ok, 'cases': cases};
}

/// Счётчики одного замера и разбивка отказов по нарушенному ограничению.
Map<String, Object?> _counts(List<CardCandidate> cards, FilterResult result) {
  final Map<String, int> byViolation = <String, int>{};
  for (final GateViolation violation in result.rejected) {
    final String key = violation.violated.name;
    byViolation[key] = (byViolation[key] ?? 0) + 1;
  }
  final int total = cards.length;
  final int kept = result.kept.length;
  return <String, Object?>{
    'total': total,
    'kept': kept,
    'rejected': result.rejected.length,
    'compliant_after': total == 0 ? 0.0 : kept / total,
    'by_violation': byViolation,
  };
}

/// Число с тремя знаками после точки — для строки лога.
String _ratio(Object? value) => (value! as double).toStringAsFixed(3);

/// Загружает `cards.json` в кандидатов гейта.
///
/// Ключи снимка — `front`, `back`, `type`, `excerpt` (так их пишет живой
/// стенд, `test/live/generation_bench_live_test.dart`); маппинг
/// `type → cardType`, `excerpt → sourceExcerpt` — карта §4.
List<CardCandidate> _loadCards(String path) {
  final File file = File(path);
  if (!file.existsSync()) {
    throw StateError('Нет файла карточек: $path');
  }
  final Object? decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! List<Object?>) {
    throw StateError('Ожидался JSON-массив карточек: $path');
  }
  final List<CardCandidate> cards = <CardCandidate>[];
  for (final Object? item in decoded) {
    if (item is! Map<String, Object?>) {
      throw StateError('Карточка не объект в $path: $item');
    }
    cards.add(
      CardCandidate(
        front: _textOf(item['front']),
        back: _textOf(item['back']),
        cardType: _optionalTextOf(item['type']),
        sourceExcerpt: _optionalTextOf(item['excerpt']),
      ),
    );
  }
  return cards;
}

/// Строка поля или пустая строка (снимок не должен ломать реплей).
String _textOf(Object? value) => value is String ? value : '';

/// Строка поля или `null`.
String? _optionalTextOf(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;
