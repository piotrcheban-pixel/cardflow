/// S6-P5.2 · Офлайн-пере-счёт S11 (ELI5) по сохранённым оценкам S5.
///
/// Вход — `orchestration/orch3/quality/ab/s5_p4_s11/bio/judge-*.out.json`
/// (3 судьи × 20 карточек, живые оценки S5-P4.2). Рубрика S5 не содержала
/// `completeness`, поэтому критерий помечается отсутствующим
/// ([kEli5MissingValue]): `mean_partial` считается по четырём доступным
/// критериям, а полная приёмка пяти критериев возможна только после P5.4.
///
/// Маппинг сохранённых оценок: `simplicity → simplicity`, `no_jargon → noJargon`,
/// `correctness → correctness`, `child_useful → ageAppropriate`;
/// `completeness` отсутствует. Итог пишется в
/// `orchestration/orch3/quality/s5_p4_s11_rubric.json` и печатается одной
/// строкой. Сети нет: только чтение файлов и запись артефакта.
///
/// Запуск из корня репозитория:
/// `fvm dart run tool/orch3/eval/eli5_recompute.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'eli5_scorer.dart';

/// Каталог с оценками судей S11 (S5-P4.2).
const String _judgeDir = 'orchestration/orch3/quality/ab/s5_p4_s11/bio';

/// Отчёт пересчёта S11 по новой рубрике.
const String _outPath = 'orchestration/orch3/quality/s5_p4_s11_rubric.json';

/// Имя файла судьи: `judge-J1.out.json` (summary не подходит).
final RegExp _judgeFile = RegExp(r'^judge-(.+)\.out\.json$');

/// Точка входа: ошибки чтения — явный ненулевой код, без «тихого» нуля.
void main() {
  try {
    _run();
  } on Object catch (error) {
    stderr.writeln('Пересчёт S11 не выполнен: $error');
    exitCode = 2;
  }
}

/// Читает оценки, считает частичный отчёт и пишет JSON.
void _run() {
  final Directory dir = Directory(_judgeDir);
  if (!dir.existsSync()) {
    throw StateError('нет каталога оценок S11: ${dir.path}');
  }
  final List<File> judgeFiles =
      dir
          .listSync()
          .whereType<File>()
          .where((File file) => _judgeFile.hasMatch(_fileName(file)))
          .toList()
        ..sort((File a, File b) => _fileName(a).compareTo(_fileName(b)));
  if (judgeFiles.isEmpty) {
    throw StateError('в ${dir.path} нет judge-*.out.json');
  }

  final List<Eli5CardScore> scores = <Eli5CardScore>[];
  for (final File file in judgeFiles) {
    scores.addAll(_scoresOf(file));
  }
  final Eli5Report report = scoreEli5(scores);

  // missing берём из того же источника, что и scorer: отсутствие оценки
  // (включая completeness, которого нет в файлах S5) помечено `missing:<ключ>`.
  final List<String> missing =
      report.failures
          .where((String failure) => failure.startsWith('missing:'))
          .map((String failure) => failure.substring('missing:'.length))
          .toList()
        ..sort();
  // passed_partial намеренно игнорирует отсутствующий completeness: это ответ
  // на вопрос «прошли бы доступные критерии?», а не полная приёмка P5.4.
  final bool passedPartial =
      report.mean >= kEli5MeanThreshold &&
      report.correctness >= kEli5CorrectnessThreshold &&
      report.noJargon >= kEli5NoJargonThreshold;

  final Map<String, Object?> artifact = <String, Object?>{
    'cards_scored': scores.length,
    'mean_partial': report.mean,
    'passed_partial': passedPartial,
    'missing': missing,
    'note':
        'Пересчёт S11 по сохранённым оценкам S5-P4.2 (3 судьи × 20 карточек = '
        '${scores.length} оценок). Рубрика S5 не содержала completeness, '
        'поэтому он отсутствует (-1) и не входит в mean_partial: среднее по '
        'simplicity, no_jargon, correctness и child_useful→age_appropriate. '
        'passed_partial проверяет только доступные критерии; полная приёмка '
        'пяти критериев — после P5.4.',
  };
  final File out = File(_outPath);
  out.parent.createSync(recursive: true);
  out.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(artifact)}\n',
  );

  final String missingText = missing.isEmpty ? 'none' : missing.join('|');
  stdout.writeln(
    'S11 recompute: cards_scored=${scores.length} '
    'mean_partial=${report.mean.toStringAsFixed(3)} '
    'mean_correctness=${report.correctness.toStringAsFixed(3)} '
    'mean_no_jargon=${report.noJargon.toStringAsFixed(3)} '
    'passed_partial=$passedPartial missing=$missingText -> $_outPath',
  );
}

/// Оценки одного файла судьи; ключ `child_useful` заменяет `age_appropriate`.
List<Eli5CardScore> _scoresOf(File file) {
  final Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException catch (error) {
    throw StateError('некорректный JSON ${file.path}: ${error.message}');
  }
  if (decoded is! Map<String, Object?>) {
    throw StateError('ожидался JSON-объект: ${file.path}');
  }
  final Object? cards = decoded['cards'];
  if (cards is! List<Object?>) {
    throw StateError('нет массива cards: ${file.path}');
  }
  final List<Eli5CardScore> scores = <Eli5CardScore>[];
  for (final Object? card in cards) {
    if (card is! Map<String, Object?>) {
      throw StateError('карточка не объект в ${file.path}: $card');
    }
    scores.add(
      Eli5CardScore(
        simplicity: _score(card, 'simplicity'),
        noJargon: _score(card, 'no_jargon'),
        correctness: _score(card, 'correctness'),
        ageAppropriate: _score(card, 'child_useful'),
        completeness: _score(card, 'completeness'),
      ),
    );
  }
  return scores;
}

/// Целая оценка поля; отсутствующее или нецелое значение — [kEli5MissingValue].
int _score(Map<String, Object?> card, String field) {
  final Object? value = card[field];
  if (value is int) {
    return value;
  }
  if (value is double && value == value.truncateToDouble()) {
    return value.toInt();
  }
  return kEli5MissingValue;
}

/// Имя файла без каталога.
String _fileName(File file) => file.uri.pathSegments.last;
