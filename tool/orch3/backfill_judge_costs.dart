/// S6-P5.3 · Бэкфилл исторических судейских расходов в общий ledger.
///
/// Зачем. Судейские вызовы S5 (A6-протокол `s5_w4_*`, AA-пары
/// `s5_s0aa`/`s5_s2aa`/`s5_aa_v2` и контент-рубрики `s5_p4_*`) сохранили
/// `usage` только в своих артефактах (`quality/ab/<label>/judge_ledger.json`,
/// `.../judge-summary.json`, `judge-*.out.json`), а сквозной
/// `orchestration/orch3/live_cost.jsonl` содержит только генерацию и живые
/// судейские вызовы. Скрипт читает снятые артефакты (сети нет, live-вызовов
/// нет), считает стоимость каждого судейского вызова и дописывает недостающие
/// строки в общий ledger — так фактический расход считается одной суммой, а не
/// собирается вручную в отчётах.
///
/// Отбор меток (S6-QA): все `s5_*` (включая `s5_s0aa`, `s5_s2aa`, `s5_aa_v2`)
/// и ELI5-судья S6 (`s6_s11_eli5`). Прочие каталоги (`final`, `s6_s6`, …) не
/// трогаются: их строки уже в ledger либо вне этого учёта.
///
/// Формат строки — как у новых судей (`orchestration/orch3/judge_ledger.py`) и
/// стенда: `ts`, `run_id`, `call_type`, `agent_role`, `scenario`, `stage`,
/// `tariff`, `model`, `prompt_tokens`, `cache_hit`, `cache_miss`,
/// `completion_tokens`, `reasoning_tokens`, `cost_cny`, `ok`, где
/// `run_id = label|scenario|judge|ts`.
///
/// Дедупликация — по **ключу содержимого**: `sha256` байтов
/// `judge-*.out.json` (рабочее дерево, не git-блоб) плюс `label|scenario|judge`.
/// Сверяются **два** источника: golden-файл `orchestration/orch3/judge_cost_keys.json`
/// и сам ledger по ключу `label|scenario|judge|hash usage` (строка уже оплачена
/// живым судьёй, даже если файл пере-судили и хэш содержимого сменился).
/// Golden-файл перегенерируется из ТЕКУЩИХ файлов: устаревшие ключи уходят,
/// дубликаты схлопываются. Поэтому повторный прогон — 0 новых строк даже после
/// `touch` артефактов: mtime меняется, содержимое — нет.
///
/// Тариф — единая шкала с генерацией (Пекин, UTC+8): пик пн–пт 09:00–12:00 и
/// 14:00–18:00, иначе `off_peak` (выходные — `off_peak`). Цены ¥/1M — прайс
/// `deepseek-flash` из `lib/domain/generation/deepseek_pricing.dart`
/// (`kDeepSeekFlashPriceTable`): off-peak hit 0.02, miss 1.00, output 4.00;
/// peak — ×2.
///
/// Источник `ts`: `judge_ledger.json`, если строка судьи там есть (у
/// `s5_p4_s6/bio` и `s5_p4_s11/bio` ledger'а нет — там `judge-summary.json`,
/// поэтому берётся время файла `judge-*.out.json`, единственный сохранившийся
/// след вызова). У исторического `s6_s11_eli5` в `judge-*.out.json` нет `usage`
/// (старый ELI5-судья его не сохранял): бэкфилл печатает «без usage» и строку
/// не выдумывает — будущие live-вызовы пишут ledger сами (`s6_eli5_judge.py`).
/// `model` — из out.json/ledger, иначе `deepseek-chat` (модель судейских
/// скриптов).
///
/// Запуск из корня репозитория:
/// `fvm dart run tool/orch3/backfill_judge_costs.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Корень артефактов качества (пути — от корня репозитория, cwd прогона).
const String _abRoot = 'orchestration/orch3/quality/ab';

/// Сквозной журнал платных вызовов.
const String _ledgerPath = 'orchestration/orch3/live_cost.jsonl';

/// Golden-файл уже записанных ключей содержимого (идемпотентность).
const String _goldenPath = 'orchestration/orch3/judge_cost_keys.json';

/// Модель судейских скриптов по умолчанию (в out.json `s5_p4_s6/bio` её нет).
const String _defaultJudgeModel = 'deepseek-chat';

/// Цены off-peak ¥/1M по модели: hit, miss, output, `price_basis`.
///
/// `deepseek-chat` — таблица «chat-assumed» (`orchestration/orch3/judge_ledger.py`);
/// `deepseek-flash` — паритет с `kDeepSeekFlashPriceTable`.
const Map<String, List<Object>> _priceTables = <String, List<Object>>{
  'deepseek-chat': <Object>[0.04, 2.0, 8.0, 'chat-assumed'],
  'deepseek-flash': <Object>[0.02, 1.0, 4.0, 'flash-table'],
};

/// Имя файла судьи: `judge-J1.out.json`.
final RegExp _judgeFile = RegExp(r'^judge-(.+)\.out\.json$');

/// Точка входа: ошибки входа/файлов — явный ненулевой код, не «тихий» ноль.
void main() {
  try {
    final bool ok = _run();
    exitCode = ok ? 0 : 1;
  } on Object catch (error) {
    stderr.writeln('Бэкфилл судейских расходов не выполнен: $error');
    exitCode = 2;
  }
}

/// Читает артефакты, дописывает недостающие строки и печатает итог.
bool _run() {
  final Directory root = Directory(_abRoot);
  if (!root.existsSync()) {
    throw StateError('нет каталога артефактов: $_abRoot');
  }
  final List<String> labels =
      root
          .listSync()
          .whereType<Directory>()
          .map(_fileName)
          // S6-QA: все s5_* (A6-протокол, AA-пары, контент-рубрики) плюс
          // ELI5-судья S6; остальные каталоги (`final`, `s6_s6`, …) — вне учёта.
          .where(
            (String name) => name.startsWith('s5_') || name == 's6_s11_eli5',
          )
          .toList()
        ..sort();
  final List<_JudgeArtifact> artifacts = <_JudgeArtifact>[];
  for (final String label in labels) {
    artifacts.addAll(_artifactsOf(Directory('$_abRoot/$label'), label));
  }
  if (artifacts.isEmpty) {
    throw StateError(
      'нет судейских артефактов s5_*/s6_s11_eli5 в '
      '$_abRoot/judge-*.out.json',
    );
  }

  final File ledger = File(_ledgerPath);
  final File golden = File(_goldenPath);
  final Set<String> knownKeys = <String>{..._readKeys(golden)};
  final Set<String> ledgerKeys = _ledgerJudgeKeys(ledger);
  final List<Map<String, Object?>> newRows = <Map<String, Object?>>[];
  final List<String> currentKeys = <String>[];
  var skippedByKey = 0;
  var skippedByLedger = 0;
  var missingUsage = 0;
  for (final _JudgeArtifact artifact in artifacts) {
    if (artifact.usage == null) {
      missingUsage++;
      stderr.writeln(
        '  без usage: ${artifact.label}/${artifact.scenario}/'
        'judge-${artifact.judge}.out.json',
      );
      continue;
    }
    final String key = _keyOf(artifact);
    currentKeys.add(key);
    if (knownKeys.contains(key)) {
      skippedByKey++;
      continue;
    }
    if (ledgerKeys.contains(_ledgerKeyOf(artifact))) {
      skippedByLedger++;
      continue;
    }
    newRows.add(_rowOf(artifact));
  }

  if (newRows.isNotEmpty) {
    final StringBuffer buffer = StringBuffer();
    for (final Map<String, Object?> row in newRows) {
      buffer.writeln(jsonEncode(row));
    }
    ledger.parent.createSync(recursive: true);
    ledger.writeAsStringSync(
      buffer.toString(),
      mode: FileMode.append,
      encoding: utf8,
      flush: true,
    );
  }
  // Golden перегенерируется из текущих файлов рабочего дерева: устаревшие
  // ключи уходят, дубликаты схлопываются.
  _writeKeys(golden, currentKeys.toSet().toList()..sort());

  final List<Map<String, Object?>> after = _readLedger(ledger);
  final double judgeCny = _sumWhere(after, 'judge');
  final double totalCny = _sumAll(after);
  final int offPeak = newRows
      .where((Map<String, Object?> row) => row['tariff'] == 'off_peak')
      .length;
  final int peak = newRows.length - offPeak;
  stdout.writeln(
    'Judge-ledger: артефактов ${artifacts.length}, новых строк '
    '${newRows.length}, уже было: golden $skippedByKey, ledger/usage '
    '$skippedByLedger, без usage $missingUsage; тарифы новых: off_peak '
    '$offPeak, peak $peak; golden-ключей ${currentKeys.length}',
  );
  stdout.writeln(
    'Судейские ¥${judgeCny.toStringAsFixed(6)}; ledger: строк ${after.length}, '
    'генерация ¥${(totalCny - judgeCny).toStringAsFixed(6)}, '
    'всего ¥${totalCny.toStringAsFixed(6)}',
  );
  return true;
}

/// Собирает артефакты судей одной метки: все `judge-*.out.json` по сценариям.
List<_JudgeArtifact> _artifactsOf(Directory labelDir, String label) {
  final Map<String, Map<String, Object?>> ledgerByJudge = _ledgerByJudge(
    File('${labelDir.path}/judge_ledger.json'),
  );
  final List<_JudgeArtifact> artifacts = <_JudgeArtifact>[];
  final List<Directory> scenarios =
      labelDir.listSync().whereType<Directory>().toList()..sort(
        (Directory a, Directory b) => _fileName(a).compareTo(_fileName(b)),
      );
  for (final Directory scenarioDir in scenarios) {
    final Map<String, Map<String, Object?>> summaryByJudge = _summaryByJudge(
      File('${scenarioDir.path}/judge-summary.json'),
    );
    final List<File> files =
        scenarioDir
            .listSync()
            .whereType<File>()
            .where((File file) => _judgeFile.hasMatch(_fileName(file)))
            .toList()
          ..sort((File a, File b) => _fileName(a).compareTo(_fileName(b)));
    for (final File file in files) {
      final Map<String, Object?> out = _readObject(file);
      final String? declaredJudge = _stringOf(out['judge_id']);
      final String judge =
          declaredJudge ?? _judgeFile.firstMatch(_fileName(file))!.group(1)!;
      final Map<String, Object?>? ledgerRow = ledgerByJudge[judge];
      final Map<String, Object?>? summaryRow = summaryByJudge[judge];
      final Map<String, Object?>? usage =
          _asObject(out['usage']) ??
          _asObject(ledgerRow?['usage']) ??
          _asObject(summaryRow?['usage']);
      final String scenario =
          _stringOf(out['scenario']) ?? _fileName(scenarioDir);
      final String model =
          _stringOf(out['model']) ??
          _stringOf(ledgerRow?['model']) ??
          _defaultJudgeModel;
      final DateTime timestamp =
          _parseTimestamp(ledgerRow?['ts']) ?? file.statSync().modified.toUtc();
      artifacts.add(
        _JudgeArtifact(
          label: label,
          scenario: scenario,
          judge: judge,
          model: model,
          timestamp: timestamp,
          contentHash: sha256.convert(file.readAsBytesSync()).toString(),
          usage: usage == null ? null : _Usage.fromJson(usage),
        ),
      );
    }
  }
  return artifacts;
}

/// Строка ledger для одного судейского артефакта.
Map<String, Object?> _rowOf(_JudgeArtifact artifact) {
  final _Usage usage = artifact.usage!;
  final String tariff = _tariffAt(artifact.timestamp);
  final String ts = artifact.timestamp.toUtc().toIso8601String();
  return <String, Object?>{
    'ts': ts,
    'run_id': _runIdOf(artifact),
    'call_type': 'judge',
    'agent_role': 'Judge',
    'scenario': artifact.scenario,
    'stage': 'judge',
    'tariff': tariff,
    'model': artifact.model,
    'price_basis': _basisOf(artifact.model),
    'prompt_tokens': usage.prompt,
    'cache_hit': usage.hit,
    'cache_miss': usage.miss,
    'completion_tokens': usage.completion,
    'reasoning_tokens': usage.reasoning,
    'cost_cny': _costCny(usage, tariff, artifact.model),
    'ok': true,
  };
}

/// Ключ идемпотентности: `sha256` содержимого + label|scenario|judge.
String _keyOf(_JudgeArtifact artifact) =>
    '${artifact.contentHash}|${artifact.label}|${artifact.scenario}|'
    '${artifact.judge}';

/// Ключ уже оплаченного вызова: label|scenario|judge|hash usage.
String _ledgerKeyOf(_JudgeArtifact artifact) =>
    '${artifact.label}|${artifact.scenario}|${artifact.judge}|'
    '${_usageDigest(artifact.usage!)}';

/// Отпечаток usage — сверка с ledger без опоры на mtime/ts.
String _usageDigest(_Usage usage) => sha256
    .convert(
      utf8.encode(
        '${usage.prompt}|${usage.hit}|${usage.miss}|'
        '${usage.completion}|${usage.reasoning}',
      ),
    )
    .toString();

/// Ключи уже записанных судейских строк ledger (`run_id` = label|scenario|judge|ts).
Set<String> _ledgerJudgeKeys(File file) {
  final Set<String> keys = <String>{};
  for (final Map<String, Object?> row in _readLedger(file)) {
    if (row['call_type'] != 'judge') continue;
    final List<String> parts = (_stringOf(row['run_id']) ?? '').split('|');
    if (parts.length < 3) continue;
    keys.add(
      '${parts[0]}|${parts[1]}|${parts[2]}|'
      '${_usageDigest(_Usage(prompt: _intOf(row['prompt_tokens']), hit: _intOf(row['cache_hit']), miss: _intOf(row['cache_miss']), completion: _intOf(row['completion_tokens']), reasoning: _intOf(row['reasoning_tokens'])))}',
    );
  }
  return keys;
}

/// Читает golden-ключи (JSON-массив строк); порядок и дубликаты сохраняются.
List<String> _readKeys(File file) {
  if (!file.existsSync()) return <String>[];
  final Object? decoded = _decode(file);
  if (decoded is! List<Object?>) {
    throw StateError('ожидался JSON-массив ключей: ${file.path}');
  }
  return <String>[
    for (final Object? item in decoded)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ];
}

/// Перезаписывает golden-файл ключей (UTF-8, читаемый JSON).
void _writeKeys(File file, List<String> keys) {
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(keys)}\n',
    encoding: utf8,
    flush: true,
  );
}

/// `run_id` судейской строки: метка|сценарий|судья|момент вызова.
///
/// Служит совместимости с историческими строками; идемпотентность обеспечивает
/// [_keyOf] (содержимое артефакта), а не этот `run_id`.
String _runIdOf(_JudgeArtifact artifact) =>
    '${artifact.label}|${artifact.scenario}|${artifact.judge}|'
    '${artifact.timestamp.toUtc().toIso8601String()}';

/// Стоимость вызова в ¥ по прайсу модели (peak — ×2 ко всем категориям).
double _costCny(_Usage usage, String tariff, String model) {
  final List<Object> table =
      _priceTables[model] ?? _priceTables[_defaultJudgeModel]!;
  final double factor = tariff == 'peak' ? 2 : 1;
  return factor *
      (usage.hit * (table[0] as double) +
          usage.miss * (table[1] as double) +
          usage.completion * (table[2] as double)) /
      1000000;
}

/// `price_basis` модели: имя таблицы, по которой посчитана цена.
String _basisOf(String model) =>
    (_priceTables[model] ?? _priceTables[_defaultJudgeModel]!)[3] as String;

/// Тариф по Пекину (UTC+8, без DST): пик пн–пт 09:00–12:00 и 14:00–18:00.
String _tariffAt(DateTime instant) {
  final DateTime beijing = instant.toUtc().add(const Duration(hours: 8));
  if (beijing.weekday > DateTime.friday) return 'off_peak';
  final int minutes = beijing.hour * 60 + beijing.minute;
  final bool peak =
      (minutes >= 540 && minutes < 720) || (minutes >= 840 && minutes < 1080);
  return peak ? 'peak' : 'off_peak';
}

/// Строки `judge_ledger.json` по имени судьи (файла может не быть).
Map<String, Map<String, Object?>> _ledgerByJudge(File file) {
  if (!file.existsSync()) return const <String, Map<String, Object?>>{};
  final Object? decoded = _decode(file);
  if (decoded is! List<Object?>) {
    throw StateError('ожидался JSON-массив: ${file.path}');
  }
  final Map<String, Map<String, Object?>> byJudge =
      <String, Map<String, Object?>>{};
  for (final Object? item in decoded) {
    final Map<String, Object?>? row = _asObject(item);
    final String? judge = _stringOf(row?['judge']);
    if (row != null && judge != null) byJudge[judge] = row;
  }
  return byJudge;
}

/// Строки `ledger` из `judge-summary.json` по имени судьи.
Map<String, Map<String, Object?>> _summaryByJudge(File file) {
  if (!file.existsSync()) return const <String, Map<String, Object?>>{};
  final Map<String, Object?>? summary = _asObject(_decode(file));
  final Object? ledger = summary?['ledger'];
  if (ledger is! List<Object?>) return const <String, Map<String, Object?>>{};
  final Map<String, Map<String, Object?>> byJudge =
      <String, Map<String, Object?>>{};
  for (final Object? item in ledger) {
    final Map<String, Object?>? row = _asObject(item);
    final String? judge = _stringOf(row?['judge']);
    if (row != null && judge != null) byJudge[judge] = row;
  }
  return byJudge;
}

/// Читает JSONL-ledger; битая строка — явная ошибка, а не пропуск.
List<Map<String, Object?>> _readLedger(File file) {
  if (!file.existsSync()) return <Map<String, Object?>>[];
  final List<Map<String, Object?>> rows = <Map<String, Object?>>[];
  int lineNumber = 0;
  for (final String line in file.readAsLinesSync()) {
    lineNumber++;
    final String trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException catch (error) {
      throw StateError(
        'битая строка $lineNumber в ${file.path}: ${error.message}',
      );
    }
    final Map<String, Object?>? row = _asObject(decoded);
    if (row == null) {
      throw StateError('строка $lineNumber в ${file.path} — не JSON-объект');
    }
    rows.add(row);
  }
  return rows;
}

/// Читает JSON-объект файла (ошибка разбора — явная).
Map<String, Object?> _readObject(File file) {
  final Map<String, Object?>? value = _asObject(_decode(file));
  if (value == null) throw StateError('ожидался JSON-объект: ${file.path}');
  return value;
}

/// Разбирает JSON файла; ошибка разбора — явная с путём.
Object? _decode(File file) {
  try {
    return jsonDecode(file.readAsStringSync());
  } on FormatException catch (error) {
    throw StateError('некорректный JSON ${file.path}: ${error.message}');
  }
}

/// Сумма `cost_cny` строк определённого `call_type`.
double _sumWhere(List<Map<String, Object?>> rows, String callType) {
  var sum = 0.0;
  for (final Map<String, Object?> row in rows) {
    if (row['call_type'] == callType) sum += _doubleOf(row['cost_cny']);
  }
  return sum;
}

/// Сумма `cost_cny` всех строк.
double _sumAll(List<Map<String, Object?>> rows) {
  var sum = 0.0;
  for (final Map<String, Object?> row in rows) {
    sum += _doubleOf(row['cost_cny']);
  }
  return sum;
}

/// Объект из `jsonDecode` либо `null` (ключи приводятся к строке).
Map<String, Object?>? _asObject(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is! Map) return null;
  final Map<String, Object?> result = <String, Object?>{};
  value.forEach((Object? key, Object? item) {
    if (key is String) result[key] = item;
  });
  return result;
}

/// Непустая строка либо `null`.
String? _stringOf(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Неотрицательное целое из JSON-значения (иначе 0).
int _intOf(Object? value) {
  if (value is int) return value < 0 ? 0 : value;
  if (value is num) {
    final int parsed = value.toInt();
    return parsed < 0 ? 0 : parsed;
  }
  return 0;
}

/// Конечное неотрицательное число из JSON-значения (иначе 0).
double _doubleOf(Object? value) {
  if (value is num && value.isFinite) {
    final double parsed = value.toDouble();
    return parsed < 0 ? 0 : parsed;
  }
  return 0;
}

/// Время из строки ISO-8601 (UTC) либо `null`.
DateTime? _parseTimestamp(Object? value) {
  final String? raw = _stringOf(value);
  if (raw == null) return null;
  return DateTime.tryParse(raw)?.toUtc();
}

/// Имя файла/каталога без пути (у каталога URI оканчивается `/`).
String _fileName(FileSystemEntity entity) {
  final List<String> segments = entity.uri.pathSegments
      .where((String segment) => segment.isNotEmpty)
      .toList();
  return segments.isEmpty ? '' : segments.last;
}

/// Разобранный `usage` ответа судьи.
final class _Usage {
  /// Создаёт разбор.
  const _Usage({
    required this.prompt,
    required this.hit,
    required this.miss,
    required this.completion,
    required this.reasoning,
  });

  /// Разбирает `usage` DeepSeek: сплит входа и reasoning с фолбэками.
  factory _Usage.fromJson(Map<String, Object?> json) {
    final int prompt = _intOf(json['prompt_tokens']);
    final int? declaredHit = json['prompt_cache_hit_tokens'] == null
        ? null
        : _intOf(json['prompt_cache_hit_tokens']);
    final int? cached = json['prompt_tokens_details'] == null
        ? null
        : _intOf(_asObject(json['prompt_tokens_details'])?['cached_tokens']);
    final int hit = (declaredHit ?? cached ?? 0).clamp(0, prompt).toInt();
    final int miss = json['prompt_cache_miss_tokens'] == null
        ? prompt - hit
        : _intOf(json['prompt_cache_miss_tokens']);
    return _Usage(
      prompt: prompt,
      hit: hit,
      miss: miss,
      completion: _intOf(json['completion_tokens']),
      reasoning: _intOf(
        _asObject(json['completion_tokens_details'])?['reasoning_tokens'],
      ),
    );
  }

  /// Всего входных токенов.
  final int prompt;

  /// Входные токены из кэша провайдера.
  final int hit;

  /// Входные токены вне кэша.
  final int miss;

  /// Токены ответа (включая reasoning).
  final int completion;

  /// Токены рассуждения (подмножество [completion]).
  final int reasoning;
}

/// Один судейский артефакт до записи в ledger.
final class _JudgeArtifact {
  /// Создаёт артефакт.
  const _JudgeArtifact({
    required this.label,
    required this.scenario,
    required this.judge,
    required this.model,
    required this.timestamp,
    required this.contentHash,
    required this.usage,
  });

  /// Метка прогона (`s5_w4_s0a`, `s5_p4_s6`, …).
  final String label;

  /// Сценарий (`S0`, `S1`, `S2`, `bio`).
  final String scenario;

  /// Идентификатор судьи (`J1`…`J3`).
  final String judge;

  /// Модель судьи.
  final String model;

  /// Момент вызова (ledger, иначе время файла out.json).
  final DateTime timestamp;

  /// SHA-256 байтов `judge-*.out.json` — основа ключа идемпотентности.
  final String contentHash;

  /// Разобранный `usage`; `null` — расход неизвестен (строка не пишется).
  final _Usage? usage;
}
