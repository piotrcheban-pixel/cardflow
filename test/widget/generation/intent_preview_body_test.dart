/// S5-P4.1c · RED — тело листа «Что я понял» (UI Ц5) после Review B (2-й цикл).
///
/// Контракт правки S5-P4.1c:
/// * extraction-предпросмотр **read-only**: в листе нет `Checkbox` и ключей
///   `intent-preview-pair-toggle-<i>`, нет счётчика «будет упаковано X из N»
///   (ключа `intent-preview-pack-count` нет), зато есть пояснение
///   `AppLocalizations.generationIntentPairsNote`, которое говорит ПРАВДУ:
///   пары с отметкой «требует проверки» **не упаковываются** автоматически —
///   UICE-direct их отбрасывает (они уходят в `UiceCompleted.needsHumanReview`,
///   а не в `cards`);
/// * `IntentPreview.notApplicable` (`bool`, **необязательный** параметр
///   конструктора, по умолчанию `false`) — «текста документа нет, но запуск
///   возможен» (preflight-parity): лист показывает строку
///   `AppLocalizations.generationIntentNotApplicable` вместо баннера остановки,
///   кнопка enabled, пары не строятся;
/// * `buildIntentPreview({..., int? requestedCards})` — N из поля «количество»
///   живёт отдельным полем `IntentPreview.requestedCards` и даёт чип
///   `generationIntentChipCount(20)` = «20 карточек»; оно **не подменяет**
///   `constraints.exactCardCount`, поэтому валидатор считает по тексту
///   запроса (конфликт «ровно 10 карточек / 50 концептов» остаётся, хотя в
///   поле формы может стоять 100);
/// * scope-строки нейтральные: `generationIntentScopeIncluded` =
///   «раздел(ы): {numbers}», `generationIntentScopeExcluded` =
///   «кроме: {numbers}» — без плюрализации «разделы».
///
/// Сохранены сценарии S5-P4.1: ValidationOk (чипы/кнопка/Semantics),
/// ValidationAmbiguous (баннер/подсказки/disabled), 150 % без переполнений,
/// `IntentPreviewRow`, сигнатура `showIntentPreviewSheet`.
///
/// **Честная фиксация RED (S5-P4.1c):** символы
/// `generationIntentPairsNote`, `generationIntentNotApplicable`,
/// `IntentPreview.notApplicable` и параметр `requestedCards` уже есть; нет
/// только поля `IntentPreview.requestedCards` (его проверяет unit-тест —
/// compile-level RED, бриф §RED это разрешает). Этот файл компилируется и
/// падает на ассертах: note ещё утверждает автоматическую упаковку всех пар,
/// а `requestedCards` ещё подменяет ограничение — лист покажет конфликтное
/// число из поля, а не из текста. После фикса те же проверки зелёные без
/// правок тестов.
///
/// Пользовательские строки — только `AppLocalizations`. Ключи виджетов:
/// * `intent-preview-generate` — кнопка «Сгенерировать» (ключ на самой кнопке);
/// * `intent-preview-banner` — баннер причины `ValidationAmbiguous`;
/// * `intent-preview-ok` — зелёная строка `ValidationOk`;
/// * `intent-preview-chip-{count,format,scope,style,content}` — чипы ограничений;
/// * `intent-preview-pair-<i>` — строка пары, `i` с нуля.
/// Ключи `intent-preview-pair-toggle-<i>` и `intent-preview-pack-count` объявлены
/// **мёртвыми** — тест проверяет их отсутствие.
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/core/document/pairing_pipeline.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/pedagogical_style.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/generation/generation_error_message.dart';
import 'package:tezo/ui/generation/intent_preview_service.dart';
import 'package:tezo/ui/generation/intent_preview_sheet.dart';

import '../../helpers/pump_app.dart';

/// Категории чипов ограничений: count/format/scope/style/content-types.
const List<String> _chipCategories = <String>[
  'count',
  'format',
  'scope',
  'style',
  'content',
];

/// Валидация прошла: по preview видны все 5 категорий ограничений.
const IntentPreview _okPreview = IntentPreview(
  constraints: UserHardConstraints(
    exactCardCount: 7,
    forcedCardFormat: CardFormat.cloze,
    scope: DocumentScope(includeSegments: <int>{2}),
    pedagogicalStyle: PedagogicalStyle.examConceptual,
    allowedContentTypes: <ContentTypeConstraint>{
      ContentTypeConstraint.formulas,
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
      'Нельзя одновременно просить 0 карточек и полное покрытие документа. '
      'Укажите число карточек или снимите требование покрытия.',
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

/// Документ для проверки N из поля «количество»: разбор строит
/// `buildIntentPreview` (чистые офлайновые правила, без сети и LLM).
const String _article = '''
# Глава 1
Фотосинтез — это процесс преобразования энергии света в химическую энергию.

# Глава 2
Масса зависит от объёма тела.
''';

/// «Текста документа нет, но запускать можно» (preflight-parity, D-043).
///
/// `notApplicable` — новый **необязательный** параметр конструктора
/// (по умолчанию `false`): иначе каждый существующий `IntentPreview` в `lib/`
/// и тестах пришлось бы править ради одного сценария. Ограничения запроса
/// сохраняются как есть: запрос «раздел 3» на пустом тексте не должен давать
/// ложный `outOfScopeRange` и блокировать кнопку.
const IntentPreview _notApplicablePreview = IntentPreview(
  constraints: UserHardConstraints(
    scope: DocumentScope(includeSegments: <int>{3}),
  ),
  mode: GenerationMode.standardQA,
  validation: ValidationOk(),
  notApplicable: true,
);

void main() {
  Future<void> pumpBody(
    WidgetTester tester, {
    required IntentPreview preview,
    VoidCallback? onGenerate,
    Size size = const Size(390, 1600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: IntentPreviewBody(preview: preview, onGenerate: onGenerate),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder generateButton() => find.byKey(const Key('intent-preview-generate'));

  testWidgets(
    'ValidationOk: чипы ограничений, кнопка enabled, onGenerate ровно 1 раз',
    (WidgetTester tester) async {
      int calls = 0;
      await pumpBody(tester, preview: _okPreview, onGenerate: () => calls++);
      final AppLocalizations l10n = l10nOf(tester);

      expect(
        find.byKey(const Key('intent-preview-banner')),
        findsNothing,
        reason: 'при ValidationOk баннера причины нет',
      );
      expect(
        find.text(l10n.generationIntentNotApplicable),
        findsNothing,
        reason:
            'notApplicable=false: строки «текста нет» нет на обычном preview',
      );
      for (final String category in _chipCategories) {
        final Finder chip = find.byKey(Key('intent-preview-chip-$category'));
        expect(chip, findsOneWidget, reason: 'нет чипа «$category»');
        expect(
          plainTextUnder(tester, chip).trim(),
          isNotEmpty,
          reason: 'чип «$category» без текста',
        );
      }
      // Чипы показывают значения из preview, а не заглушку.
      expect(
        plainTextUnder(
          tester,
          find.byKey(const Key('intent-preview-chip-count')),
        ),
        contains('7'),
        reason: 'чип количества должен нести exactCardCount из preview',
      );
      expect(
        plainTextUnder(
          tester,
          find.byKey(const Key('intent-preview-chip-scope')),
        ),
        contains('2'),
        reason: 'чип области должен нести номер раздела из preview',
      );

      expect(generateButton(), findsOneWidget);
      await tester.tap(generateButton());
      await tester.pump();
      expect(calls, 1, reason: 'onGenerate вызывается ровно один раз на тап');
    },
  );

  testWidgets(
    'ValidationAmbiguous: баннер с причиной и подсказками, кнопка disabled',
    (WidgetTester tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      int calls = 0;
      await pumpBody(
        tester,
        preview: _ambiguousPreview,
        onGenerate: () => calls++,
      );
      final AppLocalizations l10n = l10nOf(tester);
      final String reason = validationReasonMessage(
        l10n,
        _ambiguousValidation.reasonCode,
      );

      expect(
        find.byKey(const Key('intent-preview-banner')),
        findsOneWidget,
        reason: 'при ValidationAmbiguous виден баннер причины',
      );
      expect(
        find.text(reason),
        findsOneWidget,
        reason: 'заголовок причины — строка ARB validationReasonMessage',
      );
      expect(
        find.text(_ambiguousValidation.userMessage),
        findsOneWidget,
        reason: 'подробность баннера — userMessage из ValidationAmbiguous',
      );
      expect(_ambiguousValidation.suggestedFixes, isNotEmpty);
      for (final String fix in _ambiguousValidation.suggestedFixes) {
        expect(
          find.text(fix),
          findsOneWidget,
          reason: 'нет пункта «как исправить»: $fix',
        );
      }
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(reason))),
        findsWidgets,
        reason: 'причина остановки должна читаться скринридером',
      );

      await tester.tap(generateButton(), warnIfMissed: false);
      await tester.pump();
      expect(calls, 0, reason: 'при ValidationAmbiguous кнопка disabled');
      semantics.dispose();
    },
  );

  testWidgets(
    'Extraction read-only: 3 пары, 1 бейдж, note о неупакованных, без '
    'Checkbox и счётчика',
    (WidgetTester tester) async {
      await pumpBody(tester, preview: _extractionPreview);
      final AppLocalizations l10n = l10nOf(tester);

      expect(
        find.text(l10n.generationIntentExtractionTitle),
        findsOneWidget,
        reason: 'секция дословного извлечения остаётся',
      );
      for (var index = 0; index < _extractionPairs.length; index++) {
        final QaBlockPair pair = _extractionPairs[index];
        expect(
          find.byKey(Key('intent-preview-pair-$index')),
          findsOneWidget,
          reason: 'нет строки пары $index',
        );
        expect(
          find.text(pair.questionRaw),
          findsOneWidget,
          reason: 'не виден вопрос пары $index',
        );
        expect(
          find.text(pair.answerRaw),
          findsOneWidget,
          reason: 'не виден ответ пары $index',
        );
      }

      // Отметка «требует проверки» — ровно у пары с needsHumanReview. Такие
      // пары UICE-direct отбрасывает (review, а не cards) — note обязан
      // сказать это правдиво.
      expect(
        find.text(l10n.generationIntentReviewBadge),
        findsOneWidget,
        reason: 'бейдж должен быть ровно у пары с needsHumanReview',
      );

      // Read-only: мёртвого контрола исключения пар больше нет (D-043).
      expect(
        find.byType(Checkbox),
        findsNothing,
        reason: 'исключение пар убрано: в листе нет ни одного Checkbox',
      );
      for (var index = 0; index < _extractionPairs.length; index++) {
        expect(
          find.byKey(Key('intent-preview-pair-toggle-$index')),
          findsNothing,
          reason: 'переключатель пары $index — мёртвый контрол, его нет',
        );
      }

      // Счётчика «будет упаковано X из N» больше нет.
      expect(
        find.byKey(const Key('intent-preview-pack-count')),
        findsNothing,
        reason: 'счётчик упаковки убран вместе с исключением пар',
      );
      expect(
        find.textContaining(RegExp(r'упаковано\s+\d+\s+из\s+\d+')),
        findsNothing,
        reason: 'ни одной строки «будет упаковано X из N»',
      );

      // Вместо счётчика — честное пояснение: пары с отметкой «требует
      // проверки» не упаковываются автоматически (UICE-direct их отбрасывает).
      final String pairsNote = l10n.generationIntentPairsNote;
      expect(
        find.byKey(const Key('intent-preview-pairs-note')),
        findsOneWidget,
        reason: 'note секции извлечения обязан быть виден в листе',
      );
      expect(
        find.text(pairsNote),
        findsOneWidget,
        reason: 'note объясняет судьбу пар с отметкой «требует проверки»',
      );
      expect(
        pairsNote.toLowerCase(),
        contains('не упаковываются'),
        reason:
            'note обязан говорить правду: помеченные «требует проверки» пары '
            'отбрасывает UICE-direct, а не упаковывает',
      );

      // Тап по паре ничего не исключает: строки остаются на месте.
      final Finder reviewPair = find.byKey(const Key('intent-preview-pair-1'));
      await tester.ensureVisible(reviewPair);
      await tester.pump();
      await tester.tap(reviewPair);
      await tester.pump();
      expect(
        find.text(_extractionPairs[1].questionRaw),
        findsOneWidget,
        reason: 'read-only: тап по паре не скрывает её',
      );
      expect(
        find.text(l10n.generationIntentReviewBadge),
        findsOneWidget,
        reason: 'read-only: отметка «требует проверки» остаётся одна',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'notApplicable: строка-пояснение, ValidationOk, кнопка enabled, пар нет',
    (WidgetTester tester) async {
      int calls = 0;
      await pumpBody(
        tester,
        preview: _notApplicablePreview,
        onGenerate: () => calls++,
      );
      final AppLocalizations l10n = l10nOf(tester);

      expect(
        find.byKey(const Key('intent-preview-banner')),
        findsNothing,
        reason: 'notApplicable не показывает баннер остановки',
      );
      expect(
        find.byKey(const Key('intent-preview-ok')),
        findsOneWidget,
        reason: 'validation = ValidationOk: запускать можно',
      );
      expect(
        find.text(l10n.generationIntentNotApplicable),
        findsOneWidget,
        reason: 'лист честно объясняет: текста документа нет',
      );
      expect(
        find.text(l10n.generationIntentExtractionTitle),
        findsNothing,
        reason: 'карточки не строятся: секции извлечения нет',
      );
      expect(
        find.byKey(const Key('intent-preview-pair-0')),
        findsNothing,
        reason: 'пар нет',
      );

      await tester.tap(generateButton());
      await tester.pump();
      expect(
        calls,
        1,
        reason: 'при notApplicable кнопка enabled: прогон возможен',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'N из поля количества: чип «20 карточек», ограничение и валидатор — '
    'из текста',
    (WidgetTester tester) async {
      const String requestText = 'Ровно 7 карточек по теме энтропии';
      // Контроль фикстуры: без поля «количество» число из запроса — 7.
      expect(
        buildIntentPreview(
          requestText: requestText,
          documentText: _article,
        ).constraints.exactCardCount,
        7,
        reason: '«ровно 7 карточек» парсится в 7 (контроль фикстуры)',
      );

      final IntentPreview preview = buildIntentPreview(
        requestText: requestText,
        documentText: _article,
        requestedCards: 20,
      );
      await pumpBody(tester, preview: preview, onGenerate: () {});
      final AppLocalizations l10n = l10nOf(tester);
      final Finder chip = find.byKey(const Key('intent-preview-chip-count'));

      // requestedCards — не ограничение: constraints и валидатор остаются
      // при числе из текста, а чип показывает N из поля формы.
      expect(
        preview.constraints.exactCardCount,
        7,
        reason: 'поле «количество» не подменяет «ровно 7» в constraints',
      );
      expect(
        preview.validation,
        isA<ValidationOk>(),
        reason: 'валидатор считает по тексту: 7 карточек — без конфликта',
      );
      expect(chip, findsOneWidget, reason: 'N из поля количества даёт чип');
      expect(
        plainTextUnder(tester, chip).trim(),
        l10n.generationIntentChipCount(20),
        reason: 'чип показывает 20 карточек из поля, а не 7 из текста',
      );
      expect(
        find.text(l10n.generationIntentChipCount(7)),
        findsNothing,
        reason: '7 из запроса не перебивает 20 из поля «количество»',
      );
    },
  );

  testWidgets(
    'Конфликт из текста не отменяется полем: чип 100, баннер по «10 / 50»',
    (WidgetTester tester) async {
      const String requestText = 'Ровно 10 карточек, покрой все 50 концептов';
      final IntentPreview preview = buildIntentPreview(
        requestText: requestText,
        documentText: _article,
        requestedCards: 100,
      );
      int calls = 0;
      await pumpBody(tester, preview: preview, onGenerate: () => calls++);
      final AppLocalizations l10n = l10nOf(tester);

      expect(
        preview.constraints.exactCardCount,
        10,
        reason: '«ровно 10 карточек» из текста — ограничение валидатора',
      );
      expect(
        preview.validation,
        isA<ValidationAmbiguous>(),
        reason:
            'валидатор считает по тексту: 10 карточек < 50 концептов — '
            'конфликт (100 из поля формы его не снимает)',
      );
      expect(
        plainTextUnder(
          tester,
          find.byKey(const Key('intent-preview-chip-count')),
        ).trim(),
        l10n.generationIntentChipCount(100),
        reason: 'чип по-прежнему показывает N из поля «количество»',
      );

      expect(
        find.byKey(const Key('intent-preview-banner')),
        findsOneWidget,
        reason: 'баннер остановки — из текстового конфликта, не из поля',
      );
      expect(
        find.text(
          validationReasonMessage(
            l10n,
            ValidationReasonCode.zeroCountFullCoverageConflict,
          ),
        ),
        findsOneWidget,
        reason: 'причина — zeroCountFullCoverageConflict из текста',
      );
      // Проверка доменная, а не по вхождению текста: `find.textContaining`
      // находит 3 Text (userMessage + две подсказки suggestedFixes), поэтому
      // смысл фиксируется по самому `ValidationAmbiguous`, а виджет — по его
      // точному `userMessage`.
      final ValidationAmbiguous conflict =
          preview.validation as ValidationAmbiguous;
      expect(
        conflict.userMessage,
        allOf(contains('ровно 10 карточек'), contains('50 концептов')),
        reason: 'сообщение спорит с числом из текста, а не с 100 из поля',
      );
      expect(
        find.text(conflict.userMessage),
        findsOneWidget,
        reason: 'баннер показывает ровно userMessage конфликта из текста',
      );

      await tester.tap(generateButton(), warnIfMissed: false);
      await tester.pump();
      expect(calls, 0, reason: 'конфликт из текста блокирует запуск');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Scope-строки нейтральные: «раздел(ы): N» и «кроме: N»', (
    WidgetTester tester,
  ) async {
    await pumpBody(tester, preview: _okPreview);
    final AppLocalizations l10n = l10nOf(tester);
    final String included = l10n.generationIntentScopeIncluded('2');
    final String excluded = l10n.generationIntentScopeExcluded('3');

    expect(included.trim(), isNotEmpty);
    expect(excluded.trim(), isNotEmpty);
    expect(
      included.toLowerCase(),
      isNot(contains('разделы')),
      reason: 'плюрализация убрана: «раздел(ы): {numbers}»',
    );
    expect(
      excluded.toLowerCase(),
      isNot(contains('разделы')),
      reason: 'плюрализация убрана: «кроме: {numbers}»',
    );

    // Чип листа использует ту же нейтральную строку включения.
    expect(
      plainTextUnder(
        tester,
        find.byKey(const Key('intent-preview-chip-scope')),
      ).trim(),
      included,
      reason: 'чип области показывает нейтральную строку включения',
    );

    // Обе строки — в сводке области: включение и исключение.
    final String summary = intentScopeSummary(
      l10n,
      const DocumentScope(includeSegments: <int>{2}, excludeSegments: <int>{3}),
    );
    expect(summary, contains(included));
    expect(summary, contains(excluded));
    expect(
      summary.toLowerCase(),
      isNot(contains('разделы')),
      reason: 'scope-строка в сводке нейтральна',
    );
  });

  testWidgets('390×844, textScale 1.5: нет переполнений', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: const Scaffold(
          body: IntentPreviewBody(preview: _ambiguousPreview),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.takeException(),
      isNull,
      reason: 'при 150 % длинный баннер не должен переполнять 390×844',
    );
    expect(
      find.byKey(const Key('intent-preview-banner')),
      findsOneWidget,
      reason: 'верх баннера остаётся доступным при 150 %',
    );
  });

  testWidgets('Semantics: у кнопки есть подпись и флаг button', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await pumpBody(tester, preview: _okPreview, onGenerate: () {});
    final AppLocalizations l10n = l10nOf(tester);

    final SemanticsNode node = tester.getSemantics(generateButton());
    expect(
      node.flagsCollection.isButton,
      isTrue,
      reason: 'кнопка генерации должна быть кнопкой в дереве семантики',
    );
    expect(
      node.label,
      contains(l10n.generationStart),
      reason: 'семантическая подпись кнопки — строка ARB generationStart',
    );
    semantics.dispose();
  });

  testWidgets('IntentPreviewRow: показывает summary и вызывает onTap', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    const String summary = 'Обычный запрос · 7 карточек';
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: IntentPreviewRow(summary: summary, onTap: () => taps++),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(summary), findsOneWidget);
    await tester.tap(find.text(summary));
    await tester.pump();
    expect(taps, 1, reason: 'тап по строке-входу открывает лист (onTap)');
  });

  test('showIntentPreviewSheet: сигнатура точки входа из контракта', () {
    final Future<void> Function(
      BuildContext context, {
      required IntentPreview preview,
      VoidCallback? onGenerate,
    })
    openSheet = showIntentPreviewSheet;
    expect(openSheet, isNotNull);
  });
}
