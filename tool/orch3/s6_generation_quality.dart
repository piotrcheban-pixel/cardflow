/// S9-P8.1 · Offline-отчёт качества генерации после гейта типа содержимого.
///
/// Числа — канон `summary.json` стенда (`quality/label/scenario`): `accepted`
/// (= kept), `rejected`/`rejected_cards` (= rejected) и `produced` (иначе их
/// сумма): `pre_gate_count=produced`, `kept_count=accepted`,
/// `rejected_count=rejected`, `rejected_pct=rejected/produced`. Нет summary —
/// `null` с причиной.
///
/// `post_gate_compliant_pct` — по judge cards (`violation == 'none'`), не по их
/// self-report: `authority='cards-violation'`, иначе `'judge-self-count'`; нет
/// и его — `null` с причиной. `compliant_median`/`total` — для сверки, рядом
/// `judge_reported_*` (self-report). `*_pct` — проценты 0–100.
///
/// Вход только на чтение (офлайн): `quality/ab/label/scenario/judge-J*.out.json`,
/// `judge-summary.json` и `content_type_gate_audit.jsonl`.
///
/// `dart run tool/orch3/s6_generation_quality.dart --label s7_s6 --scenario bio
/// --out orchestration/orch3/quality/s9_p8/generation_quality.json`.
library;

import 'dart:convert';
import 'dart:io';

/// Корень снимков качества (cwd — корень репозитория).
const String _qualityRoot = 'orchestration/orch3/quality';

/// Общий аудит отказов гейта (JSONL; пишет live-стенд, один на все прогоны).
const String _auditPath = 'orchestration/orch3/content_type_gate_audit.jsonl';

/// Отчёт по умолчанию: `quality/s9_p8/generation_quality.json`.
const String _defaultOut = '$_qualityRoot/s9_p8/generation_quality.json';

/// Причины `null`: этим метрикам нужен pre-gate снимок с вердиктом судьи.
const String _preGateReason =
    'pre-gate карточки не сохранены: cards.json — только оставленные гейтом';
const String _lostReason =
    'нужен pre-gate compliant: без него потерянные не счесть';
const String _efficiencyReason =
    'нужна оценка отклонённых: аудит хранит violated, но не вердикт';
const String _summaryReason =
    'нет summary.json с accepted/rejected (или produced) по прогону';
const String _judgeReason =
    'нет judge-J*.out.json с violation и judge-summary.json со счётчиками';

/// Точка входа: собирает отчёт, печатает JSON и пишет его в `--out`.
void main(List<String> args) {
  final Map<String, String> options = _options(args);
  final String label = options['label'] ?? 's7_s6';
  final String scenario = options['scenario'] ?? 'bio';
  final String ab = '$_qualityRoot/ab/$label/$scenario';
  final Map<String, Object?> report = buildQualityReport(
    label: label,
    scenario: scenario,
    summary: _readObjectOrNull('$_qualityRoot/$label/$scenario/summary.json'),
    judgeCards: _readJudgeCards(ab),
    auditRows: _readJsonl(_auditPath),
    judgeSummary: _readObjectOrNull('$ab/judge-summary.json'),
  );
  final String text = const JsonEncoder.withIndent('  ').convert(report);
  final File out = File(options['out'] ?? _defaultOut);
  out.parent.createSync(recursive: true);
  out.writeAsStringSync('$text\n');
  stdout.writeln(text);
  stdout.writeln('Записано: ${out.path}');
}

/// Отчёт качества: числа стенда, post-gate compliance по cards и отказы гейта.
///
/// Чистая функция (файлы не читает) — её проверяет
/// `test/orch3/s6_generation_quality_test.dart`.
Map<String, Object?> buildQualityReport({
  required String label,
  required String scenario,
  required Map<String, Object?>? summary,
  required List<List<Object?>> judgeCards,
  required List<Map<String, Object?>> auditRows,
  required Map<String, Object?>? judgeSummary,
}) {
  final List<Map<String, Object?>> rejected = <Map<String, Object?>>[
    for (final Map<String, Object?> row in auditRows)
      if (_matchesRun(row['run_id'], label, scenario)) row,
  ];
  final Map<String, int> byViolation = <String, int>{};
  final Set<String> runIds = <String>{};
  for (final Map<String, Object?> row in rejected) {
    final String violated = _textOf(row['violated']) ?? 'unknown';
    byViolation[violated] = (byViolation[violated] ?? 0) + 1;
    final String? runId = _textOf(row['run_id']);
    if (runId != null) {
      runIds.add(runId);
    }
  }
  final num? accepted = _numOf(summary?['accepted']);
  final num? rejectedTotal =
      _numOf(summary?['rejected']) ?? _numOf(summary?['rejected_cards']);
  final num? produced =
      _numOf(summary?['produced']) ??
      (accepted == null || rejectedTotal == null
          ? null
          : accepted + rejectedTotal);
  final Map<String, Object?>? self =
      _mapOf(judgeSummary?['summary']) ?? judgeSummary;
  final ({double? pct, String? authority, num? compliant, num? total}) gate =
      _postGate(judgeCards, self);
  return <String, Object?>{
    'label': label,
    'scenario': scenario,
    'post_gate_compliant_pct': gate.pct,
    if (gate.pct == null) 'post_gate_compliant_pct_reason': _judgeReason,
    'authority': gate.authority,
    'compliant_median': gate.compliant,
    'total': gate.total,
    'judge_reported_compliant_median': _numOf(self?['compliant_median']),
    'judge_reported_total': _numOf(self?['total']),
    'rejected_count': rejectedTotal,
    'rejected_pct': produced == null || rejectedTotal == null
        ? null
        : _pct(rejectedTotal, produced),
    if (produced == null || accepted == null || rejectedTotal == null)
      'summary_reason': _summaryReason,
    'pre_gate_compliant_pct': null,
    'pre_gate_compliant_pct_reason': _preGateReason,
    'lost_compliant': null,
    'lost_compliant_reason': _lostReason,
    'gate_efficiency': null,
    'gate_efficiency_reason': _efficiencyReason,
    'kept_count': accepted,
    'pre_gate_count': produced,
    'rejected_by_violation': byViolation,
    'audit_run_ids': runIds.toList()..sort(),
  };
}

/// Post-gate по cards: медианы compliant/total по судьям; иначе их self-report.
({double? pct, String? authority, num? compliant, num? total}) _postGate(
  List<List<Object?>> judgeCards,
  Map<String, Object?>? self,
) {
  final num? compliant = _median(<num>[
    for (final List<Object?> cards in judgeCards)
      cards
          .where((Object? card) => _mapOf(card)?['violation'] == 'none')
          .length,
  ]);
  final num? total = _median(<num>[
    for (final List<Object?> cards in judgeCards) cards.length,
  ]);
  if (compliant != null && total != null && total > 0) {
    return (
      pct: _pct(compliant, total),
      authority: 'cards-violation',
      compliant: compliant,
      total: total,
    );
  }
  final num? reported = _numOf(self?['compliant_median']);
  final num? reportedTotal = _numOf(self?['total']);
  if (reported != null && reportedTotal != null && reportedTotal > 0) {
    return (
      pct: _pct(reported, reportedTotal),
      authority: 'judge-self-count',
      compliant: reported,
      total: reportedTotal,
    );
  }
  final num? share = _numOf(self?['share']);
  return (
    pct: share == null ? null : _round(share * 100),
    authority: share == null ? null : 'judge-self-count',
    compliant: null,
    total: null,
  );
}

/// Медиана чисел; пусто — `null`.
num? _median(List<num> values) {
  if (values.isEmpty) {
    return null;
  }
  final List<num> sorted = <num>[...values]..sort();
  final int middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
}

/// Строка аудита относится к прогону: токены `run_id` дают label и scenario.
bool _matchesRun(Object? runId, String label, String scenario) {
  final String? value = _textOf(runId);
  if (value == null) {
    return false;
  }
  final Set<String> tokens = value.split('-').toSet();
  return tokens.contains(label) && tokens.contains(scenario);
}

/// Процент `part / whole * 100` с двумя знаками; `null` при пустом whole.
double? _pct(num part, num whole) =>
    whole == 0 ? null : _round(part * 100 / whole);

/// Округление до двух знаков после точки.
double _round(num value) => double.parse(value.toStringAsFixed(2));

/// Непустая строка поля или `null`.
String? _textOf(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

/// Число поля (`int`/`double` из JSON) или `null`.
num? _numOf(Object? value) => value is num ? value : null;

/// JSON-объект или `null`.
Map<String, Object?>? _mapOf(Object? value) =>
    value is Map<String, Object?> ? value : null;

/// Вердикты судей: карточки каждого `judge-J*.out.json` (`{cards: [...]}`).
List<List<Object?>> _readJudgeCards(String dir) {
  final Directory directory = Directory(dir);
  if (!directory.existsSync()) {
    return const <List<Object?>>[];
  }
  final List<File> files =
      directory
          .listSync()
          .whereType<File>()
          .where(
            (File file) =>
                RegExp(r'judge-J\d+\.out\.json$').hasMatch(file.path),
          )
          .toList()
        ..sort((File a, File b) => a.path.compareTo(b.path));
  return <List<Object?>>[
    for (final File file in files)
      switch (_mapOf(jsonDecode(file.readAsStringSync()))?['cards']) {
        final List<Object?> cards => cards,
        _ => throw StateError(
          'judge-*.out.json: ожидался {cards: [...]}: ${file.path}',
        ),
      },
  ];
}

/// JSON-объект файла или `null` (нет файла/не объект → метрика `null`).
Map<String, Object?>? _readObjectOrNull(String path) {
  final File file = File(path);
  return file.existsSync() ? _mapOf(jsonDecode(file.readAsStringSync())) : null;
}

/// Строки аудита гейта; нет файла — пусто (отказов не было).
List<Map<String, Object?>> _readJsonl(String path) {
  final File file = File(path);
  if (!file.existsSync()) {
    return const <Map<String, Object?>>[];
  }
  final List<Map<String, Object?>> rows = <Map<String, Object?>>[];
  for (final String line in file.readAsLinesSync()) {
    final Map<String, Object?>? row = line.trim().isEmpty
        ? null
        : _mapOf(jsonDecode(line));
    if (row != null) {
      rows.add(row);
    }
  }
  return rows;
}

/// `--label/--scenario/--out`; неизвестный флаг или нет значения — ошибка.
Map<String, String> _options(List<String> args) {
  const Set<String> known = <String>{'--label', '--scenario', '--out'};
  final Map<String, String> options = <String, String>{};
  for (int index = 0; index < args.length; index++) {
    final String name = args[index];
    if (!known.contains(name)) {
      throw StateError('Неизвестный аргумент: $name');
    }
    if (index + 1 >= args.length) {
      throw StateError('Нет значения после $name');
    }
    options[name.substring(2)] = args[++index];
  }
  return options;
}
