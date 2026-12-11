/// S5-P4.1-V · Временный screenshot-harness листа «Что я понял».
///
/// Снимает 16 PNG: `row|ok|ambiguous|extraction` × `light|dark` × textScale
/// 1.0|1.5, логический экран 390×844 при `pixelRatio: 2` (PNG 780×1688).
/// Реальные шрифты Inter/Manrope подкладываются через `FontLoader`, тема —
/// продовая (`AppTheme` + `M3EThemeData.fromMaterial` из `appBuilderWith`).
///
/// Данные — core-типы UICE, собранные напрямую (без сети и LLM):
/// ограничения → `ValidationOk`/`ValidationAmbiguous`, пары — `QaBlockPair`.
///
/// Запуск только по явной двери `TEZO_SHOTS=1`; обычный `fvm flutter test`
/// не пишет ни одного файла:
/// ```
/// $env:TEZO_SHOTS='1'
/// fvm flutter test --no-pub test/tmp/intent_preview_shots_test.dart
/// ```
/// Результат: `orchestration/orch3/shots/s5-p4/`.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/core/document/pairing_pipeline.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/pedagogical_style.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/generation/intent_preview_service.dart';
import 'package:tezo/ui/generation/intent_preview_sheet.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../helpers/pump_app.dart';

/// Логический размер снимка (как в брифе и в мобильных макетах приложения).
const ui.Size _shotSize = ui.Size(390, 844);

/// Минимальный ожидаемый вес PNG: снимок 780×1688 не бывает меньше 10 КБ.
const int _minShotBytes = 10 * 1024;

/// «ok»: `ValidationOk` и заполненные ограничения (count/format/scope/style/
/// content types) — 20 карточек, cloze, глава 2, eli5, формулы + определения.
const IntentPreview _okPreview = IntentPreview(
  constraints: UserHardConstraints(
    exactCardCount: 20,
    forcedCardFormat: CardFormat.cloze,
    scope: DocumentScope(headingQueries: <String>['глава 2']),
    pedagogicalStyle: PedagogicalStyle.eli5,
    allowedContentTypes: <ContentTypeConstraint>{
      ContentTypeConstraint.formulas,
      ContentTypeConstraint.definitionsOnly,
    },
  ),
  mode: GenerationMode.standardQA,
  validation: ValidationOk(),
);

/// Дословное извлечение: 3 пары, у второй `needsHumanReview == true`.
const List<QaBlockPair> _extractionPairs = <QaBlockPair>[
  QaBlockPair(
    questionRaw: 'Что такое энтропия?',
    answerRaw: 'Мера неопределённости состояния.',
    confidence: 0.95,
    anchor: 'Мера неопределённости состояния.',
    needsHumanReview: false,
    number: 1,
  ),
  QaBlockPair(
    questionRaw: 'Что такое энтальпия?',
    answerRaw: 'Функция состояния: внутренняя энергия плюс работа.',
    confidence: 0.4,
    anchor: 'Функция состояния: внутренняя энергия плюс работа.',
    needsHumanReview: true,
    number: 2,
  ),
  QaBlockPair(
    questionRaw: 'Что такое энтропийный баланс?',
    answerRaw: 'Равенство притока и оттока энтропии.',
    confidence: 0.9,
    anchor: 'Равенство притока и оттока энтропии.',
    needsHumanReview: false,
    number: 3,
  ),
];

const IntentPreview _extractionPreview = IntentPreview(
  constraints: UserHardConstraints.none,
  mode: GenerationMode.directExtractionMatching,
  validation: ValidationOk(),
  pairs: _extractionPairs,
);

/// Остановка до запуска: «0 карточек» против «полного покрытия».
const ValidationAmbiguous _ambiguousValidation = ValidationAmbiguous(
  reasonCode: ValidationReasonCode.zeroCountFullCoverageConflict,
  userMessage:
      'Нельзя одновременно просить 0 карточек и полное покрытие '
      'документа. Укажите число карточек или снимите требование покрытия.',
  suggestedFixes: <String>[
    'Выберите: ровно N карточек (не меньше одной) ИЛИ полное покрытие '
        'документа.',
    'Снимите «полное покрытие», если карточек не нужно.',
  ],
);

const IntentPreview _ambiguousPreview = IntentPreview(
  constraints: UserHardConstraints(
    exactCardCount: 0,
    rawDirectives: <String>['coverage:full'],
  ),
  mode: GenerationMode.standardQA,
  validation: _ambiguousValidation,
);

/// Сценарий снимка: имя файла, дерево и необязательная подготовка.
///
/// `afterPump` выполняется после стабилизации кадров и до `toImage` — так
/// сценарий `extraction` проверяет read-only контракт: три пары, ровно одна
/// отметка «требует проверки», пояснение [AppLocalizations.generationIntentPairsNote]
/// и ни одного `Checkbox`, после чего прокручивает лист к секции дословного
/// извлечения.
class _Scenario {
  _Scenario({required this.name, required this.screen, this.afterPump});

  final String name;
  final Widget Function(BuildContext context) screen;
  final Future<void> Function(WidgetTester tester)? afterPump;
}

/// Строка-вход `IntentPreviewRow` на холсте экрана (`Scaffold`).
Widget _rowScreen(BuildContext context) {
  final AppLocalizations l10n = AppLocalizations.of(context);
  return Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xxl,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            IntentPreviewRow(
              summary: constraintSummary(_okPreview, l10n),
              onTap: _noop,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Тело листа «Что я понял» на холсте экрана (полная высота, без оболочки).
Widget _bodyScreen(IntentPreview preview) {
  return Scaffold(
    body: IntentPreviewBody(preview: preview, onGenerate: _noop),
  );
}

/// Проверяет read-only контракт извлечения и показывает его секцию.
///
/// Review B (D-043): исключать пары больше нельзя — все найденные пары
/// упаковываются в карточки автоматически, а отметка «требует проверки» —
/// информация о паре, не переключатель. Снимок обязан зафиксировать этот
/// контракт: три пары, ровно один бейдж, пояснение `generationIntentPairsNote`
/// и ни одного `Checkbox`/счётчика упаковки.
Future<void> _verifyReadOnlyExtractionAndReveal(WidgetTester tester) async {
  final AppLocalizations l10n = AppLocalizations.of(
    tester.element(find.byType(IntentPreviewBody)),
  );

  expect(_extractionPairs, hasLength(3), reason: 'сценарий — ровно 3 пары');
  for (var index = 0; index < _extractionPairs.length; index++) {
    expect(
      find.byKey(ValueKey<String>('intent-preview-pair-$index')),
      findsOneWidget,
      reason: 'в листе нет строки пары $index',
    );
  }

  // Отметка «требует проверки» — ровно у пары с needsHumanReview и только как
  // информация: упаковка от неё не зависит.
  expect(
    find.text(l10n.generationIntentReviewBadge),
    findsOneWidget,
    reason: 'ровно один бейдж «требует проверки»',
  );

  // Read-only: мёртвого контрола исключения пар в листе нет (D-043).
  expect(
    find.byType(Checkbox),
    findsNothing,
    reason: 'в листе не должно быть ни одного Checkbox',
  );
  for (var index = 0; index < _extractionPairs.length; index++) {
    expect(
      find.byKey(ValueKey<String>('intent-preview-pair-toggle-$index')),
      findsNothing,
      reason: 'переключатель пары $index — мёртвый контрол, его нет',
    );
  }
  expect(
    find.byKey(const ValueKey<String>('intent-preview-pack-count')),
    findsNothing,
    reason: 'счётчика «будет упаковано X из N» больше нет',
  );
  expect(
    find.textContaining(RegExp(r'упаковано\s+\d+\s+из\s+\d+')),
    findsNothing,
    reason: 'ни одной строки «будет упаковано X из N»',
  );

  // Вместо счётчика — пояснение: все пары упаковываются автоматически.
  expect(
    find.byKey(const ValueKey<String>('intent-preview-pairs-note')),
    findsOneWidget,
    reason: 'note об автоматической упаковке должен быть в листе',
  );
  expect(
    find.text(l10n.generationIntentPairsNote),
    findsOneWidget,
    reason: 'виден текст generationIntentPairsNote',
  );

  final Finder extractionTitle = find.text(
    l10n.generationIntentExtractionTitle,
  );
  expect(extractionTitle, findsOneWidget);
  // На 150 % секция ниже вьюпорта: подводим её заголовок к верху листа.
  await tester.ensureVisible(extractionTitle);
  await tester.pump();
}

void _noop() {}

void main() {
  // Обычный прогон не пишет файлы: единственная дверь — `TEZO_SHOTS`
  // (бриф S5-P4.1-V §«Как»).
  if (!Platform.environment.containsKey('TEZO_SHOTS')) {
    test('intent preview shots: skipped without TEZO_SHOTS', () {});
    return;
  }

  final Directory out = Directory('orchestration/orch3/shots/s5-p4');
  final List<Map<String, Object>> report = <Map<String, Object>>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Tofu-иконки: `flutter_test` не подкладывает шрифт MaterialIcons, поэтому
    // `Icons.*` в снимках рисовались квадратами. Регистрируем шрифт явно —
    // фреймворковый asset `fonts/MaterialIcons-Regular.otf` уже лежит в
    // `rootBundle` теста. Обязательно до первого `pumpWidget`.
    final FontLoader materialIcons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    final FontLoader inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    final FontLoader manrope = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope-Variable.ttf'));
    await materialIcons.load();
    await inter.load();
    await manrope.load();
  });

  List<_Scenario> scenarios() => <_Scenario>[
    _Scenario(name: 'row', screen: _rowScreen),
    _Scenario(
      name: 'ok',
      screen: (BuildContext context) => _bodyScreen(_okPreview),
    ),
    _Scenario(
      name: 'ambiguous',
      screen: (BuildContext context) => _bodyScreen(_ambiguousPreview),
    ),
    _Scenario(
      name: 'extraction',
      screen: (BuildContext context) => _bodyScreen(_extractionPreview),
      afterPump: _verifyReadOnlyExtractionAndReveal,
    ),
  ];

  /// Снимает один PNG 390×844 @ DPR 2 в `orchestration/orch3/shots/s5-p4/`.
  Future<void> shoot(
    WidgetTester tester, {
    required _Scenario scenario,
    required ui.Brightness brightness,
    required double textScale,
  }) async {
    final GlobalKey boundaryKey = GlobalKey();
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    tester.view.physicalSize = _shotSize;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ru'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: ruLocalizationDelegates,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: brightness == ui.Brightness.dark
              ? ThemeMode.dark
              : ThemeMode.light,
          navigatorKey: navigatorKey,
          builder: (BuildContext context, Widget? child) =>
              appBuilderWith(context, child, navigatorKey),
          home: Builder(builder: scenario.screen),
        ),
      ),
    );
    for (var frame = 0; frame < 24; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    final Future<void> Function(WidgetTester)? afterPump = scenario.afterPump;
    if (afterPump != null) {
      await afterPump(tester);
      await tester.pump(const Duration(milliseconds: 300));
    }

    final RenderRepaintBoundary boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    ByteData? data;
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      data = await image.toByteData(format: ui.ImageByteFormat.png);
    });
    final String name =
        '${scenario.name}-${brightness.name}-'
        'text${textScale.toStringAsFixed(1)}';
    out.createSync(recursive: true);
    final File file = File('${out.path}/$name.png');
    file.writeAsBytesSync(data!.buffer.asUint8List(), flush: true);
    report.add(<String, Object>{'name': name, 'bytes': file.lengthSync()});
  }

  testWidgets(
    'intent preview shots: 4 states × light/dark × textScale 1.0/1.5',
    (WidgetTester tester) async {
      for (final _Scenario scenario in scenarios()) {
        for (final ui.Brightness brightness in <ui.Brightness>[
          ui.Brightness.light,
          ui.Brightness.dark,
        ]) {
          for (final double textScale in <double>[1.0, 1.5]) {
            await shoot(
              tester,
              scenario: scenario,
              brightness: brightness,
              textScale: textScale,
            );
          }
        }
      }

      expect(report, hasLength(16), reason: '16 снимков по брифу');
      for (final Map<String, Object> item in report) {
        final int bytes = item['bytes']! as int;
        expect(
          bytes,
          greaterThan(_minShotBytes),
          reason: '${item['name']}: $bytes B (< 10 КБ)',
        );
      }
      // ignore: avoid_print
      print('INTENT_SHOT_FILES ${report.length}');
      for (final Map<String, Object> item in report) {
        // ignore: avoid_print
        print('INTENT_SHOT ${item['name']} ${item['bytes']}B');
      }
    },
  );
}
