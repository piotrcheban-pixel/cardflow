// REDESIGN-18 final integration audit — harness support.
//
// Только аудит. Не входит в CI, не меняет `lib/`, `test/` и `pubspec.yaml`.
// Рендеры — реальные Flutter-виджеты приложения с фейковым data-слоем.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';

import '../../test/helpers/decks_fakes.dart';
import '../audit14/support.dart' show auditCardWith, auditSummaries;

export '../audit14/support.dart'
    show auditCardWith, auditCards, auditSummaries, loadAuditFonts;

/// Корень артефактов интеграционного аудита (относительно `tool/audit18/`).
const String auditRoot = '../../Redesign/audit/final/integration';

/// Корень PNG-рендеров.
const String shotRoot = '$auditRoot/screenshots';

/// Каталог с машинно-читаемыми результатами прогонов.
///
/// `dart:io` разрешает относительные пути от рабочего каталога процесса
/// (`flutter test` запускается из корня пакета), а `matchesGoldenFile` — от
/// каталога теста. Поэтому запись TSV идёт по абсолютному пути, а PNG — по
/// пути относительно теста ([shotRoot]).
String get evidenceAbsRoot =>
    '${Directory.current.path}/Redesign/audit/final/integration/evidence';

/// Один зафиксированный случай: что рендерили и что при этом произошло.
class AuditCase {
  AuditCase({
    required this.id,
    required this.area,
    required this.viewport,
    required this.scale,
    required this.status,
    required this.details,
  });

  final String id;
  final String area;
  final String viewport;
  final double scale;
  final String status; // ok | overflow | exception
  final String details;

  String get line =>
      '$id\t$area\t$viewport\t${scale.toStringAsFixed(2)}\t$status\t$details';
}

/// Приёмник результатов: пишет TSV в `evidence/<file>.tsv` при завершении.
class AuditRecorder {
  AuditRecorder(this.fileName);

  final String fileName;
  final List<AuditCase> cases = <AuditCase>[];

  int get total => cases.length;
  int get failed => cases.where((AuditCase item) => item.status != 'ok').length;

  void add(
    String id,
    String area,
    String viewport,
    double scale,
    String status,
    String details,
  ) {
    cases.add(
      AuditCase(
        id: id,
        area: area,
        viewport: viewport,
        scale: scale,
        status: status,
        details: details.replaceAll('\t', ' ').replaceAll('\n', ' '),
      ),
    );
  }

  /// Пишет TSV; вызывать из `tearDownAll`.
  void flush() {
    final Directory dir = Directory(evidenceAbsRoot);
    dir.createSync(recursive: true);
    final StringBuffer buffer = StringBuffer()
      ..writeln('id\tarea\tviewport\tscale\tstatus\tdetails');
    for (final AuditCase item in cases) {
      buffer.writeln(item.line);
    }
    File('$evidenceAbsRoot/$fileName.tsv').writeAsStringSync(buffer.toString());
  }
}

/// Логический размер + масштаб текста + DPR одного рендера.
class AuditView {
  const AuditView(this.size, {this.scale = 1});

  final Size size;
  final double scale;

  String get label {
    final int w = size.width.round();
    final int h = size.height.round();
    return '${w}x$h';
  }

  String get percentSuffix {
    final int percent = (scale * 100).round();
    return '${percent}pct';
  }

  String get tag => '${label}_$percentSuffix';

  String get viewportLabel {
    final int percent = (scale * 100).round();
    return '$label@$percent%';
  }
}

/// Матрица задания: 320×720, 360×800, 390×844, 430×932, 800×600, 1280×800.
const List<AuditView> kAllViews = <AuditView>[
  AuditView(Size(320, 720)),
  AuditView(Size(360, 800)),
  AuditView(Size(390, 844)),
  AuditView(Size(430, 932)),
  AuditView(Size(800, 600)),
  AuditView(Size(1280, 800)),
];

/// Телефоны на 100/130/150 % — основной акцент аудита.
const List<AuditView> kPhoneScales = <AuditView>[
  AuditView(Size(320, 720), scale: 1.3),
  AuditView(Size(320, 720), scale: 1.5),
  AuditView(Size(360, 800), scale: 1.3),
  AuditView(Size(360, 800), scale: 1.5),
  AuditView(Size(390, 844), scale: 1.3),
  AuditView(Size(390, 844), scale: 1.5),
  AuditView(Size(430, 932), scale: 1.3),
  AuditView(Size(430, 932), scale: 1.5),
];

/// Устанавливает размер, DPR и системный масштаб текста.
void setView(WidgetTester tester, AuditView view) {
  final double ratio = view.size.width >= 1000 ? 1 : 2;
  tester.view.physicalSize = view.size * ratio;
  tester.view.devicePixelRatio = ratio;
  tester.platformDispatcher.textScaleFactorTestValue = view.scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
}

/// Забирает все накопленные исключения (включая overflow RenderFlex).
List<String> drainExceptions(WidgetTester tester) {
  final List<String> messages = <String>[];
  Object? error = tester.takeException();
  while (error != null) {
    final String text = error.toString();
    messages.add(text.split('\n').first.trim());
    error = tester.takeException();
  }
  return messages;
}

/// Классифицирует исключения: overflow отдельно от прочих.
String classify(List<String> messages) {
  if (messages.isEmpty) return 'ok';
  final bool overflow = messages.any(
    (String item) =>
        item.contains('overflowed') || item.contains('RenderFlex overflow'),
  );
  return overflow ? 'overflow' : 'exception';
}

/// Абсолютный каталог PNG (для Directory.createSync: dart:io считает путь
/// от рабочего каталога процесса, а matchesGoldenFile — от каталога теста).
String get shotAbsRoot =>
    '${Directory.current.path}/Redesign/audit/final/integration/screenshots';

/// Создаёт каталог PNG-артефактов для области аудита.
void ensureShotDir(String area) {
  Directory('$shotAbsRoot/$area').createSync(recursive: true);
}

/// Снимает PNG и регистрирует результат рендера в приёмнике.
Future<void> shoot(
  WidgetTester tester, {
  required AuditRecorder recorder,
  required String area,
  required String id,
  required AuditView view,
  bool recordFile = true,
}) async {
  final List<String> messages = drainExceptions(tester);
  final String status = classify(messages);
  recorder.add(
    id,
    area,
    view.viewportLabel,
    view.scale,
    status,
    messages.join(' | '),
  );
  if (!recordFile) return;
  ensureShotDir(area);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$shotRoot/$area/$id.png'),
  );
}

// --- Фикстуры --------------------------------------------------------------

/// Пять колод (главная: несколько колод, KPI, длинные имена).
List<DeckSummary> manySummaries() => auditSummaries();

/// Одна колода.
List<DeckSummary> oneSummary() => <DeckSummary>[
  makeSummary(
    id: 'deck-1',
    name: 'Биология клетки',
    totalCards: 12,
    newCards: 4,
    inProgressCards: 8,
    dueCards: 3,
  ),
];

/// Одна колода с длинным названием (320 px, 150 %).
List<DeckSummary> longNameSummary() => <DeckSummary>[
  makeSummary(
    id: 'deck-1',
    name: 'Квантовая механика и статистическая физика',
    totalCards: 48,
    newCards: 0,
    inProgressCards: 48,
    dueCards: 3,
  ),
];

/// Десять колод — плотный список и прокрутка.
List<DeckSummary> tenSummaries() => <DeckSummary>[
  for (int index = 1; index <= 10; index++)
    makeSummary(
      id: 'deck-$index',
      name: <String>[
        'Биология клетки',
        'История России',
        'Органическая химия',
        'Квантовая механика и статистическая физика',
        'Английские идиомы',
        'Электротехника',
        'Латинский язык',
        'Теория вероятностей',
        'Анатомия человека',
        'Философия науки',
      ][index - 1],
      totalCards: 12 * index,
      newCards: index.isEven ? 0 : 6,
      inProgressCards: 6 * index,
      dueCards: index % 4,
    ),
];

const String kLongAnswer =
    'Трёхфазная цепь — это совокупность трёх однофазных электрических цепей, '
    'в которых действуют три синусоидальные ЭДС одинаковой частоты и амплитуды, '
    'сдвинутые по фазе друг относительно друга на 120 градусов. Такая система '
    'ЭДС создаёт вращающееся магнитное поле, которое приводит во вращение ротор '
    'асинхронного двигателя. Соединение обмоток «звездой» или «треугольником» '
    'позволяет подключать двигатель к сети с разным линейным напряжением.';

const String kLongWordsQuestion =
    'Что такое высокотемпературная сверхпроводимость и низкотемпературная '
    'электротехническая установка?';

/// Текстовая карточка с длинным ответом.
domain.Card textCard({String id = '1'}) => auditCardWith(
  id: id,
  front: 'Что такое трёхфазная цепь?',
  back: kLongAnswer,
  sourceExcerpt:
      'Трёхфазная цепь — совокупность трёх однофазных цепей с ЭДС, сдвинутыми '
      'по фазе на 120 градусов.',
  tags: <String>['электротехника', 'цепи'],
);

/// Очень короткий вопрос и короткий ответ (CF-22, пустота сцены).
domain.Card shortCard({String id = '1'}) =>
    auditCardWith(id: id, front: 'Столица Франции?', back: 'Париж');

/// Длинные неразрывные слова (CF-07 — deferred, поведение фиксируется).
domain.Card longWordsCard({String id = '1'}) => auditCardWith(
  id: id,
  front: kLongWordsQuestion,
  back:
      'Высокотемпературная сверхпроводимость — состояние материала с нулевым '
      'сопротивлением выше температуры кипения жидкого азота.',
);

/// Карточка с изображением на стороне вопроса.
domain.Card imageCard({String id = '1'}) => auditCardWith(
  id: id,
  front: 'Как называется структура, изображённая на схеме?',
  back: 'Митохондрия — органелла, синтезирующая АТФ.',
  questionMedia: const <String>['media-portrait'],
);

/// Карточка с изображением на обеих сторонах.
domain.Card imageBothSidesCard({String id = '1'}) => auditCardWith(
  id: id,
  front: 'Какая органелла изображена?',
  back: 'Митохондрия — органелла, синтезирующая АТФ.',
  questionMedia: const <String>['media-portrait'],
  answerMedia: const <String>['media-portrait'],
);

/// LaTeX-карточка.
domain.Card formulaCard({String id = '1'}) => auditCardWith(
  id: id,
  front: 'Формула периода колебаний математического маятника',
  back: r'$T = 2\pi\sqrt{\dfrac{l}{g}}$',
);

/// Cloze-карточка.
domain.Card clozeCard({String id = '1'}) => makeCard(
  id: id,
  deckId: 'deck-1',
  front: 'Столица Франции — {{c1::Париж}}, а Германии — {{c1::Берлин}}.',
  back: 'Города-столицы.',
  cardType: domain.CardType.cloze,
  state: domain.CardState.review,
  due: DateTime.utc(2025, 1, 1),
  createdAt: DateTime.utc(2025, 1, 1),
);

/// Карточки сессии: [target] первая, дальше нейтральные.
List<domain.Card> sessionWith(domain.Card target, {int total = 9}) =>
    <domain.Card>[
      target,
      for (int index = 2; index <= total; index++)
        auditCardWith(
          id: '$index',
          front: 'Контрольный вопрос $index',
          back: 'Контрольный ответ $index',
        ),
    ];

/// Карточки Study-режимов: короткие уникальные пары.
List<domain.Card> modeCards(int count) => <domain.Card>[
  for (int index = 1; index <= count; index++)
    auditCardWith(
      id: '$index',
      front: 'Понятие $index',
      back: 'Определение $index',
    ),
];

/// Study-режимы с длинным текстом (масштаб, переносы).
List<domain.Card> modeCardsLong(int count) => <domain.Card>[
  for (int index = 1; index <= count; index++)
    auditCardWith(
      id: '$index',
      front:
          'Сформулируйте определение понятия $index и перечислите его основные '
          'свойства, признаки и области применения',
      back:
          'Определение $index — развёрнутое описание с несколькими однородными '
          'частями, которые нужно удержать в памяти целиком.',
    ),
];

/// План сессии с бюджетом времени (time up).
SessionPlan planWithBudget(
  List<domain.Card> cards, {
  Duration budget = const Duration(milliseconds: 1),
}) => SessionPlan(
  cards: cards,
  origin: SessionOrigin.constructor,
  timeBudget: budget,
);

/// Байты «картинки» (портрет из репозитория; читаются в setUpAll теста).
Map<String, MediaMetadata> get auditMediaMetadata =>
    const <String, MediaMetadata>{
      'media-portrait': MediaMetadata(
        provider: 'file',
        kind: GeneratedCardImageKind.photo,
      ),
    };
