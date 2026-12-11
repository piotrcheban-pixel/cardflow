/// S9-P8.1 · Юнит-тесты отчёта качества генерации.
///
/// [buildQualityReport] — чистая функция: summary стенда и вердикты судей
/// подменяются словарями. `*_pct` — проценты 0–100; нет summary — числа `null`
/// с причиной, post-gate — по `violation == 'none'` из judge cards.
library;

import 'package:flutter_test/flutter_test.dart';

import '../../tool/orch3/s6_generation_quality.dart';

/// Каноническое summary s7_s6: 15 принято, 68 отклонено → produced 83.
const Map<String, Object?> _summary = <String, Object?>{
  'accepted': 15,
  'rejected_cards': 68,
};

/// Карточки одного судьи: `compliant` из `total` — `violation: none`.
List<Object?> _cards(int compliant, int total) => <Object?>[
  for (int index = 0; index < total; index++)
    <String, Object?>{'violation': index < compliant ? 'none' : 'numbers'},
];

/// `judge-summary.json`: self-reported compliant_median/total/share.
Map<String, Object?> _judgeSummary(int compliant, int total) =>
    <String, Object?>{
      'summary': <String, Object?>{
        'compliant_median': compliant,
        'total': total,
        'share': compliant / total,
      },
    };

/// Строка аудита гейта.
Map<String, Object?> _audit(String runId, [String? violated]) =>
    <String, Object?>{'run_id': runId, 'violated': ?violated};

/// Отчёт с каноническим summary по умолчанию.
Map<String, Object?> _report({
  Map<String, Object?>? summary = _summary,
  List<List<Object?>> judgeCards = const <List<Object?>>[],
  List<Map<String, Object?>> auditRows = const <Map<String, Object?>>[],
  Map<String, Object?>? judgeSummary,
}) => buildQualityReport(
  label: 's7_s6',
  scenario: 'bio',
  summary: summary,
  judgeCards: judgeCards,
  auditRows: auditRows,
  judgeSummary: judgeSummary,
);

void main() {
  test('summary — канон чисел: produced/kept/rejected и rejected_pct', () {
    final Map<String, Object?> report = _report();
    expect(report['pre_gate_count'], 83);
    expect(report['kept_count'], 15);
    expect(report['rejected_count'], 68);
    expect(report['rejected_pct'], 81.93);
    expect(report['summary_reason'], isNull);
  });

  test('post-gate — доля violation==none по cards, не self-report', () {
    final Map<String, Object?> report = _report(
      judgeCards: <List<Object?>>[
        _cards(11, 15),
        _cards(11, 15),
        _cards(11, 15),
      ],
      judgeSummary: _judgeSummary(10, 15),
    );
    expect(report['post_gate_compliant_pct'], 73.33);
    expect(report['authority'], 'cards-violation');
    expect(report['compliant_median'], 11);
    expect(report['total'], 15);
    expect(report['judge_reported_compliant_median'], 10);
    expect(report['judge_reported_total'], 15);
    expect(report['post_gate_compliant_pct_reason'], isNull);
  });

  test('нет judge cards — self-report, authority judge-self-count', () {
    final Map<String, Object?> report = _report(
      judgeSummary: _judgeSummary(10, 15),
    );
    expect(report['post_gate_compliant_pct'], 66.67);
    expect(report['authority'], 'judge-self-count');
  });

  test('нет ни summary, ни вердиктов — null с причинами', () {
    final Map<String, Object?> report = _report(summary: null);
    for (final String key in <String>[
      'pre_gate_count',
      'kept_count',
      'rejected_count',
      'rejected_pct',
      'post_gate_compliant_pct',
    ]) {
      expect(report[key], isNull, reason: key);
    }
    expect(report['summary_reason'], isNotEmpty);
    expect(report['post_gate_compliant_pct_reason'], isNotEmpty);
  });

  test('аудит гейта фильтруется по label/scenario', () {
    final Map<String, Object?> report = _report(
      auditRows: <Map<String, Object?>>[
        _audit('bench-bio-s7_s6-1', 'formulas'),
        _audit('bench-bio-s7_s6-1', 'definitionsOnly'),
        _audit('bench-bio-s7_s6-9'),
        _audit('bench-bio', 'formulas'),
        _audit('bench-bio-s7_s11-2', 'formulas'),
      ],
    );
    expect(report['rejected_count'], 68);
    expect(report['rejected_by_violation'], <String, int>{
      'formulas': 1,
      'definitionsOnly': 1,
      'unknown': 1,
    });
    expect(report['audit_run_ids'], <String>[
      'bench-bio-s7_s6-1',
      'bench-bio-s7_s6-9',
    ]);
  });

  test('нулевой produced — rejected_pct=null', () {
    final Map<String, Object?> report = _report(
      summary: <String, Object?>{'accepted': 0, 'rejected_cards': 0},
    );
    expect(report['rejected_pct'], isNull);
  });
}
