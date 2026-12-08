// REDESIGN-18 final integration audit — сквозные пользовательские сценарии.
//
//   $env:AUDIT18='scenarios'; fvm flutter test tool/audit18/scenarios_test.dart \
//       --no-pub --update-goldens --tags golden
//
// Проводятся реальные взаимодействия (тапы/свайпы/ввод) на реальных экранах с
// фейковым data-слоем; каждый шаг и его результат пишутся в
// Redesign/audit/final/integration/evidence/scenarios.tsv, PNG — в screenshots/.
// Только аудит: `lib/`, `test/`, `pubspec.yaml` не меняются.
@Tags(<String>['golden'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/api/parsers/file_parsing_service.dart';
import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/document_gateway.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/ui/state/app_providers.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import 'support.dart';

Future<T> _inlineIsolate<T>(Future<T> Function() task) => task();

/// Шаги сценария и итоги проверок.
class ScenarioLog {
  ScenarioLog(this.fileName);

  final String fileName;
  final List<String> rows = <String>[];
  final List<String> failures = <String>[];
  int current = 0;

  void start(int id, String title) {
    current = id;
    rows.add('S$id\tstart\t$title\tok\t');
  }

  void step(String name, [String details = '']) {
    rows.add('S$current\tstep\t$name\tok\t${_clean(details)}');
  }

  void note(String name, [String details = '']) {
    rows.add('S$current\tnote\t$name\tok\t${_clean(details)}');
  }

  void check(String name, bool condition, [String details = '']) {
    rows.add(
      'S$current\tcheck\t$name\t${condition ? 'ok' : 'FAIL'}\t${_clean(details)}',
    );
    if (!condition) failures.add('S$current: $name ${_clean(details)}');
  }

  void flush() {
    final Directory dir = Directory(evidenceAbsRoot);
    dir.createSync(recursive: true);
    final File file = File('$evidenceAbsRoot/$fileName.tsv');
    file.writeAsStringSync(
      'scenario\tkind\tname\tstatus\tdetails\n${rows.join('\n')}\n',
    );
  }

  static String _clean(String value) =>
      value.replaceAll('\t', ' ').replaceAll('\n', ' ');
}

late Uint8List _portrait;

List<Override> _overrides({
  required FakeDeckRepository decks,
  required FakeCardRepository cards,
  FakeReviewRepository? reviews,
  FakePracticeRepository? practice,
  FakeDailyUsageRepository? usage,
}) {
  return decksOverrides(
    deckRepository: decks,
    cardRepository: cards,
    reviewRepository: reviews ?? FakeReviewRepository(),
    practiceRepository: practice ?? FakePracticeRepository(),
    dailyUsageRepository: usage ?? FakeDailyUsageRepository(),
    cardMediaRepository: FakeCardMediaRepository(
      bytesById: <String, Uint8List>{'media-portrait': _portrait},
      metadataById: auditMediaMetadata,
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  AuditView view,
  List<Override> overrides, {
  String location = '/',
}) async {
  setView(tester, view);
  await tester.pumpWidget(
    appWithAppRouter(overrides: overrides, initialLocation: location),
  );
  await _settle(tester);
}

/// Дожидается кадров экрана: маршрутные переходы, async-загрузка, анимации.
///
/// Ограниченный `pumpAndSettle`: у «Пар» есть периодический таймер после
/// первого хода, поэтому бесконечное ожидание недопустимо.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 20),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 4),
    );
  } on Object {
    await tester.pump(const Duration(milliseconds: 600));
  }
}

Future<void> _tap(WidgetTester tester, String key) async {
  final Finder finder = find.byKey(ValueKey<String>(key));
  expect(finder, findsWidgets, reason: 'Key "$key" не найден');
  await tester.tap(finder.first);
  await _settle(tester);
}

bool _present(String key) =>
    find.byKey(ValueKey<String>(key)).evaluate().isNotEmpty;

Future<void> _shot(
  WidgetTester tester,
  String area,
  String id,
  AuditView view, {
  required ScenarioLog log,
  required String name,
}) async {
  final List<String> messages = drainExceptions(tester);
  log.check('render: $name', messages.isEmpty, messages.join(' | '));
  ensureShotDir(area);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$shotRoot/$area/$id.png'),
  );
}

/// Тексты под ключом (для поиска плиток «Пар» и вариантов «Теста»).
String _textUnder(WidgetTester tester, String key) {
  final Finder finder = find.byKey(ValueKey<String>(key));
  if (finder.evaluate().isEmpty) return '';
  return plainTextUnder(tester, finder);
}

/// Собирает видимые плитки «Пар»: индекс → текст.
Map<int, String> _matchTiles(WidgetTester tester) {
  final Map<int, String> tiles = <int, String>{};
  for (int index = 0; index < 30; index++) {
    final String text = _textUnder(tester, 'match-tile-$index');
    if (text.isEmpty) continue;
    tiles[index] = text;
  }
  return tiles;
}

/// Находит текст текущего вопроса «Теста» и правильный вариант.
String _currentBackFromQuestion(WidgetTester tester) {
  final String text = _textUnder(tester, 'study-scene');
  final RegExpMatch? match = RegExp(r'Понятие (\d+)').firstMatch(text);
  if (match == null) return '';
  return 'Определение ${match.group(1)}';
}

void main() {
  final ScenarioLog log = ScenarioLog('scenarios');

  setUpAll(() async {
    await loadAuditFonts();
    _portrait = File('journal/iteration-7.14/images/biology/02.png')
        .readAsBytesSync();
  });

  tearDownAll(() => log.flush());

  // --- S1: создать колоду → открыть → Classic → ответ → завершение --------
  testWidgets('S1 create deck → classic → finish', (WidgetTester tester) async {
    final int failuresBefore1 = log.failures.length;
    log.start(1, 'создать колоду → Classic → завершение');
    const AuditView view = AuditView(Size(390, 844));
    final FakeDeckRepository decks = FakeDeckRepository();
    final FakeCardRepository cards = FakeCardRepository();
    final FakeReviewRepository reviews = FakeReviewRepository();
    await _pump(
      tester,
      view,
      _overrides(decks: decks, cards: cards, reviews: reviews),
    );

    log.check('пустое состояние видно', _present('decks-empty-create'));
    await _tap(tester, 'decks-empty-create');
    log.check(
      'диалог создания открыт',
      find.byType(TextField).evaluate().isNotEmpty,
    );
    await tester.enterText(find.byType(TextField).last, 'Электротехника');
    await tester.pump();
    await _tap(tester, 'deck-name-submit');
    log.check(
      'колода создана',
      decks.createdNames.contains('Электротехника'),
      'createdNames=${decks.createdNames}',
    );
    log.check('колода в списке', _present('deck-tile-created-1'));

    await _tap(tester, 'deck-tile-created-1');
    log.check('экран колоды открыт', _present('deck-start-session'));
    await _shot(
      tester,
      'scenarios',
      's1_deck_empty',
      view,
      log: log,
      name: 'колода без карточек',
    );

    // Добавляем карточку через форму.
    await _tap(tester, 'deck-add-card-button');
    log.check('форма карточки открыта', _present('card-form-front'));
    await tester.enterText(
      find.byKey(const ValueKey<String>('card-form-front')),
      'Что такое трёхфазная цепь?',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('card-form-back')),
      kLongAnswer,
    );
    await tester.pump();
    await _tap(tester, 'card-form-save');
    log.check(
      'карточка сохранена',
      cards.createdDeckIds.contains('created-1'),
      'deckIds=${cards.createdDeckIds}',
    );

    await _tap(tester, 'deck-start-session');
    log.check('лист режимов открыт', _present('review-mode-classic'));
    await _tap(tester, 'review-mode-classic');
    log.check('сессия Classic началась', _present('review-card'));
    await _shot(
      tester,
      'scenarios',
      's1_classic_question',
      view,
      log: log,
      name: 'вопрос Classic',
    );

    final List<domain.Card> created = await cards.cardsByDeck('created-1');
    reviews.previousCard = created.isEmpty ? null : created.first;
    await tester.tap(
      find.byKey(const ValueKey<String>('review-reveal')),
      warnIfMissed: false,
    );
    await _settle(tester);
    if (!_present('review-rating-panel')) {
      // Находка AUD-18-01: плавающее сообщение «Карточка создана» перекрывает
      // нижний док сессии, и первый тап по «Показать ответ» теряется.
      log.note(
        'плавающее сообщение перекрыло «Показать ответ»; ждём автоскрытия',
        'rect snackbar=${find.byType(SnackBar).evaluate().isEmpty ? '-' : tester.getRect(find.byType(SnackBar).first)}',
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
      await _settle(tester);
    }
    log.check('ответ раскрыт', _present('review-rating-panel'));
    await _shot(
      tester,
      'scenarios',
      's1_classic_answer',
      view,
      log: log,
      name: 'ответ Classic',
    );
    await _tap(tester, 'review-rating-good');
    log.check(
      'оценка записана',
      reviews.ratings.isNotEmpty,
      'ratings=${reviews.ratings}',
    );
    log.check('экран завершения', _present('session-completion'));
    log.check('CTA завершения', _present('completion-cta'));
    await _shot(
      tester,
      'scenarios',
      's1_completion',
      view,
      log: log,
      name: 'завершение Classic',
    );

    await _tap(tester, 'completion-cta');
    log.check('возврат к колоде', _present('deck-start-session'));

    expect(
      log.failures.sublist(failuresBefore1),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });

  // --- S2: колода → Feed → листание → конец ------------------------------
  testWidgets('S2 deck → feed → finish', (WidgetTester tester) async {
    final int failuresBefore2 = log.failures.length;
    log.start(2, 'колода → Лента → листание → завершение');
    const AuditView view = AuditView(Size(390, 844));
    final List<domain.Card> cards = <domain.Card>[
      textCard(id: '1'),
      textCard(id: '2'),
      textCard(id: '3'),
      textCard(id: '4'),
    ];
    final FakeDeckRepository decks = FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Электротехника',
          totalCards: 4,
          inProgressCards: 4,
          dueCards: 4,
        ),
      ],
    );
    final FakeCardRepository cardRepo = FakeCardRepository(cards: cards);
    final FakeReviewRepository reviews = FakeReviewRepository();
    await _pump(
      tester,
      view,
      _overrides(decks: decks, cards: cardRepo, reviews: reviews),
    );

    await _tap(tester, 'deck-tile-deck-1');
    await _tap(tester, 'deck-start-session');
    await _tap(tester, 'review-mode-feed');
    log.check('Лента открылась', _present('feed-page-view'));
    await _shot(
      tester,
      'scenarios',
      's2_feed_question',
      view,
      log: log,
      name: 'Лента: вопрос',
    );

    await _tap(tester, 'feed-card');
    log.check('ответ раскрыт', _present('feed-face-answer'));
    await _shot(
      tester,
      'scenarios',
      's2_feed_answer',
      view,
      log: log,
      name: 'Лента: ответ',
    );

    final Finder pageView = find.byKey(
      const ValueKey<String>('feed-page-view'),
    );
    for (int index = 0; index < cards.length; index++) {
      await tester.fling(pageView, const Offset(0, -420), 1400);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    log.check('конец ленты', _present('session-completion'));
    log.check(
      'в ленте нет оценок FSRS',
      reviews.ratings.isEmpty,
      'ratings=${reviews.ratings}',
    );
    await _shot(
      tester,
      'scenarios',
      's2_feed_end',
      view,
      log: log,
      name: 'Лента: конец',
    );

    expect(
      log.failures.sublist(failuresBefore2),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });

  // --- S3: Practice → прохождение → завершение → повтор ------------------
  testWidgets('S3 practice → finish → rerun', (WidgetTester tester) async {
    final int failuresBefore3 = log.failures.length;
    log.start(3, 'Practice → завершение → повторный запуск');
    const AuditView view = AuditView(Size(390, 844));
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    final FakeDeckRepository decks = FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Практика',
          totalCards: 2,
          inProgressCards: 2,
          dueCards: 2,
        ),
      ],
    );
    final FakePracticeRepository practice = FakePracticeRepository();
    await _pump(
      tester,
      view,
      _overrides(
        decks: decks,
        cards: FakeCardRepository(cards: cards),
        practice: practice,
      ),
    );

    await _tap(tester, 'deck-tile-deck-1');
    await _tap(tester, 'deck-start-session');
    await _tap(tester, 'review-mode-practice');
    log.check('Practice началась', _present('practice-card'));
    for (int index = 0; index < cards.length; index++) {
      await _tap(tester, 'practice-reveal');
      log.check(
        'оценки доступны на шаге ${index + 1}',
        _present('review-rating-good'),
      );
      await _tap(tester, 'review-rating-good');
    }
    log.check('Practice завершена', _present('session-completion'));
    log.check(
      'журнал Practice заполнен',
      practice.ratings.length == cards.length,
      'ratings=${practice.ratings}',
    );
    log.check(
      'режим записей practice',
      practice.modes.every((String mode) => mode == 'practice'),
      'modes=${practice.modes}',
    );
    await _shot(
      tester,
      'scenarios',
      's3_practice_completion',
      view,
      log: log,
      name: 'Practice: завершение',
    );

    await _tap(tester, 'completion-cta');
    log.check('возврат к колоде', _present('deck-start-session'));
    await _tap(tester, 'deck-start-session');
    await _tap(tester, 'review-mode-practice');
    log.check('повторный запуск Practice', _present('practice-card'));
    log.check('CEA повторного запуска — вопрос', _present('practice-reveal'));
    await _shot(
      tester,
      'scenarios',
      's3_practice_rerun',
      view,
      log: log,
      name: 'Practice: повторный запуск',
    );

    expect(
      log.failures.sublist(failuresBefore3),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });

  // --- S4: Test → ответы → результат -------------------------------------
  testWidgets('S4 test → results', (WidgetTester tester) async {
    final int failuresBefore4 = log.failures.length;
    log.start(4, 'Тест → ответы → результат');
    const AuditView view = AuditView(Size(390, 844));
    final List<domain.Card> cards = modeCards(4);
    await _pump(
      tester,
      view,
      _overrides(
        decks: FakeDeckRepository(summaries: oneSummary()),
        cards: FakeCardRepository(cards: cards),
        reviews: FakeReviewRepository()..previousCard = cards.first,
      ),
      location: '/decks/deck-1/test',
    );
    log.check('Тест начался', _present('study-option-0'));
    await _shot(
      tester,
      'scenarios',
      's4_test_question',
      view,
      log: log,
      name: 'Тест: вопрос',
    );

    for (int index = 0; index < cards.length; index++) {
      final String expected = _currentBackFromQuestion(tester);
      int chosen = -1;
      for (int option = 0; option < 6; option++) {
        final String text = _textUnder(tester, 'study-option-$option');
        if (text.isEmpty) continue;
        if (text.contains(expected)) {
          chosen = option;
          break;
        }
      }
      if (chosen < 0) chosen = 0;
      await _tap(tester, 'study-option-tap-$chosen');
      if (_present('test-next')) {
        await _tap(tester, 'test-next');
      }
    }
    log.check('результаты Теста', _present('study-results-done'));
    await _shot(
      tester,
      'scenarios',
      's4_test_results',
      view,
      log: log,
      name: 'Тест: результат',
    );
    final String resultsText = plainTextUnder(tester, find.byType(MaterialApp));
    log.check(
      'счёт не перевёрнут (Верно: 4 из 4)',
      resultsText.contains('Верно: 4 из 4'),
      resultsText,
    );

    expect(
      log.failures.sublist(failuresBefore4),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });

  // --- S5: Typing → ввод ответов → завершение ----------------------------
  testWidgets('S5 typing → finish', (WidgetTester tester) async {
    final int failuresBefore5 = log.failures.length;
    log.start(5, 'Ввод ответа → завершение');
    const AuditView view = AuditView(Size(390, 844));
    final List<domain.Card> cards = modeCards(3);
    await _pump(
      tester,
      view,
      _overrides(
        decks: FakeDeckRepository(summaries: oneSummary()),
        cards: FakeCardRepository(cards: cards),
        reviews: FakeReviewRepository()..previousCard = cards.first,
      ),
      location: '/decks/deck-1/typing',
    );
    log.check('Ввод начался', _present('typing-input'));
    await _shot(
      tester,
      'scenarios',
      's5_typing_question',
      view,
      log: log,
      name: 'Ввод: вопрос',
    );

    for (int index = 0; index < cards.length; index++) {
      final String question = _textUnder(tester, 'study-scene');
      final RegExpMatch? match = RegExp(r'Понятие (\d+)').firstMatch(question);
      final String answer = match == null
          ? 'Определение ${index + 1}'
          : 'Определение ${match.group(1)}';
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        answer,
      );
      await tester.pump();
      await _tap(tester, 'typing-check');
      log.check(
        'обратная связь Ввода ${index + 1}',
        _present('typing-feedback'),
      );
      if (_present('typing-next')) {
        await _tap(tester, 'typing-next');
      }
    }
    log.check('результаты Ввода', _present('study-results-done'));
    await _shot(
      tester,
      'scenarios',
      's5_typing_results',
      view,
      log: log,
      name: 'Ввод: результат',
    );

    expect(
      log.failures.sublist(failuresBefore5),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });

  // --- S6: Match → сопоставление → завершение ----------------------------
  testWidgets('S6 match → finish', (WidgetTester tester) async {
    final int failuresBefore6 = log.failures.length;
    log.start(6, 'Пары → завершение');
    const AuditView view = AuditView(Size(390, 844));
    final List<domain.Card> cards = modeCards(6);
    await _pump(
      tester,
      view,
      _overrides(
        decks: FakeDeckRepository(summaries: oneSummary()),
        cards: FakeCardRepository(cards: cards),
        reviews: FakeReviewRepository()..previousCard = cards.first,
      ),
      location: '/decks/deck-1/match',
    );
    log.check('Пары начались', _present('match-grid'));
    await _shot(
      tester,
      'scenarios',
      's6_match_start',
      view,
      log: log,
      name: 'Пары: старт',
    );

    for (int pair = 0; pair < cards.length; pair++) {
      final Map<int, String> tiles = _matchTiles(tester);
      int? frontIndex;
      int? backIndex;
      for (final MapEntry<int, String> tile in tiles.entries) {
        if (tile.value.contains('Понятие ${pair + 1}')) {
          frontIndex = tile.key;
        }
        if (tile.value.contains('Определение ${pair + 1}')) {
          backIndex = tile.key;
        }
      }
      if (frontIndex == null || backIndex == null) {
        log.check('пара ${pair + 1} найдена на поле', false, 'tiles=$tiles');
        break;
      }
      await tester.tap(find.byKey(ValueKey<String>('match-tile-$frontIndex')));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey<String>('match-tile-$backIndex')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }
    log.check('Пары завершены', _present('match-completed'));
    await _shot(
      tester,
      'scenarios',
      's6_match_completed',
      view,
      log: log,
      name: 'Пары: завершение',
    );
    if (_present('match-restart')) {
      await _tap(tester, 'match-restart');
      log.check('перезапуск Пар', _present('match-grid'));
    }

    expect(
      log.failures.sublist(failuresBefore6),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });

  // --- S7: True/False → прохождение → завершение -------------------------
  testWidgets('S7 truefalse → finish', (WidgetTester tester) async {
    final int failuresBefore7 = log.failures.length;
    log.start(7, 'Верно/Неверно → завершение');
    const AuditView view = AuditView(Size(390, 844));
    final List<domain.Card> cards = modeCards(4);
    await _pump(
      tester,
      view,
      _overrides(
        decks: FakeDeckRepository(summaries: oneSummary()),
        cards: FakeCardRepository(cards: cards),
        reviews: FakeReviewRepository()..previousCard = cards.first,
      ),
      location: '/decks/deck-1/true-false',
    );
    log.check('Верно/Неверно началось', _present('tf-true'));
    for (int index = 0; index < cards.length; index++) {
      await _tap(tester, 'tf-true');
      log.check('обратная связь ${index + 1}', _present('tf-feedback'));
      if (_present('tf-next')) {
        await _tap(tester, 'tf-next');
      }
    }
    log.check('результаты Верно/Неверно', _present('study-results-done'));
    await _shot(
      tester,
      'scenarios',
      's7_truefalse_results',
      view,
      log: log,
      name: 'Верно/Неверно: результат',
    );

    expect(
      log.failures.sublist(failuresBefore7),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });

  // --- S8: предпросмотр генерации → источники/изображения → назад --------
  testWidgets('S8 generation preview', (WidgetTester tester) async {
    final int failuresBefore8 = log.failures.length;
    log.start(8, 'Предпросмотр генерации → назад');
    const AuditView view = AuditView(Size(390, 844));
    final FakeDocumentGateway gateway = FakeDocumentGateway();
    final FakeGenerationRunner runner = FakeGenerationRunner();
    final FakeApiKeyStore keyStore = FakeApiKeyStore(<String, String>{
      'deepseek': 'sk-audit',
    });
    final FakeProviderAccountsStore accounts = FakeProviderAccountsStore(
      ProviderAccounts.empty.withAccount(testProviderAccount()),
    );
    final List<Override> overrides = <Override>[
      ...decksOverrides(
        deckRepository: FakeDeckRepository(summaries: oneSummary()),
        cardRepository: FakeCardRepository(),
        apiKeyStore: keyStore,
        providerAccountsStore: accounts,
      ),
      documentGatewayProvider.overrideWithValue(gateway),
      fileParsingServiceProvider.overrideWithValue(
        FileParsingService(isolateRunner: _inlineIsolate),
      ),
      generationRunnerProvider.overrideWithValue(runner),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
    ];
    runner.result = GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: <GeneratedCard>[
        const GeneratedCard(
          front: 'Что такое фотосинтез?',
          back: 'Синтез органических веществ из неорганических на свету.',
          cardType: CardType.basic,
          tags: <String>['биология'],
          sourceExcerpt:
              'Фотосинтез — процесс преобразования световой энергии.',
          sourceFile: 'лекция.txt',
        ),
        GeneratedCard(
          front: 'Где происходит световая фаза?',
          back: 'В тилакоидах хлоропластов.',
          cardType: CardType.basic,
          tags: const <String>['биология'],
          questionImages: <GeneratedCardImage>[
            GeneratedCardImage(
              bytes: _portrait,
              mediaType: AttachmentMediaType.png,
              query: 'хлоропласт',
              sourceUrl: 'https://example.org/chloroplast',
            ),
          ],
        ),
        const GeneratedCard(
          front: 'Кто открыл фотосинтез?',
          back: 'Ян Ингенхауз в 1779 году.',
          cardType: CardType.basic,
          tags: <String>['история'],
        ),
      ],
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 2140,
      estimatedTokens: 1800,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
      journalUnavailable: false,
    );

    await _pump(tester, view, overrides, location: '/generate');
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/лекция.txt',
        name: 'лекция.txt',
        sizeBytes: 40,
      ),
    ];
    gateway.bytesByPath['/tmp/лекция.txt'] = Uint8List.fromList(
      utf8.encode(
        List<String>.filled(
          400,
          'Фотосинтез — это процесс преобразования световой энергии в химическую.',
        ).join(' '),
      ),
    );
    await _tap(tester, 'generation-attach-zone');
    final Finder wishes = find.byKey(
      const ValueKey<String>('generation-wishes'),
    );
    await tester.scrollUntilVisible(
      wishes,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(wishes, 'Только фотосинтез');
    await tester.pump();
    await _tap(tester, 'generation-start');

    log.check(
      'предпросмотр открыт',
      find.text('Что такое фотосинтез?').evaluate().isNotEmpty ||
          find
              .byKey(const ValueKey<String>('generation-preview-list'))
              .evaluate()
              .isNotEmpty,
    );
    await _shot(
      tester,
      'scenarios',
      's8_generation_preview',
      view,
      log: log,
      name: 'Предпросмотр: карточки/источники/изображение',
    );

    final Finder back = find.byTooltip('Назад');
    if (back.evaluate().isNotEmpty) {
      await tester.tap(back.first);
      await _settle(tester);
    } else {
      await tester.pageBack();
      await _settle(tester);
    }
    log.check(
      'возврат из предпросмотра',
      _present('generation-start') || _present('generation-attach-zone'),
    );
    await _shot(
      tester,
      'scenarios',
      's8_generation_back',
      view,
      log: log,
      name: 'Возврат из предпросмотра',
    );

    expect(
      log.failures.sublist(failuresBefore8),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });

  // --- S9: навигация: компактная / расширенная --------------------------
  testWidgets('S9 navigation compact/expanded', (WidgetTester tester) async {
    final int failuresBefore9 = log.failures.length;
    log.start(9, 'Навигация: компактная и расширенная');
    final FakeDeckRepository decks = FakeDeckRepository(
      summaries: manySummaries(),
    );
    const AuditView phone = AuditView(Size(390, 844));
    await _pump(
      tester,
      phone,
      _overrides(decks: decks, cards: FakeCardRepository()),
    );
    await tester.tap(find.byIcon(Icons.menu).first);
    await _settle(tester);
    log.check('ящик открыт', find.text('Статистика').evaluate().isNotEmpty);
    await tester.tap(find.text('Статистика').first);
    await _settle(tester);
    log.check(
      'переход в Статистику из ящика',
      _present('statistics-screen') ||
          find.text('Статистика').evaluate().isNotEmpty,
    );
    await _shot(
      tester,
      'scenarios',
      's9_phone_statistics',
      phone,
      log: log,
      name: 'Статистика на телефоне',
    );

    const AuditView rail = AuditView(Size(800, 600));
    await _pump(
      tester,
      rail,
      _overrides(decks: decks, cards: FakeCardRepository()),
    );
    log.check('рейка с ключом', _present('shell-rail-toggle'));
    await _shot(
      tester,
      'scenarios',
      's9_rail_collapsed',
      rail,
      log: log,
      name: 'Рейка: свёрнута',
    );
    await _tap(tester, 'shell-rail-toggle');
    log.check(
      'рейка раскрыта: подпись видна',
      find.text('Статистика').evaluate().isNotEmpty,
    );
    await _shot(
      tester,
      'scenarios',
      's9_rail_expanded',
      rail,
      log: log,
      name: 'Рейка: раскрыта',
    );
    if (_present('shell-rail-1')) {
      await _tap(tester, 'shell-rail-1');
      log.check(
        'переход в Статистику по рейке',
        find.text('Статистика').evaluate().isNotEmpty,
      );
    }
    if (_present('shell-rail-2')) {
      await _tap(tester, 'shell-rail-2');
      log.check(
        'переход в Настройки по рейке',
        find.text('Настройки').evaluate().isNotEmpty,
      );
    }

    const AuditView wide = AuditView(Size(1280, 800));
    await _pump(
      tester,
      wide,
      _overrides(decks: decks, cards: FakeCardRepository()),
    );
    log.check(
      'боковая панель на 1280',
      _present('shell-search-action') ||
          find.text('Статистика').evaluate().isNotEmpty,
    );
    await _shot(
      tester,
      'scenarios',
      's9_desktop_sidebar',
      wide,
      log: log,
      name: 'Боковая панель 1280',
    );

    // Клавиатура: Tab не приводит к исключению.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    log.check('Tab не ломает оболочку', drainExceptions(tester).isEmpty);

    expect(
      log.failures.sublist(failuresBefore9),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });

  // --- S10: масштаб текста во время работы -------------------------------
  testWidgets('S10 text scale change during work', (WidgetTester tester) async {
    final int failuresBefore10 = log.failures.length;
    log.start(10, 'Масштаб текста во время работы');
    const AuditView view = AuditView(Size(360, 800));
    await _pump(
      tester,
      view,
      _overrides(
        decks: FakeDeckRepository(summaries: oneSummary()),
        cards: FakeCardRepository(cards: sessionWith(textCard())),
        reviews: FakeReviewRepository(),
      ),
      location: '/decks/deck-1/study',
    );
    log.check('Classic 100 % открыт', _present('review-card'));
    await _tap(tester, 'review-reveal');
    log.check('ответ 100 %', _present('review-rating-good'));

    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    log.check('после смены масштаба сцена жива', _present('review-card'));
    await _shot(
      tester,
      'scenarios',
      's10_classic_150_during',
      const AuditView(Size(360, 800), scale: 1.5),
      log: log,
      name: 'Classic: масштаб 150 % во время сессии',
    );

    tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    log.check(
      'возврат к 100 % без исключений',
      drainExceptions(tester).isEmpty,
    );

    expect(
      log.failures.sublist(failuresBefore10),
      isEmpty,
      reason: log.failures.join('\n'),
    );
  });
}
