/// S6-P5.1b · Offline-реплей `ContentTypeGate` по снятым карточкам (0 live).
///
/// Зачем. Гейт ограничений на тип содержимого (`lib/core/intent/
/// content_type_gate.dart`) применяется к карточкам уже после генерации, а
/// значит его эффект надо измерять на материале реального прогона, не тратя
/// деньги второй раз. `cards.json` снимков — ровно те карточки, что принял
/// P-путь, поэтому реплей детерминирован и не ходит в сеть.
///
/// Сценарии:
/// * **S6** (`s5_p4_s6/bio`) — пожелание «Только формулы и определения».
///   Constraints задаются **явным оверрайдом** `allowed {formulas,
///   definitionsOnly}`: роутер для этой фразы теряет «и определения»
///   (`intent_router.dart:341-367`), без оверрайда реплей измерил бы не то,
///   что просил пользователь (карта интеграции S6-P5.1, §7). Гейт прогоняется
///   по карточкам; отчёт — `quality/s5_p4_s6/gate_replay.json`
///   `{total, kept, rejected, compliant_after, by_violation}`, цель
///   `compliant_after >= 0.90`. Числа не подгоняются: что получилось, то и
///   печатается.
/// * **S0–S2** (регресс) — в этих прогонах ограничений не было: пустые
///   constraints обязаны дать 0 отклонённых карточек (`regression_ok=true`).
///   Тот же вход, что у гейта в проводке: `UserHardConstraints.none`.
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

/// Цель S6 по доле оставленных карточек.
const double _s6TargetCompliantAfter = 0.90;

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

/// Точка входа: S6-замер, затем регресс S0–S2.
void main() {
  const ContentTypeGate gate = ContentTypeGate();
  final bool s6Met = _runS6(gate);
  final bool regressionOk = _runRegression(gate);
  stdout.writeln('regression_ok=$regressionOk');
  stdout.writeln(
    'S6 target met=$s6Met (compliant_after >= $_s6TargetCompliantAfter)',
  );
}

/// Читает карточки снимка и прогоняет гейт S6; пишет JSON-отчёт и строку.
bool _runS6(ContentTypeGate gate) {
  final List<CardCandidate> cards = _loadCards(
    '$_qualityRoot/$_s6Label/$_s6Scenario/cards.json',
  );
  // Оверрайд по карте §7: пользователь просил формулы **и** определения.
  const UserHardConstraints constraints = UserHardConstraints(
    allowedContentTypes: <ContentTypeConstraint>{
      ContentTypeConstraint.formulas,
      ContentTypeConstraint.definitionsOnly,
    },
  );
  final FilterResult result = gate.filter(cards, constraints);
  final int total = cards.length;
  final int kept = result.kept.length;
  final int rejected = result.rejected.length;
  final double compliantAfter = total == 0 ? 0.0 : kept / total;
  final Map<String, int> byViolation = <String, int>{};
  for (final GateViolation violation in result.rejected) {
    final String key = violation.violated.name;
    byViolation[key] = (byViolation[key] ?? 0) + 1;
  }
  final Map<String, Object?> report = <String, Object?>{
    'total': total,
    'kept': kept,
    'rejected': rejected,
    'compliant_after': compliantAfter,
    'by_violation': byViolation,
  };
  final File reportFile = File('$_qualityRoot/$_s6Label/gate_replay.json');
  reportFile.parent.createSync(recursive: true);
  reportFile.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(report)}\n',
  );
  final bool met = compliantAfter >= _s6TargetCompliantAfter;
  stdout.writeln(
    'S6 ($_s6Label/$_s6Scenario): total=$total kept=$kept rejected=$rejected '
    'compliant_after=${compliantAfter.toStringAsFixed(3)} '
    'target=$_s6TargetCompliantAfter met=$met by_violation=$byViolation',
  );
  stdout.writeln('Записано: ${reportFile.path}');
  return met;
}

/// Регресс S0–S2: пустые constraints не должны отклонять ни одной карточки.
bool _runRegression(ContentTypeGate gate) {
  var ok = true;
  for (final _ReplayCase replayCase in _regressionCases) {
    final List<CardCandidate> cards = _loadCards(replayCase.cardsPath);
    final FilterResult result = gate.filter(cards, UserHardConstraints.none);
    final bool caseOk = result.rejected.isEmpty;
    ok = ok && caseOk;
    stdout.writeln(
      'S0-S2 ${replayCase.id}: total=${cards.length} '
      'kept=${result.kept.length} rejected=${result.rejected.length} '
      'ok=$caseOk',
    );
  }
  return ok;
}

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
