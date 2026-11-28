// Живая проверка фикса сохранения данных генерации (ADR-059) на Windows.
//
// Два сценария на **настоящем** приложении, настоящей файловой БД и настоящем
// провайдере (ключ и аккаунт — из настроек владельца, secure storage Windows):
//
//   1) «как у владельца»: каталог данных `getApplicationSupportDirectory()`
//      (Low-процесс из каталога проекта → SQLite read-only). Приложение
//      показывает предупреждение, **генерация не блокируется** журналом,
//      карточки открываются в предпросмотре, импорт честно сообщает
//      `storageUnavailable`; `generation_jobs` остаётся пустым.
//   2) записываемое хранилище: копия БД владельца во временном каталоге
//      (Medium). Генерация пишет `generation_jobs`, импорт сохраняет карточки.
//
// Запуск (Windows-хост, в CI не входит; платный сетевой запрос — маленький заказ):
//   fvm flutter test integration_test/storage_fix_live_windows_test.dart -d windows
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/db/database_opener.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/l10n/app_localizations.dart';
import 'package:cardflow/ui/app.dart';
import 'package:cardflow/ui/decks/decks_screen.dart';
import 'package:cardflow/ui/generation/generation_preview_screen.dart';
import 'package:cardflow/ui/generation/generation_screen.dart';
import 'package:cardflow/ui/state/app_providers.dart';

/// Уровень целостности текущего процесса (диагностика окружения).
Future<String> processIntegrity() async {
  try {
    final ProcessResult result = await Process.run('whoami', <String>[
      '/groups',
    ]);
    final String out = '${result.stdout}';
    if (out.contains('S-1-16-4096')) return 'Low';
    if (out.contains('S-1-16-8192')) return 'Medium';
    if (out.contains('S-1-16-12288')) return 'High';
    return 'unknown';
  } on Object {
    return 'unknown';
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Ждёт появления [finder] реальное время (сеть/диск), качая кадры.
  Future<void> waitFor(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(minutes: 5),
    required String action,
  }) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    while (stopwatch.elapsed < timeout) {
      await tester.pump(const Duration(milliseconds: 200));
      if (finder.evaluate().isNotEmpty) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    throw TestFailure('Не дождались: $action');
  }

  /// Открывает экран генерации и запускает prompt-only заказ [wishes].
  Future<void> startGeneration(WidgetTester tester, String wishes) async {
    final Finder nav = find.text('ИИ-генерация');
    expect(nav, findsOneWidget, reason: 'пункт «ИИ-генерация» в оболочке');
    await tester.tap(nav);
    await tester.pumpAndSettle();
    expect(find.byType(GenerationScreen), findsOneWidget);

    final Finder wishesField = find.byKey(
      const ValueKey<String>('generation-wishes'),
    );
    await tester.scrollUntilVisible(
      wishesField,
      320,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(wishesField, wishes);
    await tester.pump();

    final Finder start = find.byKey(const ValueKey<String>('generation-start'));
    await tester.scrollUntilVisible(
      start,
      320,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(start);
    await tester.pump();
    await waitFor(
      tester,
      find.byType(GenerationPreviewScreen),
      action: 'предпросмотр сгенерированных карточек',
    );
    await tester.pumpAndSettle();
  }

  testWidgets('owner-сценарий: read-only папка данных не блокирует генерацию', (
    WidgetTester tester,
  ) async {
    final String integrity = await processIntegrity();
    final Directory base = await getApplicationSupportDirectory();
    final OpenedDatabase opened = await openAppDatabaseWithRecovery(
      baseDirectory: base,
    );
    final MediaStore mediaStore = MediaStore(
      Directory(p.join(base.path, appDataDirectoryName)),
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(opened.database),
        mediaStoreProvider.overrideWithValue(mediaStore),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await opened.database.close();
    });

    // Диагностика окружения в лог прогона (без путей пользователя в UI).
    // ignore: avoid_print
    print(
      'LIVE: integrity=$integrity storageReadOnly=${opened.storageReadOnly}',
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: CardFlowApp(storageReadOnly: opened.storageReadOnly),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DecksScreen), findsOneWidget);

    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).first),
    );
    if (opened.storageReadOnly) {
      // Причина видна сразу на старте, а не только при сохранении карточек.
      expect(find.text(l10n.storageReadOnlyNotice), findsOneWidget);
    }
    // Исторические записи журнала в реальной БД не трогаем: проверяем, что
    // попытка генерации не добавила ни одной.
    final int jobsBefore =
        (await opened.database.select(opened.database.generationJobs).get())
            .length;

    await startGeneration(tester, 'Трансформаторы, 5 карточек');
    expect(find.text(l10n.generationPreviewTitle), findsOneWidget);

    // Журнал недоступен → карточки всё равно пришли, импорт честно сообщает
    // причину вместо общей строки.
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();
    if (opened.storageReadOnly) {
      expect(find.text(l10n.generationErrorStorageUnavailable), findsOneWidget);
      final int jobsAfter =
          (await opened.database.select(opened.database.generationJobs).get())
              .length;
      expect(jobsAfter, jobsBefore, reason: 'в read-only БД журнал не вырос');
    } else {
      // Medium-среда: запись доступна, импорт проходит штатно.
      expect(find.text(l10n.generationImportError), findsNothing);
    }
  });

  testWidgets('записываемое хранилище: журнал и карточки сохраняются', (
    WidgetTester tester,
  ) async {
    // Каталог — внутри проекта: Low-процесс (exe собран в Low-помеченном
    // каталоге) не может создавать файлы в `%TEMP%`, а дерево проекта помечено
    // той же Low-меткой, поэтому запись сюда разрешена.
    final Directory base = Directory(
      p.join(
        Directory.current.path,
        'build',
        'storage_fix_live',
        '${DateTime.now().millisecondsSinceEpoch}',
      ),
    );
    await base.create(recursive: true);
    // Копия БД владельца: тот же граф аккаунтов/ключей, но запись доступна.
    final Directory realBase = await getApplicationSupportDirectory();
    final File realDb = File(
      p.join(realBase.path, appDataDirectoryName, appDatabaseFileName),
    );
    final Directory dataDir = Directory(
      p.join(base.path, appDataDirectoryName),
    );
    await dataDir.create(recursive: true);
    if (realDb.existsSync()) {
      await realDb.copy(p.join(dataDir.path, appDatabaseFileName));
    }
    final OpenedDatabase opened = await openAppDatabaseWithRecovery(
      baseDirectory: base,
    );
    expect(opened.storageReadOnly, isFalse);
    final MediaStore mediaStore = MediaStore(dataDir);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(opened.database),
        mediaStoreProvider.overrideWithValue(mediaStore),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await opened.database.close();
      if (base.existsSync()) await base.delete(recursive: true);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: CardFlowApp(storageReadOnly: opened.storageReadOnly),
      ),
    );
    await tester.pumpAndSettle();

    await startGeneration(tester, 'Трансформаторы, 5 карточек');
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();

    // Журнал и карточки — в БД: именно этого не хватало владельцу.
    final List<GenerationJobRow> jobs = await opened.database
        .select(opened.database.generationJobs)
        .get();
    expect(jobs, isNotEmpty, reason: 'журнал генерации записан');
    final GenerationJobRow last = jobs.last;
    expect(last.cardsCount, greaterThan(0));
    expect(last.status, 'done');
    final int cards =
        (await opened.database.select(opened.database.cards).get()).length;
    expect(cards, greaterThan(0), reason: 'карточки импортированы');
    // ignore: avoid_print
    print(
      'LIVE: job=${last.id} status=${last.status} '
      'cards_count=${last.cardsCount} db_cards=$cards',
    );
  });
}
